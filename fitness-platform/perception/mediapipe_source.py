"""真实感知端：摄像头/视频 → MediaPipe Pose 33 点 → 协议 v1 帧 → UDP 9527。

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
import time

# MediaPipe Pose 33 点索引
NOSE, L_SH, R_SH, L_EL, R_EL, L_WR, R_WR = 0, 11, 12, 13, 14, 15, 16
L_HIP, R_HIP, L_KNEE, R_KNEE, L_ANK, R_ANK = 23, 24, 25, 26, 27, 28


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


def landmarks_to_pose(world, flip_x=False):
    """33 个 world landmarks [(x,y,z),...] → (pose dict, 特征 dict)。纯数学，可自测。"""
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

    def _fire(self, events, action, amp, t, cooldown=0.5):
        if t >= self.cooldown_until.get(action, 0.0):
            events.append({"action": action, "amplitude": round(max(0.0, min(1.0, amp)), 2)})
            self.cooldown_until[action] = t + cooldown

    def update(self, feat, t):
        """返回 (events, hips_y_m)。校准期返回 ([], 0)。"""
        if self.t0 is None:
            self.t0 = t
        if self.baseline is None:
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
        scale = max(0.8, min(1.2, b["torso"] / 0.55)) if b["torso"] else 1.0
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


def _draw_skeleton(cv2, frame, landmarks, connections):
    """骨架叠加：左侧(奇数索引)绿、右侧橙、躯干白；只画身体不画脸。"""
    h, w = frame.shape[:2]
    pts = [(int(lm.x * w), int(lm.y * h)) for lm in landmarks.landmark]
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

    cap = cv2.VideoCapture(args.video if args.video else args.camera)
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, 1280)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 720)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    det = ActionDetector()
    pending = []
    event_seq = 0

    # 视频模式：按视频帧率走时间轴（原来用真实时钟且不节流 → 出拳腕速这类依赖 dt 的
    # 判定完全失真，且整段视频的动作几秒内全发出去）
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
    connections = mp.solutions.pose.POSE_CONNECTIONS

    with mp.solutions.pose.Pose(model_complexity=1, min_detection_confidence=0.5,
                                min_tracking_confidence=0.5) as pose:
        print("请站到镜头前校准 2 秒（站直不动）...", flush=True)
        while cap.isOpened():
            ok, frame = cap.read()
            if not ok:
                break
            frame_start = time.monotonic()
            if video_mode:
                t = frame_i / fps
                frame_i += 1
            else:
                t = frame_start
                frame_i += 1
            # 相机模式推理输入降到 640x360（MediaPipe 内部本就会缩放，省掉转换/拷贝）
            infer_src = frame if video_mode else cv2.resize(frame, (640, 360))
            t_inf = time.monotonic()
            res = pose.process(cv2.cvtColor(infer_src, cv2.COLOR_BGR2RGB))
            infer_ms = (time.monotonic() - t_inf) * 1000.0
            if last_wall is not None and frame_start > last_wall:
                fps_ema = fps_ema * 0.9 + (1.0 / (frame_start - last_wall)) * 0.1
            last_wall = frame_start

            feat = None
            hips_y = 0.0
            if res.pose_world_landmarks:
                world = [(lm.x, lm.y, lm.z) for lm in res.pose_world_landmarks.landmark]
                pose_dict, feat = landmarks_to_pose(world, args.flip_x)
                events, hips_y = det.update(feat, t)
                pose_dict["hips_y"] = hips_y
                for e in events:
                    # 协议 v1.1：event_id 全局递增供游戏端按 ID 去重；
                    # t_event 为动作判定时刻的单调时钟（视频模式用墙钟，
                    # 供游戏端时钟对齐换算事件发生时刻）
                    event_seq += 1
                    e["event_id"] = event_seq
                    e["src_seq"] = frame_i
                    e["t_event"] = round(frame_start, 3)
                    pending.append([e, max(1, args.event_repeat)])
                    print("EVENT", e, flush=True)
                    last_event_text = "%s  %.2f" % (e.get("action", ""), float(e.get("amplitude", 0.0)))
                    last_event_wall = time.monotonic()
            else:
                pose_dict = {"hips_y": 0.0, "bones": {}, "dirs": {}}
            send = []
            for item in pending:
                send.append(item[0])
                item[1] -= 1
            pending = [i for i in pending if i[1] > 0]
            # t 必须是发送端单调墙钟（时钟对齐用）；视频模式 t 是视频时间轴，
            # 故统一用 frame_start
            msg = {"v": 1, "t": round(frame_start, 3), "seq": frame_i,
                   "pose": pose_dict, "events": send}
            try:
                sock.sendto(json.dumps(msg).encode("utf-8"), (args.host, args.port))
                sent += 1
            except OSError:
                send_errors += 1

            if args.preview:
                if res.pose_landmarks:
                    _draw_skeleton(cv2, frame, res.pose_landmarks, connections)
                disp = cv2.flip(frame, 1)  # 镜像：预览左右与游戏里 Avatar 一致
                if det.baseline is None:
                    pct = 0
                    if det.t0 is not None:
                        pct = int(max(0.0, min(1.0, (t - det.t0) / det.calib_seconds)) * 100)
                    calib = "calib: %d%%  (stand still)" % pct
                else:
                    calib = "calib: OK"
                lines = [calib,
                         "pose: %s" % ("detected" if feat is not None else "NOT DETECTED"),
                         "fps %.1f  infer %.1f ms  sent %d  err %d  flip_x %s" % (
                             fps_ema, infer_ms, sent, send_errors, "ON" if args.flip_x else "off")]
                if feat is not None:
                    ankle_lift = min(feat["left_ankle_y"], feat["right_ankle_y"]) - (
                        det.baseline["ankle_y"] if det.baseline else feat["left_ankle_y"])
                    lines += [
                        "hips_y %+.2f  (squat < -0.18)  ankle_lift %+.2f (jump > 0.06)" % (hips_y, ankle_lift),
                        "wrist_above_sh L %+.2f R %+.2f  (raise > 0.25)" % (
                            feat["left_wrist_above_shoulder"], feat["right_wrist_above_shoulder"]),
                        "ankle_x L %+.2f R %+.2f lift L %+.2f R %+.2f  (step peak > 0.07, out > ~0.19)" % (
                            feat["left_ankle"][0], feat["right_ankle"][0],
                            feat["left_ankle_y"] - (det.baseline["left_ankle_y"] if det.baseline else feat["left_ankle_y"]),
                            feat["right_ankle_y"] - (det.baseline["right_ankle_y"] if det.baseline else feat["right_ankle_y"])),
                        "knee L %5.1f R %5.1f (squat > 45)  thigh L %5.1f R %5.1f (high_knee > 55)" % (
                            feat["left_knee_angle"], feat["right_knee_angle"],
                            feat["left_thigh_raise"], feat["right_thigh_raise"]),
                        "state: " + " ".join(
                            "%s:%s" % (k, "ON" if det.state.get(k) else "off") for k in sorted(det.state))]
                else:
                    lines.append("no landmarks: stand in frame, distance ~1.5m")
                _draw_hud(cv2, disp, lines, last_event_text, time.monotonic() - last_event_wall)
                if feat is None:
                    cv2.putText(disp, "NO PERSON DETECTED", (disp.shape[1] // 2 - 220, disp.shape[0] // 2),
                                cv2.FONT_HERSHEY_SIMPLEX, 1.2, (0, 0, 255), 3, cv2.LINE_AA)
                cv2.imshow("perception", disp)
                if cv2.waitKey(1) & 0xFF == ord("q"):
                    break

            # 节流：协议目标 30fps；视频模式按视频自身帧率回放
            if video_mode:
                wait = video_start + frame_i / fps - time.monotonic()
            else:
                wait = frame_start + 1.0 / 30.0 - time.monotonic()
            if wait > 0:
                time.sleep(wait)
    cap.release()
    if args.preview:
        cv2.destroyAllWindows()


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
    ap.add_argument("--event-repeat", type=int, default=1,
                    help="事件重复发送帧数（默认1；游戏端按 event_id 去重，"
                         "丢包环境可调大）")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    raise SystemExit(selftest() if args.selftest else run_camera(args))
