"""真实感知端：摄像头/视频 → MediaPipe Pose 33 点 → 协议 v2 帧 → UDP 9527。

用法（Windows）:
  pip install mediapipe opencv-python
  python perception/mediapipe_source.py --camera 0
  python perception/mediapipe_source.py --video test.mp4
  python perception/mediapipe_source.py --selftest   # 无摄像头自测换算数学

坐标约定:
  MediaPipe world landmarks: 原点髋部，x 向图像右，y 向下，z 越小越靠近摄像头。
  模型空间 (avatar.gd): +X 人物左侧，+Y 上，+Z 人物前方。
  换算 model = (wx, -wy, -wz)：真人左手举起 → Avatar 左手举起（镜像语义，
  星星在左侧就举左手）。若实测左右反了，加 --flip-x。
手臂用方向向量 pose.dirs（与 avatar.set_bone_direction 一致），
腿/躯干用欧拉角 pose.bones（大腿正角前抬、膝正角弯曲、躯干正角前倾）。
"""
import argparse
import json
import math
import socket
import struct
import time

# MediaPipe Pose 33 点索引
NOSE, L_SH, R_SH, L_EL, R_EL, L_WR, R_WR = 0, 11, 12, 13, 14, 15, 16
L_HIP, R_HIP, L_KNEE, R_KNEE, L_ANK, R_ANK = 23, 24, 25, 26, 27, 28
# 验证页骨骼叠加用的图像坐标点（鼻/肩肘腕/髋膝踝），顺序与客户端连线表一致
DEBUG_IDX = [NOSE, L_SH, R_SH, L_EL, R_EL, L_WR, R_WR,
             L_HIP, R_HIP, L_KNEE, R_KNEE, L_ANK, R_ANK]


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def norm(v):
    n = math.sqrt(sum(c * c for c in v)) or 1e-9
    return tuple(c / n for c in v)


def mid(a, b):
    return tuple((a[i] + b[i]) / 2 for i in range(3))


def angle_between(a, b):
    a, b = norm(a), norm(b)
    return math.degrees(math.acos(max(-1.0, min(1.0, sum(a[i] * b[i] for i in range(3))))))


def to_model(p, flip_x=False):
    """MediaPipe world 点 → 模型空间方向/位置。"""
    return (-p[0] if flip_x else p[0], -p[1], -p[2])


def _valid_world(world):
    """外部推理结果校验：长度/有限值不对整帧丢弃，防 NaN 污染基线后永久失效。"""
    if world is None or len(world) < 29:
        return False
    for p in world:
        if len(p) < 3 or not all(math.isfinite(float(c)) for c in p[:3]):
            return False
    return True


def landmarks_to_pose(world, flip_x=False):
    """33 个 world landmarks [(x,y,z),...] → (pose dict, 特征 dict)。纯数学，可自测。"""
    if not _valid_world(world):
        raise ValueError("invalid landmarks")
    m = [to_model(p, flip_x) for p in world]
    dirs, bones = {}, {}
    for side, sh, el, wr in (("left", L_SH, L_EL, L_WR), ("right", R_SH, R_EL, R_WR)):
        dirs[side + "UpperArm"] = [round(c, 3) for c in norm(sub(m[el], m[sh]))]
        dirs[side + "LowerArm"] = [round(c, 3) for c in norm(sub(m[wr], m[el]))]
    for side, hip, knee, ank in (("left", L_HIP, L_KNEE, L_ANK), ("right", R_HIP, R_KNEE, R_ANK)):
        thigh = sub(m[knee], m[hip])
        shin = sub(m[ank], m[knee])
        # 大腿前抬角: 下垂 0, 前抬水平 +90, 后摆为负
        bones[side + "UpperLeg"] = [round(math.degrees(math.atan2(thigh[2], -thigh[1])), 1), 0.0, 0.0]
        bones[side + "LowerLeg"] = [round(angle_between(thigh, shin), 1), 0.0, 0.0]
    hips_c, sh_c = mid(m[L_HIP], m[R_HIP]), mid(m[L_SH], m[R_SH])
    torso = sub(sh_c, hips_c)
    lean = math.degrees(math.atan2(torso[2], torso[1]))  # 前倾为正
    bones["spine"] = [round(lean * 0.6, 1), 0.0, 0.0]
    bones["chest"] = [round(lean * 0.4, 1), 0.0, 0.0]
    feat = {
        "hip_center_model_y": hips_c[1],
        "torso_len": math.sqrt(sum(c * c for c in torso)),
        "left_wrist_above_shoulder": m[L_WR][1] - m[L_SH][1],
        "right_wrist_above_shoulder": m[R_WR][1] - m[R_SH][1],
        "left_knee_angle": bones["leftLowerLeg"][0],
        "right_knee_angle": bones["rightLowerLeg"][0],
        "left_thigh_raise": bones["leftUpperLeg"][0],
        "right_thigh_raise": bones["rightUpperLeg"][0],
        "left_ankle_y": m[L_ANK][1], "right_ankle_y": m[R_ANK][1],
        "left_wrist": m[L_WR], "right_wrist": m[R_WR],
        # STEP/HAND 象限判定用（模型空间；--flip-x 时 x 符号整体翻转，
        # 检测器以校准基线推导左右符号，不假设左=+X）
        "left_ankle": m[L_ANK], "right_ankle": m[R_ANK],
        "hip_center": hips_c, "shoulder_center": sh_c,
    }
    return {"hips_y": 0.0, "bones": bones, "dirs": dirs}, feat


class ActionDetector:
    """阈值+迟滞+冷却的动作判定。校准: 前 2 秒站立采集基线。

    律动八动作（STEP_1..4 / HAND_*_UP/DOWN）阈值均为保守可调常量，
    针对 1.5m 小房间原地动作；真人验证后按实测幅度回写。单位米，
    多数按躯干长缩放（scale=torso/0.55，钳 0.8~1.2，兼容儿童体型）。
    """
    # STEP: 抬脚-落脚判定，落点横向位置分区（左外/左内/右内/右外）
    STEP_LIFT_ON = 0.045    # 踝离地超过此值视为抬脚 episode 开始
    STEP_LIFT_PEAK = 0.07   # episode 峰值离地须达到此值才算踏步（防小挪步）
    STEP_LAND = 0.02        # 踝离地回落到此值以下视为落脚，此时触发
    STEP_OUT_MIN = 0.19     # 外侧方块边界下限（距髋中线，scale 缩放）
    STEP_OUT_EXTRA = 0.08   # 边界 = 校准站姿半宽 + 此值（与下限取大、上限取小）
    STEP_OUT_MAX = 0.26     # 外侧边界上限（小房间横移有限，防够不着）
    STEP_CROSS_MAX = 0.06   # 脚落到对侧超过此值不触发（防左右串扰/交叉步误判）
    STEP_MAX_AIR = 1.2      # 抬脚超过此秒数视为平衡/停留，落脚不触发 STEP
    # HAND: 手腕象限判定（横向须离中线足够远，防垂手/中线附近误触）
    HAND_UP_ABOVE = 0.10    # 上方位: 腕高过肩此值
    HAND_UP_LAT = 0.20      # 上方位: 腕离肩中线横向此值（垂手约 0.26 但高度不满足）
    HAND_DOWN_LAT = 0.36    # 下方位: 腕离中线横向此值（垂手约 0.26，不触发）
    HAND_DOWN_MAX_ABOVE_HIP = 0.12  # 下方位: 腕不高于髋中线以上此值
    HAND_DOWN_LAT_OFF = 0.28     # 下方位复位迟滞
    RHYTHM_COOLDOWN = 0.30  # STEP/HAND 冷却（120BPM 半拍 0.25s，0.5 太长）

    def __init__(self, calib_seconds=2.0):
        self.calib_seconds = calib_seconds
        self.t0 = None
        self.samples = []
        self.baseline = None  # {hip_y, ankle_y, torso, hip_cx, ankle_x/y 分脚, left_sign}
        self.state = {}       # action -> bool 在动作中
        self.cooldown_until = {}
        self.prev_wrist = {}
        self.prev_t = None
        self.step_ep = {}     # side -> {t0, peak, jump_like} 抬脚 episode
        self.pause_since = None  # 双腕交叉起始时刻（保持 0.8s 发 PAUSE）
        self.pause_fired = False

    def calib_progress(self, t):
        if self.baseline is not None:
            return 1.0
        if self.t0 is None:
            return 0.0
        return max(0.0, min(1.0, (t - self.t0) / self.calib_seconds))

    @property
    def calibrated(self):
        return self.baseline is not None

    def _fire(self, events, action, amp, t, cooldown=0.5):
        if t >= self.cooldown_until.get(action, 0.0):
            events.append({"action": action, "amplitude": round(max(0.0, min(1.0, amp)), 2)})
            self.cooldown_until[action] = t + cooldown

    def debug_metrics(self, feat, hips_y=0.0):
        """验证页阈值可视化指标（米/度）：相对校准基线，未校准时离地量为 0。"""
        b = self.baseline or {}
        def lift(side):
            base = b.get(side + "_ankle_y")
            return round(feat[side + "_ankle_y"] - base, 3) if base is not None else 0.0
        torso_b = float(b.get("torso", 0.0) or 0.0)
        return {"hips_y": round(hips_y, 3),
                "knee_l": round(feat["left_knee_angle"], 1),
                "knee_r": round(feat["right_knee_angle"], 1),
                "wrist_l": round(feat["left_wrist_above_shoulder"], 3),
                "wrist_r": round(feat["right_wrist_above_shoulder"], 3),
                "ankle_l": lift("left"), "ankle_r": lift("right"),
                "thigh_l": round(feat["left_thigh_raise"], 1),
                "thigh_r": round(feat["right_thigh_raise"], 1),
                # 自适应参数：当前躯干长度 + 横向阈值缩放（高矮/体型/距离）
                "torso": round(float(feat.get("torso_len", 0.0)), 3),
                "scale": round(max(0.6, min(1.6, torso_b / 0.55)), 2) if torso_b else 1.0}

    def update(self, feat, t):
        """返回 (events, hips_y_m)。校准期返回 ([], 0)。"""
        if self.t0 is None:
            self.t0 = t
        if self.baseline is None:
            # 样本上限：高帧率/时钟异常时不无限涨；满了隔一取一保留分布
            if len(self.samples) >= 180:
                self.samples = self.samples[::2]
            self.samples.append(feat)
            if t - self.t0 >= self.calib_seconds and self.samples:
                n = len(self.samples)
                def avg(key, idx=None):
                    vals = [(s[key][idx] if idx is not None else s[key])
                            for s in self.samples if key in s]
                    return sum(vals) / len(vals) if vals else 0.0
                hip_cx = avg("hip_center", 0)
                l_ank_x, r_ank_x = avg("left_ankle", 0), avg("right_ankle", 0)
                self.baseline = {
                    "hip_y": sum(s["hip_center_model_y"] for s in self.samples) / n,
                    "ankle_y": sum(min(s["left_ankle_y"], s["right_ankle_y"]) for s in self.samples) / n,
                    "torso": sum(s["torso_len"] for s in self.samples) / n,
                    "hip_cx": hip_cx,
                    "left_ankle_x": l_ank_x, "right_ankle_x": r_ank_x,
                    "left_ankle_y": avg("left_ankle_y"), "right_ankle_y": avg("right_ankle_y"),
                    # 左侧在模型空间的符号（正常 +1，--flip-x 时 -1）：
                    # STEP/HAND 的「向外」一律乘此符号，左右映射与 flip 一致
                    "left_sign": 1.0 if l_ank_x >= hip_cx else -1.0,
                    "stance_half": (abs(l_ank_x - hip_cx) + abs(r_ank_x - hip_cx)) / 2,
                }
                print("calibrated:", self.baseline, flush=True)
            return [], 0.0
        b = self.baseline
        hips_y = feat["hip_center_model_y"] - b["hip_y"]  # 米，下蹲负/跳正
        ankle_lift = min(feat["left_ankle_y"], feat["right_ankle_y"]) - b["ankle_y"]
        events = []
        st = self.state

        def edge(name, on, off, amp, cooldown=0.5):
            if not st.get(name) and on:
                st[name] = True
                self._fire(events, name, amp, t, cooldown)
            elif st.get(name) and off:
                st[name] = False

        # 下蹲: 髋降 > 0.18m 且双膝弯 > 45°; 站直复位
        edge("SQUAT", hips_y < -0.18 and feat["left_knee_angle"] > 45 and feat["right_knee_angle"] > 45,
             hips_y > -0.06, abs(hips_y) / 0.45)
        # 跳跃: 双脚离地 > 0.06m 且髋上升
        edge("JUMP", ankle_lift > 0.06 and hips_y > 0.04, ankle_lift < 0.02, hips_y / 0.4)
        # 手部四方位 + 举手（统一 episode，防双触发）:
        # 律动里 RAISE_LEFT 与 HAND_LEFT_UP 映射同一动作，若同一次上举两个都发，
        # 第二个会误判下一音符。故每次上举只发一个、先到者胜：斜上伸手先进入
        # 上方位象限 → HAND_*_UP 取代 RAISE；贴近中线直举不进象限 → 仍发
        # RAISE（runner 抓星星靠它）。episode 在腕回落到肩下附近时复位。
        scale = max(0.6, min(1.6, b["torso"] / 0.55)) if b["torso"] else 1.0
        left_sign = b.get("left_sign", 1.0)
        sh_cx = feat.get("shoulder_center", (b["hip_cx"], 0, 0))[0]
        hip_cy = feat.get("hip_center", (0, b["hip_y"], 0))[1]
        for side, sign in (("left", left_sign), ("right", -left_sign)):
            wrist = feat[side + "_wrist"]
            lat = (wrist[0] - sh_cx) * sign  # 向外为正（flip-x 已由 sign 吸收）
            above = feat[side + "_wrist_above_shoulder"]
            up_name = "HAND_" + side.upper() + "_UP"
            raise_name = "RAISE_" + side.upper()
            in_up_quad = above > self.HAND_UP_ABOVE * scale and lat > self.HAND_UP_LAT * scale
            if not st.get(up_name) and not st.get(raise_name):
                if in_up_quad:
                    st[up_name] = st[raise_name] = True  # RAISE 视为已消费
                    self._fire(events, up_name,
                               (above / 0.5 + lat / 0.5) / 2, t, self.RHYTHM_COOLDOWN)
                elif above > 0.25:
                    st[up_name] = st[raise_name] = True  # HAND_UP 视为已消费
                    self._fire(events, raise_name, above / 0.6, t)
            elif above < 0.03:  # 腕回落肩附近：上举 episode 结束（迟滞）
                st[up_name] = st[raise_name] = False
            # 下方位: 向外下方伸手；垂手 lat≈0.26 不够阈值，站立不误触
            down_name = "HAND_" + side.upper() + "_DOWN"
            edge(down_name,
                 lat > self.HAND_DOWN_LAT * scale
                 and wrist[1] < hip_cy + self.HAND_DOWN_MAX_ABOVE_HIP * scale,
                 lat < self.HAND_DOWN_LAT_OFF * scale
                 or wrist[1] > hip_cy + 0.25 * scale,
                 lat / 0.55, self.RHYTHM_COOLDOWN)
        # 单脚平衡: 一脚离地 > 0.15m、另一脚贴地、髋不升（区别于跳）
        l_up = feat["left_ankle_y"] - b["ankle_y"] > 0.15 and feat["right_ankle_y"] - b["ankle_y"] < 0.05
        r_up = feat["right_ankle_y"] - b["ankle_y"] > 0.15 and feat["left_ankle_y"] - b["ankle_y"] < 0.05
        edge("BALANCE", (l_up or r_up) and hips_y < 0.04, not (l_up or r_up), 0.7)
        # 高抬腿: 大腿前抬 > 55°
        edge("HIGH_KNEE", max(feat["left_thigh_raise"], feat["right_thigh_raise"]) > 55,
             max(feat["left_thigh_raise"], feat["right_thigh_raise"]) < 25,
             max(feat["left_thigh_raise"], feat["right_thigh_raise"]) / 90.0)
        # 踏方块 STEP_1..4: 抬脚-落脚判定，落点分区定方块（左脚只出 1/2、
        # 右脚只出 3/4，防串扰）。落脚时刻触发与节拍踩点一致；只抬不落、
        # 小挪步（峰值不够）、久抬（平衡）都不触发。双脚同抬且髋上升是跳跃，
        # 不出 STEP（防跳跃双踏误判）。
        out_bound = min(max(self.STEP_OUT_MIN * scale,
                            b["stance_half"] + self.STEP_OUT_EXTRA * scale),
                        self.STEP_OUT_MAX * scale)
        lifts = {side: feat[side + "_ankle_y"] - b[side + "_ankle_y"]
                 for side in ("left", "right")}
        for side, sign, inner, outer in (("left", left_sign, "STEP_2", "STEP_1"),
                                         ("right", -left_sign, "STEP_3", "STEP_4")):
            lift, other = lifts[side], lifts["right" if side == "left" else "left"]
            ep = self.step_ep.get(side)
            if ep is None:
                if lift > self.STEP_LIFT_ON:
                    self.step_ep[side] = {"t0": t, "peak": lift,
                                          "jump_like": other > self.STEP_LIFT_ON and hips_y > 0.04}
            else:
                ep["peak"] = max(ep["peak"], lift)
                ep["jump_like"] = ep["jump_like"] or (other > self.STEP_LIFT_ON and hips_y > 0.04)
                if lift < self.STEP_LAND:  # 落脚
                    del self.step_ep[side]
                    ankle_x = feat.get(side + "_ankle", (b[side + "_ankle_x"], 0, 0))[0]
                    outward = (ankle_x - b["hip_cx"]) * sign  # 向外为正
                    if (ep["peak"] >= self.STEP_LIFT_PEAK and not ep["jump_like"]
                            and t - ep["t0"] <= self.STEP_MAX_AIR
                            and outward > -self.STEP_CROSS_MAX * scale):
                        action = outer if outward > out_bound else inner
                        amp = ep["peak"] / 0.25 * 0.6 + abs(outward) / 0.35 * 0.4
                        self._fire(events, action, amp, t, self.RHYTHM_COOLDOWN)
                elif t - ep["t0"] > self.STEP_MAX_AIR:
                    del self.step_ep[side]  # 久抬取消，之后落脚不再触发
        # 交叉双臂暂停 PAUSE（v28 收紧防误触）：双腕明显越过中线（>0.10*scale）、
        # 两腕靠拢在胸口高度（髋上 0.12*scale ~ 肩下 0.02*scale）、双腕都近乎静止
        # （<0.9 m/s），并保持 0.8s 才触发一次，解开才复位。
        # 做伸手/踏步/出拳时手臂扫过中线（速度快）或高度不在胸口 → 不再误判暂停。
        sh_cy = feat.get("shoulder_center", (0, hip_cy + 0.55, 0))[1]
        lw, rw = feat["left_wrist"], feat["right_wrist"]
        chest_bot = hip_cy + 0.12 * scale
        chest_top = sh_cy - 0.02 * scale
        quiet = True
        if self.prev_t is not None and t > self.prev_t \
                and "left" in self.prev_wrist and "right" in self.prev_wrist:
            dt = t - self.prev_t
            quiet = (math.dist(lw, self.prev_wrist["left"]) / dt < 0.9
                     and math.dist(rw, self.prev_wrist["right"]) / dt < 0.9)
        crossed = ((lw[0] - sh_cx) * left_sign < -0.10 * scale
                   and (rw[0] - sh_cx) * left_sign > 0.10 * scale
                   and abs(lw[0] - rw[0]) < 0.45 * scale
                   and chest_bot < lw[1] < chest_top
                   and chest_bot < rw[1] < chest_top
                   and quiet)
        if crossed:
            if self.pause_since is None:
                self.pause_since = t
            elif t - self.pause_since >= 0.8 and not self.pause_fired:
                self.pause_fired = True
                self._fire(events, "PAUSE", 1.0, t, cooldown=1.0)
        else:
            self.pause_since = None
            self.pause_fired = False
        # 出拳: 手腕朝摄像头速度 > 1.6 m/s（模型 +Z）
        if self.prev_t is not None and t > self.prev_t:
            for side in ("left", "right"):
                w = feat[side + "_wrist"]
                if side in self.prev_wrist:
                    vz = (w[2] - self.prev_wrist[side][2]) / (t - self.prev_t)
                    if vz > 1.6:
                        self._fire(events, "PUNCH", vz / 3.5, t)
                self.prev_wrist[side] = w
        self.prev_t = t
        return events, round(hips_y, 3)


class PlayerTracker:
    """双人身份保持：多数姿态无跟踪 ID，用髋中心图像 x 最近邻匹配到玩家槽。

    站位规则左 P1 右 P2（图像坐标 x 小为左）。身份跟随人（最近邻），
    两人交叉换位后 swapped=True 提示归位，不静默交换 player_id。
    每槽独立 ActionDetector（各自基线/冷却/状态）。纯逻辑，可合成自测。
    detection: {"feat","pose","hip_img_x"}；返回 players 列表（协议 v2 元素，
    events 未含 event_id，由发送端统一编号）。
    """
    LOST_AFTER = 0.5      # 超过此秒数无检测 -> status=lost
    RESET_AFTER = 3.0     # 离开超过此秒数回来需重新校准
    SWAP_MARGIN = 0.08    # 图像 x 反超此值才算换位（防贴身抖动）
    SWAP_HOLD = 0.5       # 换位持续此秒数才提示

    def __init__(self, num_players=2, calib_seconds=2.0):
        self.num_players = num_players
        self.calib_seconds = calib_seconds
        self.slots = [{"det": ActionDetector(calib_seconds), "hip_img_x": None,
                       "last_seen": None, "lost_since": None, "vel": 0.0}
                      for _ in range(num_players)]
        self.swapped = False
        self._swap_since = None
        self._last_t = None
        self._dt = 0.0

    def _assign(self, detections):
        """detections -> {slot_idx: detection}。空槽优先按左右就位，
        已有位置的槽按最近邻保持身份。"""
        dets = sorted(detections, key=lambda d: d["hip_img_x"])[:self.num_players]
        if not dets:
            return {}
        known = [i for i, sl in enumerate(self.slots) if sl["hip_img_x"] is not None]
        if not known:
            return {i: d for i, d in enumerate(dets)}  # 左 P1 右 P2
        if len(dets) == 1:
            # 单人出现：归最近的已知槽；另一槽从未就位且此人明显在另一侧时归空槽
            d = dets[0]
            empty = [i for i in range(self.num_players) if i not in known]
            if empty and len(known) == 1:
                k = known[0]
                # 已知玩家在左半边、新人在右半边（或反之）-> 新人是另一位
                if (self.slots[k]["hip_img_x"] < 0.5) != (d["hip_img_x"] < 0.5) \
                        and abs(d["hip_img_x"] - self.slots[k]["hip_img_x"]) > 0.25:
                    return {empty[0]: d}
            return {min(known, key=lambda i: abs(self.slots[i]["hip_img_x"] - d["hip_img_x"])): d}
        # 两人：两种指派取总距离小者（身份跟随人）
        import itertools
        best, best_cost = None, None
        for perm in itertools.permutations(range(self.num_players), len(dets)):
            cost = 0.0
            for slot_i, d in zip(perm, dets):
                hx = self.slots[slot_i]["hip_img_x"]
                if hx is None:
                    hx = 0.25 if slot_i == 0 else 0.75
                else:  # 速度预测：两人交叉时靠运动方向保持身份，不静默交换
                    hx = hx + self.slots[slot_i]["vel"] * self._dt
                cost += abs(hx - d["hip_img_x"])
            if best_cost is None or cost < best_cost:
                best, best_cost = perm, cost
        return dict(zip(best, dets))

    def update(self, detections, t):
        self._dt = max(0.0, min(0.25, t - self._last_t)) if self._last_t is not None else 0.0
        self._last_t = t
        assign = self._assign(detections)
        players = []
        for i, sl in enumerate(self.slots):
            d = assign.get(i)
            if d is not None:
                if sl["lost_since"] is not None and t - sl["lost_since"] > self.RESET_AFTER:
                    sl["det"] = ActionDetector(self.calib_seconds)  # 久离回来重新校准
                if sl["hip_img_x"] is not None and self._dt > 0:
                    inst_v = (d["hip_img_x"] - sl["hip_img_x"]) / self._dt
                    sl["vel"] = sl["vel"] * 0.6 + inst_v * 0.4
                sl["hip_img_x"] = d["hip_img_x"]
                sl["last_seen"] = t
                sl["lost_since"] = None
                events, hips_y = sl["det"].update(d["feat"], t)
                pose = dict(d["pose"]); pose["hips_y"] = hips_y
                status = "tracking" if sl["det"].calibrated else "calibrating"
                players.append({"id": i, "status": status,
                                "calib": round(sl["det"].calib_progress(t), 2),
                                "pose": pose, "events": events,
                                "debug": {"points": d.get("points", []),
                                          "aspect": d.get("aspect", 1.0),
                                          "metrics": sl["det"].debug_metrics(d["feat"], hips_y)}})
            else:
                if sl["lost_since"] is None:
                    sl["lost_since"] = sl["last_seen"] if sl["last_seen"] is not None else t
                status = "lost" if t - sl["lost_since"] >= self.LOST_AFTER else "tracking"
                if sl["last_seen"] is None:
                    status = "absent"
                players.append({"id": i, "status": status,
                                "calib": round(sl["det"].calib_progress(t), 2),
                                "pose": {"hips_y": 0.0, "bones": {}, "dirs": {}},
                                "events": [], "debug": {"points": [], "metrics": {}}})
        # 换位检测：两槽都有位置且 P1 明显跑到 P2 右边并持续
        xs = [sl["hip_img_x"] for sl in self.slots]
        if self.num_players == 2 and all(x is not None for x in xs) \
                and all(p["status"] in ("tracking", "calibrating") for p in players):
            if xs[0] > xs[1] + self.SWAP_MARGIN:
                if self._swap_since is None:
                    self._swap_since = t
                self.swapped = t - self._swap_since >= self.SWAP_HOLD
            else:
                self._swap_since = None
                self.swapped = False
        return players


def detect_ball(img, prev=None):
    """橙色球检测（OpenCV HSV 阈值 + 圆度/长宽比筛选 + 上一帧位置优先追踪）。

    返回归一化的 {x, y, r, conf}（x 0→1 左→右，y 0→1 上→下，r 以宽度归一化），
    未检测到返回 None。纯 OpenCV，无模型依赖。
    prev：上一帧的检测结果（dict），用于在多个候选里优先选离它近的那个，
          避免球快速移动时锁到背景里的橙色物体。
    """
    import cv2
    h, w = img.shape[:2]
    if w < 60 or h < 60:
        return None
    small = img
    if w > 480:
        small = cv2.resize(img, (480, max(1, int(round(h * 480.0 / w)))),
                           interpolation=cv2.INTER_AREA)
    sh, sw = small.shape[:2]
    hsv = cv2.cvtColor(small, cv2.COLOR_BGR2HSV)
    # 橙色范围（放宽：真实球在暖光下 H 会偏、S 会降）
    mask = cv2.inRange(hsv, (3, 70, 60), (32, 255, 255))
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, k)
    mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, k)
    contours, _ = cv2.findContours(mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    cands = []
    for c in contours:
        area = cv2.contourArea(c)
        if area < 0.0015 * sw * sh:
            continue
        (cx, cy), rad = cv2.minEnclosingCircle(c)
        if rad < 6.0:
            continue
        circ = area / max(1.0, math.pi * rad * rad)
        if circ < 0.45:
            continue
        x, y, bw, bh = cv2.boundingRect(c)
        if bh == 0:
            continue
        ar = bw / float(bh)
        if ar < 0.6 or ar > 1.7:
            continue
        # 越小越像球（背景里的橙色物体通常更大）
        size_pen = min(1.0, area / (0.02 * sw * sh))
        score = circ * (0.35 + 0.65 * size_pen)
        cands.append((score, cx / sw, cy / sh, rad / sw))
    if not cands:
        return None
    if prev is not None and len(cands) > 1:
        px, py = float(prev.get("x", 0.5)), float(prev.get("y", 0.5))
        # 追踪加权：离上一帧近的优先
        cands.sort(key=lambda c: -(c[0] - 1.2 * ((c[1] - px) ** 2 + (c[2] - py) ** 2) ** 0.5))
    else:
        cands.sort(key=lambda c: -c[0])
    score, nx, ny, nr = cands[0]
    return {"x": round(nx, 4), "y": round(ny, 4), "r": round(nr, 4),
            "conf": round(min(1.0, score), 3)}


def _style_scene(small_bgr, mask):
    """实拍增强（视频线程里）：压暗+冷色调 + 人影冷青剪影 + 描边辉光。"""
    import numpy as np
    import cv2
    img = small_bgr.astype(np.float32) / 255.0
    out = img * np.array([0.78, 0.60, 0.55], np.float32)  # BGR：偏冷色
    if mask is not None:
        m = mask.astype(np.float32)
        sil = np.array([1.0, 0.88, 0.62], np.float32)  # BGR：冷青（B 高 R 低）
        person = sil[None, None, :] * 0.85 + img * 0.22
        a = (m * 0.72)[..., None]
        out = out * (1 - a) + person * a
        edge = np.clip(cv2.dilate(m, np.ones((9, 9), np.uint8)) - m, 0, 1)
        edge = cv2.GaussianBlur(edge, (0, 0), 4.0)
        out += edge[..., None] * np.array([1.0, 0.85, 0.55], np.float32)
    np.clip(out, 0, 1, out=out)
    return (out * 255).astype(np.uint8)


class VideoFeed:
    """独立视频线程：最新帧 → 320x240 → 剪影增强 → JPEG → UDP（只发最新帧，不排队）。

    与 pose/事件主循环完全解耦；主循环只做一次 frame.copy()+submit()。
    包格式: b"BKV1" + u32 seq + f64 t(感知时钟) + u16 w + u16 h + JPEG。
    """

    def __init__(self, host, port, fps=15.0):
        import threading
        self._lock = threading.Lock()
        self._frame = None
        self._has_new = False
        self._seq = 0
        self._stop = False
        self.W, self.H = 320, 240
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.addr = (host, port)
        self.fps = max(1.0, float(fps))
        self._seg = None
        self._seg_fail = False
        self._seg_tick = 0
        self._mask = None
        self._thread = threading.Thread(target=self._loop, daemon=True)
        self._thread.start()

    def submit(self, frame):
        with self._lock:
            self._frame = frame
            self._has_new = True

    def stop(self):
        self._stop = True

    def _get(self):
        with self._lock:
            if not self._has_new or self._frame is None:
                return None
            self._has_new = False
            return self._frame

    def _segment(self, small):
        if self._seg_fail:
            return None
        try:
            if self._seg is None:
                import mediapipe as mp
                self._seg = mp.solutions.selfie_segmentation.SelfieSegmentation(
                    model_selection=0)
            self._seg_tick += 1
            if self._seg_tick % 3 == 1:  # 每 3 帧算一次（约 5fps@15fps），省 CPU
                rgb = small[:, :, ::-1].copy()
                res = self._seg.process(rgb)
                m = res.segmentation_mask
                self._mask = (m > 0.45).astype("float32") if m is not None else None
            return self._mask
        except Exception:
            self._seg_fail = True
            return None

    def _loop(self):
        import time as _time
        import cv2
        interval = 1.0 / self.fps
        next_t = 0.0
        while not self._stop:
            now = _time.monotonic()
            if now < next_t:
                _time.sleep(min(0.005, max(0.0005, next_t - now)))
                continue
            next_t = now + interval
            frame = self._get()
            if frame is None:
                _time.sleep(0.005)
                next_t = _time.monotonic()
                continue
            small = cv2.resize(frame, (self.W, self.H), interpolation=cv2.INTER_AREA)
            mask = self._segment(small)
            styled = _style_scene(small, mask)
            ok, buf = cv2.imencode(".jpg", styled,
                                   [int(cv2.IMWRITE_JPEG_QUALITY), 55])
            if not ok:
                continue
            self._seq += 1
            header = struct.pack("<4sIdHH", b"BKV1", self._seq, now, self.W, self.H)
            try:
                self.sock.sendto(header + buf.tobytes(), self.addr)
            except OSError:
                pass


def build_frame_v2(players, t_wall, seq, stats=None, swapped=False, ball=None):
    """协议 v2 帧；顶层 pose/events 保留 P1 兼容旧客户端；ball 为球检测结果（可选）。"""
    p1 = players[0] if players else {"pose": {}, "events": []}
    return {"v": 2, "t": round(t_wall, 3), "seq": seq, "players": players,
            "swapped": swapped, "stats": stats or {},
            "pose": p1.get("pose", {}), "events": p1.get("events", []),
            "ball": ball or {}}


def _draw_skeleton(cv2, frame, landmarks, connections):
    """骨架叠加：左侧(奇数索引)绿、右侧橙、躯干白；只画身体不画脸。"""
    h, w = frame.shape[:2]
    lm_list = landmarks.landmark if hasattr(landmarks, 'landmark') else landmarks
    pts = [(int(lm.x * w), int(lm.y * h)) for lm in lm_list]
    for a, b in connections:
        if a < 11 or b < 11:
            continue
        la, lb = (a % 2 == 1), (b % 2 == 1)
        if la and lb:
            col = (0, 220, 0)
        elif (not la) and (not lb):
            col = (0, 140, 255)
        else:
            col = (235, 235, 235)
        cv2.line(frame, pts[a], pts[b], col, 2, cv2.LINE_AA)
    for i, p in enumerate(pts):
        if i < 11:
            continue
        col = (0, 220, 0) if i % 2 == 1 else (0, 140, 255)
        cv2.circle(frame, p, 4, col, -1, cv2.LINE_AA)


def _draw_hud(cv2, img, lines, event_text="", event_age=99.0):
    """左上角状态面板 + 顶部事件高亮（ASCII：cv2.putText 不支持中文）。"""
    h, w = img.shape[:2]
    line_h, pad = 24, 8
    box_w = min(560, w - 10)
    box_h = len(lines) * line_h + pad * 2
    roi = img[0:box_h, 0:box_w]
    dark = roi.copy()
    dark[:] = (18, 18, 18)
    cv2.addWeighted(dark, 0.58, roi, 0.42, 0, roi)
    for i, s in enumerate(lines):
        cv2.putText(img, s, (pad, pad + (i + 1) * line_h - 6),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.5, (236, 240, 240), 1, cv2.LINE_AA)
    if event_text and event_age < 0.6:
        cv2.putText(img, event_text, (w // 2 - 150, 96), cv2.FONT_HERSHEY_SIMPLEX,
                    1.25, (0, 230, 255), 3, cv2.LINE_AA)


def run_camera(args):
    import cv2
    import mediapipe as mp

    # 双人走 Tasks API PoseLandmarker num_poses=2（旧 solutions.Pose 只支持单人）；
    # 需要模型文件 pose_landmarker.task（--model 指定路径，缺失时打印下载地址退出）
    landmarker = None
    legacy_pose = None
    if args.players > 1:
        import os
        if not os.path.exists(args.model):
            print("双人模式需要 PoseLandmarker 模型文件:", args.model)
            print("下载: https://storage.googleapis.com/mediapipe-models/pose_landmarker/"
                  "pose_landmarker_lite/float16/latest/pose_landmarker_lite.task")
            print("放到该路径或用 --model 指定；单人模式 --players 1 不需要模型文件")
            return 2
        from mediapipe.tasks import python as mp_tasks
        from mediapipe.tasks.python import vision as mp_vision
        opts = mp_vision.PoseLandmarkerOptions(
            base_options=mp_tasks.BaseOptions(model_asset_path=args.model),
            running_mode=mp_vision.RunningMode.VIDEO,
            num_poses=args.players,
            min_pose_detection_confidence=0.5,
            min_tracking_confidence=0.5)
        landmarker = mp_vision.PoseLandmarker.create_from_options(opts)
    else:
        legacy_pose = mp.solutions.pose.Pose(
            model_complexity=1, min_detection_confidence=0.5,
            min_tracking_confidence=0.5)

    cap = cv2.VideoCapture(args.video if args.video else args.camera)
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, 1280)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 720)
    # 驱动缓冲只留 1 帧：推理慢时宁可丢旧帧，也不要队列积压把延迟越拖越大
    cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
    if not args.video and not cap.isOpened():
        # 摄像头可能被上一个进程短暂占用/驱动刚就绪：重试几秒再判失败
        for _ in range(10):
            time.sleep(0.5)
            cap.release()
            cap = cv2.VideoCapture(args.camera)
            cap.set(cv2.CAP_PROP_FRAME_WIDTH, 1280)
            cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 720)
            cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
            if cap.isOpened():
                break
        if not cap.isOpened():
            # 明确报错：设备断开/被占用时旧实现静默退出，只剩守护空转重启
            print("摄像头打开失败: index %d（设备断开或被占用？）" % args.camera, flush=True)
            return 3
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    video_feed = None
    if args.video_stream:
        video_feed = VideoFeed(args.host, args.video_port, fps=args.video_fps)
        print("实拍画面流 udp:%d @%.0ffps（独立线程）" % (args.video_port, args.video_fps),
              flush=True)
    tracker = PlayerTracker(args.players)
    pending = []  # [player_id, event, repeat_left]
    event_seq = 0
    video_mode = bool(args.video)
    fps = 30.0
    if video_mode:
        fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
        if fps <= 1.0:
            fps = 30.0
    video_start = time.monotonic()
    frame_i = 0
    sent = 0
    send_errors = 0
    infer_ms = 0.0
    fps_ema = 30.0
    last_wall = None
    last_event_text = ""
    last_event_wall = -99.0
    last_ball = None  # 上一帧球位置（用于追踪）
    connections = mp.solutions.pose.POSE_CONNECTIONS
    print("请站到镜头前校准 2 秒（站直不动）%s..." %
          ("，双人左 P1 右 P2" if args.players > 1 else ""), flush=True)
    read_failures = 0
    while cap.isOpened():
        ok, frame = cap.read()
        if not ok or frame is None:
            if video_mode:
                break
            # 摄像头被拔/驱动抖动：退避重连而不是直接退出（守护重启是最后一道防线）
            read_failures += 1
            if read_failures > 30:
                break
            time.sleep(min(0.1 * read_failures, 1.0))
            if read_failures in (5, 15):
                cap.release()
                cap = cv2.VideoCapture(args.camera)
                cap.set(cv2.CAP_PROP_FRAME_WIDTH, 1280)
                cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 720)
                cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
            continue
        read_failures = 0
        frame_start = time.monotonic()
        if video_feed is not None:
            video_feed.submit(frame.copy())  # 交给独立视频线程（预览会在 frame 上画骨架，先拷）
        t = frame_i / fps if video_mode else frame_start
        frame_i += 1
        if video_mode:
            infer_src = frame
        else:
            # 等比下采样到宽 640：旧实现强制 640x360，4:3 摄像头画面被拉伸，
            # 骨骼横向比例失真。INTER_AREA 适合缩小。
            fh, fw = frame.shape[:2]
            scale = 640.0 / max(1, fw)
            infer_src = cv2.resize(frame, (640, max(1, int(round(fh * scale)))),
                                   interpolation=cv2.INTER_AREA) if scale < 1.0 else frame
        rgb = cv2.cvtColor(infer_src, cv2.COLOR_BGR2RGB)
        t_inf = time.monotonic()
        raw = []  # (world_landmarks, hip_img_x, draw_landmarks)
        if landmarker is not None:
            img = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
            res = landmarker.detect_for_video(img, int(frame_start * 1000))
            for wl, pl in zip(res.pose_world_landmarks or [], res.pose_landmarks or []):
                raw.append(([(lm.x, lm.y, lm.z) for lm in wl],
                            (pl[L_HIP].x + pl[R_HIP].x) / 2, pl))
        else:
            res = legacy_pose.process(rgb)
            if res.pose_world_landmarks:
                lm = res.pose_landmarks.landmark
                raw.append(([(p.x, p.y, p.z) for p in res.pose_world_landmarks.landmark],
                            (lm[L_HIP].x + lm[R_HIP].x) / 2, lm))
        infer_ms = (time.monotonic() - t_inf) * 1000.0
        if last_wall is not None and frame_start > last_wall:
            fps_ema = fps_ema * 0.9 + (1.0 / (frame_start - last_wall)) * 0.1
        last_wall = frame_start

        detections = []
        for world, hip_x, draw_lm in raw:
            if not _valid_world(world) or not math.isfinite(hip_x):
                continue
            pose_dict, feat = landmarks_to_pose(world, args.flip_x)
            # 验证页骨骼叠加：图像归一化坐标（不传画面流，省带宽与隐私）
            pts = [[round(float(draw_lm[i].x), 3), round(float(draw_lm[i].y), 3)]
                   for i in DEBUG_IDX]
            detections.append({"feat": feat, "pose": pose_dict,
                               "aspect": round(frame.shape[1] / max(1.0, float(frame.shape[0])), 3),
                               "hip_img_x": hip_x, "points": pts})
        players = tracker.update(detections, t)
        for pl in players:
            for e in pl["events"]:
                event_seq += 1
                e["event_id"] = event_seq
                e["src_seq"] = frame_i
                e["t_event"] = round(frame_start, 3)
                e["player_id"] = pl["id"]
                pending.append([pl["id"], e, max(1, min(10, args.event_repeat))])
                print("EVENT", e, flush=True)
                last_event_text = "P%d %s  %.2f" % (pl["id"] + 1, e["action"],
                                                    float(e.get("amplitude", 0.0)))
                last_event_wall = time.monotonic()
            pl["events"] = []
        for pid, e, _r in pending:
            players[pid]["events"].append(e)
        for item in pending:
            item[2] -= 1
        pending = [i for i in pending if i[2] > 0]
        if len(pending) > 64:
            pending = pending[-64:]  # 异常事件洪泛上限
        ball = detect_ball(frame, last_ball) if args.ball else None
        if ball is not None:
            last_ball = ball
        if args.dump_frames and frame_i % 15 == 0 and frame_i < 240:
            try:
                import os as _os
                _os.makedirs(args.dump_frames, exist_ok=True)
                cv2.imwrite(_os.path.join(args.dump_frames, "f%04d.jpg" % frame_i), frame)
            except Exception:
                pass
        msg = build_frame_v2(players, frame_start, frame_i,
                             {"fps": round(fps_ema, 1), "infer_ms": round(infer_ms, 1),
                              "drop": send_errors},
                             swapped=tracker.swapped, ball=ball)
        try:
            sock.sendto(json.dumps(msg, separators=(",", ":")).encode("utf-8"), (args.host, args.port))
            sent += 1
        except OSError:
            send_errors += 1

        if args.preview:
            for _w, _x, draw_lm in raw:
                _draw_skeleton(cv2, frame, draw_lm, connections)
            disp = cv2.flip(frame, 1)
            lines = ["players: " + "  ".join(
                        "P%d %s calib %d%%" % (p["id"] + 1, p["status"], p["calib"] * 100)
                        for p in players),
                     "fps %.1f  infer %.1f ms  sent %d  err %d  flip_x %s%s" % (
                         fps_ema, infer_ms, sent, send_errors,
                         "ON" if args.flip_x else "off",
                         "  SWAPPED! return to sides" if tracker.swapped else "")]
            if not raw:
                lines.append("no landmarks: stand in frame, distance ~1.5m")
            _draw_hud(cv2, disp, lines, last_event_text, time.monotonic() - last_event_wall)
            if not raw:
                cv2.putText(disp, "NO PERSON DETECTED", (disp.shape[1] // 2 - 220, disp.shape[0] // 2),
                            cv2.FONT_HERSHEY_SIMPLEX, 1.2, (0, 0, 255), 3, cv2.LINE_AA)
            cv2.imshow("perception", disp)
            if cv2.waitKey(1) & 0xFF == ord("q"):
                break
        wait = (video_start + frame_i / fps - time.monotonic()) if video_mode \
            else (frame_start + 1.0 / 30.0 - time.monotonic())
        if wait > 0:
            time.sleep(wait)
    if video_feed is not None:
        video_feed.stop()
    cap.release()
    sock.close()
    if legacy_pose is not None:
        legacy_pose.close()
    if landmarker is not None:
        landmarker.close()
    if args.preview:
        cv2.destroyAllWindows()
    return 0


def selftest():
    """合成骨骼点验证换算方向。world 坐标: x 图像右, y 下, z 小=近摄像头。"""
    def person(left_arm="down", squat=0.0, jump=0.0, lw=None, rw=None, la=None, ra=None):
        # lw/rw/la/ra: (x,y) world 坐标覆盖左/右腕、左/右踝（STEP/HAND 用例）
        # 站立: 髋原点, 肩 y=-0.55, 头 y=-0.75, 膝 y=0.45, 踝 y=0.9
        p = [(0.0, 0.0, 0.0)] * 33
        p = list(p)
        dy = squat - jump  # 下蹲髋下移(y+), 跳髋上移
        p[L_HIP], p[R_HIP] = (0.10, dy, 0.0), (-0.10, dy, 0.0)  # 左髋在图像右侧
        p[L_SH], p[R_SH] = (0.20, -0.55 + dy, 0.0), (-0.20, -0.55 + dy, 0.0)
        p[NOSE] = (0.0, -0.75 + dy, -0.05)
        knee_fwd = -0.25 * (squat / 0.4) if squat else 0.0  # 蹲时膝朝摄像头(z-)
        p[L_KNEE], p[R_KNEE] = (0.11, 0.45, knee_fwd), (-0.11, 0.45, knee_fwd)
        p[L_ANK], p[R_ANK] = (0.11, 0.90 - jump, 0.05 * (squat / 0.4)), (-0.11, 0.90 - jump, 0.05 * (squat / 0.4))
        if left_arm == "up":  # 贴近中线直举（不进上方位象限 → RAISE）
            p[L_EL], p[L_WR] = (0.20, -0.85 + dy, 0.0), (0.16, -1.15 + dy, 0.0)
        else:
            p[L_EL], p[L_WR] = (0.24, -0.28 + dy, 0.0), (0.26, -0.02 + dy, 0.0)
        p[R_EL], p[R_WR] = (-0.24, -0.28 + dy, 0.0), (-0.26, -0.02 + dy, 0.0)
        for idx, ov in ((L_WR, lw), (R_WR, rw), (L_ANK, la), (R_ANK, ra)):
            if ov is not None:
                p[idx] = (ov[0], ov[1], p[idx][2])
        return p

    fails = []
    def check(name, cond):
        print(("PASS " if cond else "FAIL ") + name)
        if not cond:
            fails.append(name)

    pose, feat = landmarks_to_pose(person())
    check("站立左上臂方向向下", pose["dirs"]["leftUpperArm"][1] < -0.9)
    check("站立大腿角≈0", abs(pose["bones"]["leftUpperLeg"][0]) < 5)
    pose, feat = landmarks_to_pose(person(left_arm="up"))
    check("举左手→leftUpperArm 上举(y>0.9)", pose["dirs"]["leftUpperArm"][1] > 0.9)
    check("举左手→左腕高过肩", feat["left_wrist_above_shoulder"] > 0.4)
    check("举左手→右腕不高过肩", feat["right_wrist_above_shoulder"] < 0)
    pose, feat = landmarks_to_pose(person(squat=0.4))
    check("下蹲膝弯>60°", feat["left_knee_angle"] > 60)
    check("下蹲大腿前抬>30°", feat["left_thigh_raise"] > 30)

    det = ActionDetector(calib_seconds=1.0)
    t = 0.0
    for i in range(40):  # 校准站立
        _, f = landmarks_to_pose(person())
        det.update(f, t); t += 1 / 30
    check("校准完成", det.baseline is not None)
    ev = []
    for i in range(30):
        _, f = landmarks_to_pose(person(squat=0.4))
        e, hy = det.update(f, t); ev += e; t += 1 / 30
    check("下蹲触发 SQUAT 且 hips_y<0", any(e["action"] == "SQUAT" for e in ev) and hy < -0.3)
    ev = []
    for i in range(30):
        _, f = landmarks_to_pose(person(left_arm="up"))
        e, hy = det.update(f, t); ev += e; t += 1 / 30
    check("举左手触发 RAISE_LEFT 不触发 RIGHT",
          any(e["action"] == "RAISE_LEFT" for e in ev) and not any(e["action"] == "RAISE_RIGHT" for e in ev))
    # --- STEP_1..4 / HAND 四方位（每例新鲜检测器校准后动作） ---
    def run_case(frames, flip=False):
        d = ActionDetector(calib_seconds=1.0)
        tt = 0.0
        for _ in range(40):
            _, f = landmarks_to_pose(person(), flip)
            d.update(f, tt); tt += 1 / 30
        out = []
        for kw in frames:
            _, f = landmarks_to_pose(person(**kw), flip)
            e, _ = d.update(f, tt); out += [x["action"] for x in e]; tt += 1 / 30
        return out

    def step_frames(side, x, lift=0.12):
        key = "la" if side == "left" else "ra"
        return [{key: (x, 0.90 - lift)}] * 6 + [{key: (x, 0.90)}] * 6

    def hand_frames(key, xy):
        return [{key: xy}] * 10

    ev = run_case([{}] * 60)
    check("站立静止不误触 STEP/HAND",
          not any(a.startswith(("STEP", "HAND")) for a in ev))
    for name, frames, want, forbid in (
            ("STEP_1 左脚落左外", step_frames("left", 0.30), "STEP_1", ("STEP_3", "STEP_4")),
            ("STEP_2 左脚原地踏左内", step_frames("left", 0.11), "STEP_2", ("STEP_1",)),
            ("STEP_3 右脚原地踏右内", step_frames("right", -0.11), "STEP_3", ("STEP_4",)),
            ("STEP_4 右脚落右外", step_frames("right", -0.30), "STEP_4", ("STEP_1", "STEP_2")),
            ("HAND_LEFT_UP 左上伸手", hand_frames("lw", (0.42, -0.85)), "HAND_LEFT_UP", ("RAISE_LEFT",)),
            ("HAND_LEFT_DOWN 左下伸手", hand_frames("lw", (0.48, 0.15)), "HAND_LEFT_DOWN", ()),
            ("HAND_RIGHT_UP 右上伸手", hand_frames("rw", (-0.42, -0.85)), "HAND_RIGHT_UP", ("RAISE_RIGHT",)),
            ("HAND_RIGHT_DOWN 右下伸手", hand_frames("rw", (-0.48, 0.15)), "HAND_RIGHT_DOWN", ())):
        ev = run_case(frames)
        check(name + " 触发且不串扰/不双触发",
              ev.count(want) == 1 and not any(a in ev for a in forbid))
    ev = run_case(hand_frames("lw", (0.03, -0.85)))  # 中线附近高举
    check("手在中线附近不触发 HAND_LEFT_UP", "HAND_LEFT_UP" not in ev)
    ev = run_case(step_frames("left", 0.30, lift=0.03))  # 小挪步
    check("小挪步(峰值<0.07)不触发 STEP", not any(a.startswith("STEP") for a in ev))
    ev = run_case(step_frames("left", 0.30), flip=True)
    check("--flip-x 左脚落左外仍 STEP_1", ev.count("STEP_1") == 1)
    ev = run_case(hand_frames("lw", (0.42, -0.85)), flip=True)
    check("--flip-x 左上伸手仍 HAND_LEFT_UP", ev.count("HAND_LEFT_UP") == 1)

    # --- PAUSE 交叉双臂（保持 0.8s 触发、短暂交叉不触发、解开复位、快速扫过不触发） ---
    cross = {"lw": (-0.15, -0.25), "rw": (0.15, -0.25)}
    ev = run_case([cross] * 10)  # 0.33s
    check("交叉 0.33s 不触发 PAUSE", "PAUSE" not in ev)
    ev = run_case([cross] * 22)  # 0.73s < 0.8s
    check("交叉 0.73s 不触发 PAUSE", "PAUSE" not in ev)
    ev = run_case([cross] * 30)
    check("交叉保持>=0.8s 触发 PAUSE 一次", ev.count("PAUSE") == 1)
    ev = run_case([cross] * 30 + [{}] * 10 + [cross] * 30)
    check("解开后再次交叉可再触发 PAUSE", ev.count("PAUSE") == 2)
    ev = run_case([{"lw": (-0.15, -0.25)}] * 30)  # 只一腕越中线
    check("单腕越中线不触发 PAUSE", "PAUSE" not in ev)
    ev = run_case([{"lw": (-0.15, 0.30), "rw": (0.15, 0.30)}] * 30)  # 腹部以下交叉
    check("低位交叉不触发 PAUSE", "PAUSE" not in ev)
    # 手臂快速扫过中线（如伸手/出拳收手）：位置越过中线但速度高 → 不误触暂停
    sweep = [{"lw": (-0.30 if i % 2 else -0.18, -0.25),
              "rw": (0.18 if i % 2 else 0.30, -0.25)} for i in range(30)]
    ev = run_case(sweep)
    check("快速扫过中线不触发 PAUSE", "PAUSE" not in ev)

    # --- 双人跟踪：左右就位、独立检测器、身份保持、换位、丢失 ---
    def det_of(kw, img_x):
        pose_d, f = landmarks_to_pose(person(**kw))
        return {"feat": f, "pose": pose_d, "hip_img_x": img_x}
    tr = PlayerTracker(2, calib_seconds=1.0); tt = 0.0
    for _ in range(40):  # 两人校准（左 P1 右 P2）
        pl = tr.update([det_of({}, 0.30), det_of({}, 0.70)], tt); tt += 1 / 30
    check("双人校准完成且 tracking",
          all(p["status"] == "tracking" and p["calib"] == 1.0 for p in pl))
    ev1, ev2 = [], []
    for _ in range(30):  # P1 下蹲 P2 站立
        pl = tr.update([det_of({"squat": 0.4}, 0.30), det_of({}, 0.70)], tt); tt += 1 / 30
        ev1 += [e["action"] for e in pl[0]["events"]]
        ev2 += [e["action"] for e in pl[1]["events"]]
    check("P1 下蹲只 P1 出 SQUAT（检测器隔离）", "SQUAT" in ev1 and "SQUAT" not in ev2)
    # 身份保持：两人缓慢交叉，P1 应跟随到右侧并报 swapped
    for i in range(61):
        x1 = 0.30 + 0.40 * i / 60; x2 = 0.70 - 0.40 * i / 60
        pl = tr.update([det_of({}, x1), det_of({}, x2)], tt); tt += 1 / 30
    for _ in range(30):
        pl = tr.update([det_of({}, 0.70), det_of({}, 0.30)], tt); tt += 1 / 30
    check("交叉后身份跟随人且 swapped 提示", tr.swapped and abs(tr.slots[0]["hip_img_x"] - 0.70) < 0.01)
    for _ in range(40):  # P2 离开画面
        pl = tr.update([det_of({}, 0.70)], tt); tt += 1 / 30
    check("一人离开 status=lost 另一人 tracking",
          pl[1]["status"] == "lost" and pl[0]["status"] == "tracking")
    frame = build_frame_v2(pl, 123.456, 7, {"fps": 30.0}, swapped=tr.swapped)
    check("协议 v2 帧 players[]+兼容顶层 pose/events",
          frame["v"] == 2 and len(frame["players"]) == 2 and "pose" in frame and "events" in frame)
    # --- 稳定性：坏骨骼点整帧拒绝、校准样本有上限 ---
    check("NaN 骨骼点被拒绝", not _valid_world([(float("nan"), 0, 0)] * 33))
    check("短骨骼点被拒绝", not _valid_world([(0, 0, 0)] * 10))
    d2 = ActionDetector(calib_seconds=100.0)
    _, f0 = landmarks_to_pose(person())
    for i in range(1000):
        d2.update(f0, i / 240.0)
    check("校准样本有上限", len(d2.samples) <= 180)
    _pd, _fd = landmarks_to_pose(person(left_arm="up"))
    _dm = ActionDetector().debug_metrics(_fd, -0.2)
    check("debug指标齐全", _dm["hips_y"] == -0.2 and _dm["wrist_l"] > 0.25
          and _dm["ankle_l"] == 0.0 and len(DEBUG_IDX) == 13)
    # --- 球检测：合成橙圆可检出、空图/绿圆不误报 ---
    import numpy as np
    import cv2 as _cv2
    _img = np.zeros((360, 480, 3), dtype=np.uint8)
    _cv2.circle(_img, (300, 150), 60, (0, 140, 255), -1)  # BGR 橙
    _b = detect_ball(_img)
    check("橙圆可检出", _b is not None and abs(_b["x"] - 300 / 480) < 0.05
          and abs(_b["y"] - 150 / 360) < 0.05 and 0.08 < _b["r"] < 0.16
          and _b["conf"] > 0.0)
    check("空图不误报", detect_ball(np.zeros((360, 480, 3), dtype=np.uint8)) is None)
    _g = np.zeros((360, 480, 3), dtype=np.uint8)
    _cv2.circle(_g, (240, 180), 60, (0, 200, 0), -1)  # BGR 绿
    check("绿圆不误报", detect_ball(_g) is None)
    print("SELFTEST", "ALL PASS" if not fails else f"FAILURES {fails}")
    return 1 if fails else 0


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--camera", type=int, default=0)
    ap.add_argument("--video", default="")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=9527)
    ap.add_argument("--flip-x", action="store_true", help="左右反了时加")
    ap.add_argument("--preview", action="store_true")
    ap.add_argument("--no-ball", dest="ball", action="store_false",
                    help="关闭橙色球检测（默认开启）")
    ap.add_argument("--video-stream", dest="video_stream", action="store_true",
                    help="开启实拍画面流（默认关；篮球改用骨骼人影）")
    ap.add_argument("--dump-frames", default="",
                    help="调试：把原始摄像头帧存到该目录（每 15 帧一张）")
    ap.add_argument("--video-port", type=int, default=9528,
                    help="实拍画面 UDP 端口（默认 9528）")
    ap.add_argument("--video-fps", type=float, default=15.0,
                    help="实拍画面帧率上限（默认 15）")
    ap.add_argument("--event-repeat", type=int, default=1,
                    help="事件重复发送帧数（默认1；游戏端按 event_id 去重，"
                         "丢包环境可调大）")
    ap.add_argument("--players", type=int, default=1, choices=(1, 2),
                    help="2=双人同框（Tasks PoseLandmarker num_poses=2，需 --model）")
    ap.add_argument("--model", default="",
                    help="双人模式模型文件路径（默认 exe/脚本同目录 pose_landmarker.task）")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if not (0 < args.port < 65536):
        ap.error("--port out of range")
    args.event_repeat = max(1, min(10, args.event_repeat))
    if not args.model:
        # 打包（PyInstaller frozen）时模型放 exe 同目录；开发期放脚本同目录
        import os, sys
        base = (os.path.dirname(sys.executable) if getattr(sys, "frozen", False)
                else os.path.dirname(os.path.abspath(__file__)))
        args.model = os.path.join(base, "pose_landmarker.task")
    raise SystemExit(selftest() if args.selftest else run_camera(args))
