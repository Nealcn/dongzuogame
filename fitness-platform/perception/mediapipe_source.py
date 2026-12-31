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
import os
import socket
import struct
import time

# MediaPipe Pose 33 点索引
NOSE, L_SH, R_SH, L_EL, R_EL, L_WR, R_WR = 0, 11, 12, 13, 14, 15, 16
L_HIP, R_HIP, L_KNEE, R_KNEE, L_ANK, R_ANK = 23, 24, 25, 26, 27, 28
# 验证页骨骼叠加用的图像坐标点（鼻/肩肘腕/髋膝踝），顺序与客户端连线表一致
DEBUG_IDX = [NOSE, L_SH, R_SH, L_EL, R_EL, L_WR, R_WR,
             L_HIP, R_HIP, L_KNEE, R_KNEE, L_ANK, R_ANK]

VIS_MIN = 0.5  # 关键关节可见度门控下限（配置 vis_min 可覆盖）

# 阈值/冷却/滤波参数集中默认值；perception_config.json（同目录）覆盖，
# --config 可指定其它文件。改配置无需改代码；非法/缺失值回退到此处。
DEFAULT_CONFIG = {
    "vis_min": VIS_MIN, "calib_min_samples": 15, "candidate_timeout": 3.0,
    "squat_hip_drop": 0.18, "squat_knee_deg": 45.0, "squat_reset_hip": -0.06,
    "jump_ankle_lift": 0.06, "jump_hip_rise": 0.04, "jump_reset_lift": 0.02,
    "raise_above": 0.25, "raise_reset_above": 0.03,
    "hand_up_above": 0.10, "hand_up_lat": 0.20,
    "hand_down_lat": 0.36, "hand_down_max_above_hip": 0.12,
    "hand_down_lat_off": 0.28, "hand_down_reset_above_hip": 0.25,
    "balance_lift": 0.15, "balance_other_max": 0.05, "balance_hip_max": 0.04,
    "high_knee_deg": 55.0, "high_knee_reset_deg": 25.0,
    "step_lift_on": 0.045, "step_lift_peak": 0.07, "step_land": 0.02,
    "step_out_min": 0.19, "step_out_extra": 0.08, "step_out_max": 0.26,
    "step_cross_max": 0.06, "step_max_air": 1.2,
    "pause_cross_lat": 0.10, "pause_wrist_gap": 0.45,
    "pause_chest_bot": 0.12, "pause_chest_top": 0.02,
    "pause_hold": 0.8, "pause_quiet_speed": 0.9,
    "punch_vz": 1.6,
    "cooldown_default": 0.5, "cooldown_rhythm": 0.30, "cooldown_pause": 1.0,
    "scale_min": 0.6, "scale_max": 1.6, "scale_ref_torso": 0.55,
    "tracker_vel_alpha": 0.4, "fps_ema_alpha": 0.1,
}
CONFIG_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                           "perception_config.json")


def load_config(path=None):
    """读集中配置：DEFAULT_CONFIG 为底，JSON 文件覆盖同名数值键。
    文件缺失/损坏/值非法时回退默认（不抛错，感知端不能因配置挂掉）。"""
    cfg = dict(DEFAULT_CONFIG)
    p = path or CONFIG_PATH
    try:
        with open(p, encoding="utf-8") as fh:
            data = json.load(fh)
    except (OSError, ValueError):
        return cfg
    if isinstance(data, dict):
        for k, v in data.items():
            if k in cfg and isinstance(v, (int, float)) and not isinstance(v, bool) \
                    and math.isfinite(float(v)):
                cfg[k] = type(cfg[k])(v) if isinstance(cfg[k], int) else float(v)
    return cfg


def clamp01(x):
    try:
        x = float(x)
    except (TypeError, ValueError):
        return 0.0
    if not math.isfinite(x):
        return 0.0
    return max(0.0, min(1.0, x))


def confidence_from_margin(margin, visibility=1.0):
    """阈值裕度 -> confidence：刚过阈值 0.5，随裕度单调上升趋近 1；
    可见度低时整体打折。margin 为相对阈值的归一化超出量（>=0）。"""
    m = max(0.0, float(margin)) if math.isfinite(float(margin)) else 0.0
    base = 0.5 + 0.5 * (1.0 - math.exp(-m))
    return round(clamp01(base * (0.7 + 0.3 * clamp01(visibility))), 3)


# 每动作关键关节：可见度门控取集合内最小值，低于 vis_min 不触发该动作。
ACTION_KEY_JOINTS = {
    "SQUAT": (L_HIP, R_HIP, L_KNEE, R_KNEE),
    "JUMP": (L_HIP, R_HIP, L_ANK, R_ANK),
    "RAISE_LEFT": (L_SH, L_EL, L_WR), "HAND_LEFT_UP": (L_SH, L_EL, L_WR),
    "HAND_LEFT_DOWN": (L_SH, L_EL, L_WR),
    "RAISE_RIGHT": (R_SH, R_EL, R_WR), "HAND_RIGHT_UP": (R_SH, R_EL, R_WR),
    "HAND_RIGHT_DOWN": (R_SH, R_EL, R_WR),
    "BALANCE": (L_HIP, R_HIP, L_ANK, R_ANK),
    "HIGH_KNEE": (L_HIP, R_HIP, L_KNEE, R_KNEE),
    "STEP_1": (L_HIP, L_KNEE, L_ANK), "STEP_2": (L_HIP, L_KNEE, L_ANK),
    "STEP_3": (R_HIP, R_KNEE, R_ANK), "STEP_4": (R_HIP, R_KNEE, R_ANK),
    "PUNCH": (L_WR, R_WR),
    "PAUSE": (L_SH, R_SH, L_WR, R_WR),
}
CALIB_KEY_JOINTS = (L_SH, R_SH, L_HIP, R_HIP, L_KNEE, R_KNEE, L_ANK, R_ANK)
# 单事件 phase 语义：每动作仍只发一个事件（不发三段），phase 标触发点性质。
ACTION_PHASE = {"STEP_1": "completed", "STEP_2": "completed",
                "STEP_3": "completed", "STEP_4": "completed",
                "PAUSE": "completed", "PUNCH": "peak"}


def vis_at(vis, idx):
    """vis 可为 list/tuple（按 landmark 索引）或 dict（索引->值）；
    无 vis / 缺索引视为 1.0，非有限值视为 0（不可信）。"""
    if vis is None:
        return 1.0
    try:
        v = vis.get(idx, 1.0) if isinstance(vis, dict) else vis[idx]
    except (IndexError, KeyError, TypeError):
        return 1.0
    if v is None:
        return 1.0
    try:
        v = float(v)
    except (TypeError, ValueError):
        return 0.0
    return clamp01(v) if math.isfinite(v) else 0.0


def action_visibility(action, vis):
    joints = ACTION_KEY_JOINTS.get(action, ())
    return min((vis_at(vis, i) for i in joints), default=1.0)


def enrich_event(event, source="camera", margin=None, visibility=1.0,
                 stability=1.0):
    """给事件补齐协议字段 confidence/phase/quality/source（钳制合法范围）。
    已有合法 confidence 时保留（钳制）；否则由裕度（缺省用 amplitude）推导。"""
    e = dict(event)
    if margin is None:
        margin = max(0.0, float(e.get("amplitude", 0.5)) - 0.5) * 2.0 \
            if isinstance(e.get("amplitude"), (int, float)) else 0.0
    if isinstance(e.get("confidence"), (int, float)) \
            and math.isfinite(float(e["confidence"])):
        e["confidence"] = round(clamp01(e["confidence"]), 3)
    else:
        e["confidence"] = confidence_from_margin(margin, visibility)
    if e.get("phase") not in ("started", "peak", "completed"):
        e["phase"] = ACTION_PHASE.get(e.get("action"), "started")
    q = e.get("quality") if isinstance(e.get("quality"), dict) else {}
    e["quality"] = {"visibility": round(clamp01(q.get("visibility", visibility)), 3),
                    "stability": round(clamp01(q.get("stability", stability)), 3)}
    if e.get("source") not in ("camera", "simulator"):
        e["source"] = source if source in ("camera", "simulator") else "camera"
    return e


class ActionStateMachine:
    """单动作时序状态机：idle -> candidate -> triggered -> cooldown -> idle。

    迟滞由调用方给的 on/off 两组条件实现（on 阈值严、off 阈值松）；
    迁移保持既有触发时刻/次数：on 且可见度达标时同帧触发（candidate
    不引入额外延迟）；on 但可见度不足时停在 candidate，可见度恢复且
    仍 on 则触发，off 或超过 candidate_timeout 则取消（超时后须先
    off 复位才可再触发）。冷却期内再次 on 只进入 triggered 不发事件，
    与迁移前 edge+cooldown 行为一致。持续 on 只发一次。
    """

    def __init__(self, cooldown=0.5, candidate_timeout=3.0):
        self.state = "idle"
        self.cooldown = cooldown
        self.candidate_timeout = candidate_timeout
        self.cooldown_until = 0.0
        self.candidate_since = None

    @property
    def active(self):
        return self.state in ("candidate", "triggered")

    def force_triggered(self):
        """被同 episode 的另一动作消费（如 HAND_UP 消费 RAISE）。"""
        self.state = "triggered"
        self.candidate_since = None

    def reset(self):
        self.state = "idle"
        self.candidate_since = None

    def release(self, t):
        """episode 结束（迟滞复位）：triggered -> cooldown/idle，candidate 取消。"""
        if self.state == "triggered":
            self.state = "cooldown" if t < self.cooldown_until else "idle"
        elif self.state == "candidate":
            self.reset()
        self.candidate_since = None

    def update(self, on, off, t, vis_ok=True):
        """返回 True 表示本帧应发事件。"""
        if self.state == "idle":
            if on and vis_ok:
                self.state = "triggered"
                if t >= self.cooldown_until:
                    self.cooldown_until = t + self.cooldown
                    return True
            elif on:  # 可见度不足：候选等待恢复
                self.state = "candidate"
                self.candidate_since = t
        elif self.state == "candidate":
            if off or not on:
                self.reset()  # 动作已结束仍未恢复可见度：取消
            elif vis_ok:
                self.state = "triggered"
                self.candidate_since = None
                if t >= self.cooldown_until:
                    self.cooldown_until = t + self.cooldown
                    return True
            elif t - (self.candidate_since or t) > self.candidate_timeout:
                self.state = "triggered"  # 超时取消：须先 off 复位
                self.candidate_since = None
        elif self.state == "triggered":
            if off:
                self.state = "cooldown" if t < self.cooldown_until else "idle"
        elif self.state == "cooldown":
            if on:  # 冷却内再次进入：占用 episode，不发事件（同迁移前）
                self.state = "triggered"
            elif t >= self.cooldown_until:
                self.state = "idle"
        return False

    def pulse(self, on, t, vis_ok=True):
        """瞬时动作（如 PUNCH 速度峰值）：无迟滞复位，冷却到期可再发。"""
        if on and vis_ok and t >= self.cooldown_until:
            self.state = "cooldown"
            self.cooldown_until = t + self.cooldown
            return True
        if self.state == "cooldown" and t >= self.cooldown_until:
            self.state = "idle"
        return False


# --- 校准结果版本化保存/回退（tasks 4.4 Python 侧） ---
CALIBRATION_VERSION = 1
CALIBRATION_FIELDS = ("hip_y", "ankle_y", "torso", "hip_cx",
                      "left_ankle_x", "right_ankle_x",
                      "left_ankle_y", "right_ankle_y", "left_sign",
                      "stance_half", "shoulder_width", "arm_reach_left",
                      "arm_reach_right", "knee_angle_baseline",
                      "calibration_quality")


def save_calibration(baseline, path):
    """版本化保存校准基线（含质量分）。返回写入的 dict。"""
    data = {"version": CALIBRATION_VERSION, "saved_at": round(time.time(), 3),
            "baseline": {k: float(baseline[k]) for k in CALIBRATION_FIELDS
                         if k in baseline}}
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
    return data


def load_calibration(path):
    """读校准文件 -> (baseline 或 None, status)。
    缺失/损坏/版本不兼容/字段非法一律回退 None（调用方走默认校准流程），
    status 说明原因供提示重新校准；不应用未知版本字段。"""
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except FileNotFoundError:
        return None, "missing"
    except (OSError, ValueError):
        return None, "corrupt"
    if not isinstance(data, dict) or data.get("version") != CALIBRATION_VERSION:
        return None, "incompatible_version"
    b = data.get("baseline")
    if not isinstance(b, dict):
        return None, "corrupt"
    out = {}
    for k in CALIBRATION_FIELDS:
        v = b.get(k)
        if not isinstance(v, (int, float)) or isinstance(v, bool) \
                or not math.isfinite(float(v)):
            return None, "corrupt"
        out[k] = float(v)
    if out["torso"] <= 0:
        return None, "corrupt"
    return out, "ok"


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
        # 校准基线用人体尺度（米）：肩宽、左右臂展（上臂+前臂段长和）
        "shoulder_width": math.dist(m[L_SH], m[R_SH]),
        "arm_reach_left": math.dist(m[L_SH], m[L_EL]) + math.dist(m[L_EL], m[L_WR]),
        "arm_reach_right": math.dist(m[R_SH], m[R_EL]) + math.dist(m[R_EL], m[R_WR]),
    }
    return {"hips_y": 0.0, "bones": bones, "dirs": dirs}, feat


class ActionDetector:
    """每动作时序状态机（迟滞+冷却+超时/取消）的动作判定。

    校准: 前 2 秒站立采集基线（跳过低可见帧，有效样本 >= calib_min_samples）。
    阈值/冷却/滤波参数全部来自集中配置（perception_config.json /
    DEFAULT_CONFIG），类常量仅保留兼容别名。律动八动作阈值针对 1.5m
    小房间原地动作；多数按躯干长缩放（scale=torso/0.55 钳 0.6~1.6）。
    update(feat, t, vis=None)：vis 为按 landmark 索引的可见度列表/dict，
    无 vis 视为 1.0；关键关节最小可见度 < vis_min 时该动作不触发。
    """
    STEP_LIFT_ON = DEFAULT_CONFIG["step_lift_on"]
    STEP_LIFT_PEAK = DEFAULT_CONFIG["step_lift_peak"]
    STEP_LAND = DEFAULT_CONFIG["step_land"]
    STEP_OUT_MIN = DEFAULT_CONFIG["step_out_min"]
    STEP_OUT_EXTRA = DEFAULT_CONFIG["step_out_extra"]
    STEP_OUT_MAX = DEFAULT_CONFIG["step_out_max"]
    STEP_CROSS_MAX = DEFAULT_CONFIG["step_cross_max"]
    STEP_MAX_AIR = DEFAULT_CONFIG["step_max_air"]
    HAND_UP_ABOVE = DEFAULT_CONFIG["hand_up_above"]
    HAND_UP_LAT = DEFAULT_CONFIG["hand_up_lat"]
    HAND_DOWN_LAT = DEFAULT_CONFIG["hand_down_lat"]
    HAND_DOWN_MAX_ABOVE_HIP = DEFAULT_CONFIG["hand_down_max_above_hip"]
    HAND_DOWN_LAT_OFF = DEFAULT_CONFIG["hand_down_lat_off"]
    RHYTHM_COOLDOWN = DEFAULT_CONFIG["cooldown_rhythm"]
    VIS_MIN = VIS_MIN
    ACTIONS = ("SQUAT", "JUMP", "RAISE_LEFT", "RAISE_RIGHT",
               "HAND_LEFT_UP", "HAND_LEFT_DOWN", "HAND_RIGHT_UP",
               "HAND_RIGHT_DOWN", "BALANCE", "HIGH_KNEE",
               "STEP_1", "STEP_2", "STEP_3", "STEP_4", "PUNCH", "PAUSE")

    def __init__(self, calib_seconds=2.0, config=None, source="camera",
                 quiet=False):
        self.calib_seconds = calib_seconds
        self.cfg = dict(DEFAULT_CONFIG)
        if config:
            for k, v in config.items():
                if k in self.cfg and isinstance(v, (int, float)) \
                        and math.isfinite(float(v)):
                    self.cfg[k] = v
        self.source = source
        self.quiet = quiet
        self.t0 = None
        self.samples = []       # [(feat, calib_vis)] 仅有效（可见度达标）帧
        self.baseline = None
        cd, ct = self.cfg["cooldown_default"], self.cfg["candidate_timeout"]
        rhythm = self.cfg["cooldown_rhythm"]
        self.machines = {}
        for a in self.ACTIONS:
            cool = rhythm if a.startswith(("STEP", "HAND")) else \
                self.cfg["cooldown_pause"] if a == "PAUSE" else cd
            self.machines[a] = ActionStateMachine(cool, ct)
        self.prev_wrist = {}
        self.prev_t = None
        self.step_ep = {}     # side -> {t0, peak, jump_like} 抬脚 candidate
        self.pause_since = None
        self.pause_fired = False
        self._calib_first_valid = None
        self._prev_hip = None
        self._prev_hip_vel = None
        self.stability = 1.0
        self.last_vis = None

    # 兼容旧属性：state/cooldown_until 由状态机派生
    @property
    def state(self):
        return {a: m.active for a, m in self.machines.items()}

    @property
    def cooldown_until(self):
        return {a: m.cooldown_until for a, m in self.machines.items()}

    def calib_progress(self, t):
        if self.baseline is not None:
            return 1.0
        if self.t0 is None:
            return 0.0
        start = self._calib_first_valid
        if start is None:
            return 0.0
        time_frac = (t - start) / self.calib_seconds if self.calib_seconds else 1.0
        sample_frac = len(self.samples) / max(1, int(self.cfg["calib_min_samples"]))
        return max(0.0, min(1.0, time_frac, sample_frac))

    @property
    def calibrated(self):
        return self.baseline is not None

    def apply_calibration(self, baseline):
        """应用已保存校准基线（load_calibration 校验过）；字段不全则拒绝。"""
        if not isinstance(baseline, dict) or \
                any(k not in baseline for k in CALIBRATION_FIELDS):
            return False
        self.baseline = {k: float(baseline[k]) for k in CALIBRATION_FIELDS}
        return True

    def _emit(self, events, action, amp, t, margin=0.0, vis=None):
        v = action_visibility(action, vis)
        events.append(enrich_event(
            {"action": action,
             "amplitude": round(max(0.0, min(1.0, amp)), 2)},
            source=self.source, margin=margin, visibility=v,
            stability=self.stability))

    def _update_stability(self, feat, t):
        """quality.stability：髋中心加速度越小越稳（抖动/跳变拉低）。"""
        hip = feat.get("hip_center")
        if hip is None or self.prev_t is None or t <= self.prev_t:
            if hip is not None:
                self._prev_hip = hip
            return
        dt = t - self.prev_t
        vel = tuple((hip[i] - self._prev_hip[i]) / dt for i in range(3)) \
            if self._prev_hip is not None else (0.0, 0.0, 0.0)
        if self._prev_hip_vel is not None:
            accel = math.dist(vel, self._prev_hip_vel) / dt
            self.stability = round(clamp01(1.0 / (1.0 + accel / 8.0)), 3)
        self._prev_hip, self._prev_hip_vel = hip, vel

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
                "scale": round(max(self.cfg["scale_min"],
                                   min(self.cfg["scale_max"],
                                       torso_b / self.cfg["scale_ref_torso"])), 2)
                if torso_b else 1.0,
                "cal_quality": round(float(b.get("calibration_quality", 0.0) or 0.0), 3)}

    def update(self, feat, t, vis=None):
        """返回 (events, hips_y_m)。校准期返回 ([], 0)。

        vis: 按 landmark 索引的可见度（list/dict），None 视为全 1.0。
        事件带 confidence/phase/quality{visibility,stability}/source。
        """
        cfg = self.cfg
        vis_min = cfg["vis_min"]
        self.last_vis = vis
        if self.t0 is None:
            self.t0 = t
        if self.baseline is None:
            calib_vis = min(vis_at(vis, i) for i in CALIB_KEY_JOINTS)
            if calib_vis >= vis_min:  # 跳过可见度不足的帧，不计入样本
                if self._calib_first_valid is None:
                    self._calib_first_valid = t
                if len(self.samples) >= 180:  # 样本上限，隔一取一保留分布
                    self.samples = self.samples[::2]
                self.samples.append((feat, calib_vis))
            n = len(self.samples)
            if self._calib_first_valid is not None \
                    and t - self._calib_first_valid >= self.calib_seconds \
                    and n >= int(cfg["calib_min_samples"]):
                feats = [f for f, _v in self.samples]
                def avg(key, idx=None):
                    vals = [(f[key][idx] if idx is not None else f[key])
                            for f in feats if key in f]
                    return sum(vals) / len(vals) if vals else 0.0
                hip_cx = avg("hip_center", 0)
                l_ank_x, r_ank_x = avg("left_ankle", 0), avg("right_ankle", 0)
                torso = avg("torso_len")
                torso_std = math.sqrt(
                    sum((f["torso_len"] - torso) ** 2 for f in feats) / n) if n else 0.0
                mean_vis = sum(v for _f, v in self.samples) / n
                quality = clamp01(
                    0.5 * mean_vis + 0.3 * min(1.0, n / 30.0)
                    + 0.2 * clamp01(1.0 - (torso_std / max(torso, 1e-6)) / 0.05))
                self.baseline = {
                    "hip_y": avg("hip_center_model_y"),
                    "ankle_y": sum(min(f["left_ankle_y"], f["right_ankle_y"])
                                   for f in feats) / n,
                    "torso": torso,
                    "hip_cx": hip_cx,
                    "left_ankle_x": l_ank_x, "right_ankle_x": r_ank_x,
                    "left_ankle_y": avg("left_ankle_y"),
                    "right_ankle_y": avg("right_ankle_y"),
                    # 左侧在模型空间的符号（正常 +1，--flip-x 时 -1）
                    "left_sign": 1.0 if l_ank_x >= hip_cx else -1.0,
                    "stance_half": (abs(l_ank_x - hip_cx)
                                    + abs(r_ank_x - hip_cx)) / 2,
                    "shoulder_width": avg("shoulder_width"),
                    "arm_reach_left": avg("arm_reach_left"),
                    "arm_reach_right": avg("arm_reach_right"),
                    "knee_angle_baseline": (avg("left_knee_angle")
                                            + avg("right_knee_angle")) / 2,
                    "calibration_quality": round(quality, 3),
                }
                if not self.quiet:
                    print("calibrated:", self.baseline, flush=True)
            return [], 0.0
        b = self.baseline
        self._update_stability(feat, t)
        hips_y = feat["hip_center_model_y"] - b["hip_y"]  # 米，下蹲负/跳正
        ankle_lift = min(feat["left_ankle_y"], feat["right_ankle_y"]) - b["ankle_y"]
        events = []

        def vis_ok(action):
            return action_visibility(action, vis) >= vis_min

        def edge(name, on, off, amp, margin=0.0):
            if self.machines[name].update(on, off, t, vis_ok(name)):
                self._emit(events, name, amp, t, margin, vis)

        # 下蹲: 髋降 > 阈值且双膝弯 > 阈值; 站直复位（迟滞）
        min_knee = min(feat["left_knee_angle"], feat["right_knee_angle"])
        edge("SQUAT",
             hips_y < -cfg["squat_hip_drop"] and min_knee > cfg["squat_knee_deg"],
             hips_y > cfg["squat_reset_hip"], abs(hips_y) / 0.45,
             margin=min((-hips_y - cfg["squat_hip_drop"]) / cfg["squat_hip_drop"],
                        (min_knee - cfg["squat_knee_deg"]) / cfg["squat_knee_deg"]))
        # 跳跃: 双脚离地且髋上升
        edge("JUMP",
             ankle_lift > cfg["jump_ankle_lift"] and hips_y > cfg["jump_hip_rise"],
             ankle_lift < cfg["jump_reset_lift"], hips_y / 0.4,
             margin=min((ankle_lift - cfg["jump_ankle_lift"]) / cfg["jump_ankle_lift"],
                        (hips_y - cfg["jump_hip_rise"]) / cfg["jump_hip_rise"]))
        # 手部四方位 + 举手（统一 episode，防双触发）：斜上伸手先进入
        # 上方位象限 → HAND_*_UP 取代 RAISE；贴近中线直举 → RAISE。
        # episode 在腕回落到肩下附近时复位；低可见时停在 candidate。
        scale = max(cfg["scale_min"], min(cfg["scale_max"],
                    b["torso"] / cfg["scale_ref_torso"])) if b["torso"] else 1.0
        left_sign = b.get("left_sign", 1.0)
        sh_cx = feat.get("shoulder_center", (b["hip_cx"], 0, 0))[0]
        hip_cy = feat.get("hip_center", (0, b["hip_y"], 0))[1]
        for side, sign in (("left", left_sign), ("right", -left_sign)):
            wrist = feat[side + "_wrist"]
            lat = (wrist[0] - sh_cx) * sign  # 向外为正（flip-x 已由 sign 吸收）
            above = feat[side + "_wrist_above_shoulder"]
            up_name = "HAND_" + side.upper() + "_UP"
            raise_name = "RAISE_" + side.upper()
            up_m, raise_m = self.machines[up_name], self.machines[raise_name]
            in_up_quad = above > cfg["hand_up_above"] * scale \
                and lat > cfg["hand_up_lat"] * scale
            desired = up_name if in_up_quad else \
                raise_name if above > cfg["raise_above"] else None
            if up_m.state == "triggered" or raise_m.state == "triggered":
                if above < cfg["raise_reset_above"]:  # 腕回落：episode 结束
                    up_m.release(t); raise_m.release(t)
            elif desired is not None:
                m = self.machines[desired]
                other = raise_m if desired == up_name else up_m
                if m.state == "candidate" and not vis_ok(desired) \
                        and t - (m.candidate_since or t) > cfg["candidate_timeout"]:
                    m.force_triggered(); other.force_triggered()  # 超时取消
                elif m.update(True, False, t, vis_ok(desired)):
                    other.force_triggered()  # 同 episode 另一动作视为已消费
                    if desired == up_name:
                        amp = (above / 0.5 + lat / 0.5) / 2
                        margin = min(
                            (above - cfg["hand_up_above"] * scale)
                            / (cfg["hand_up_above"] * scale),
                            (lat - cfg["hand_up_lat"] * scale)
                            / (cfg["hand_up_lat"] * scale))
                    else:
                        amp = above / 0.6
                        margin = (above - cfg["raise_above"]) / cfg["raise_above"]
                    self._emit(events, desired, amp, t, margin, vis)
                elif m.state == "candidate":
                    # 候选期间另一动作也占位，防可见度恢复时串发
                    if other.state == "idle":
                        other.state = "candidate"
                        other.candidate_since = m.candidate_since
            elif up_m.state == "candidate" or raise_m.state == "candidate":
                up_m.reset(); raise_m.reset()  # 动作结束仍未恢复可见度：取消
            # 下方位: 向外下方伸手；垂手 lat≈0.26 不够阈值，站立不误触
            down_name = "HAND_" + side.upper() + "_DOWN"
            edge(down_name,
                 lat > cfg["hand_down_lat"] * scale
                 and wrist[1] < hip_cy + cfg["hand_down_max_above_hip"] * scale,
                 lat < cfg["hand_down_lat_off"] * scale
                 or wrist[1] > hip_cy + cfg["hand_down_reset_above_hip"] * scale,
                 lat / 0.55,
                 margin=(lat - cfg["hand_down_lat"] * scale)
                 / (cfg["hand_down_lat"] * scale))
        # 单脚平衡: 一脚离地、另一脚贴地、髋不升（区别于跳）
        l_lift = feat["left_ankle_y"] - b["ankle_y"]
        r_lift = feat["right_ankle_y"] - b["ankle_y"]
        l_up = l_lift > cfg["balance_lift"] and r_lift < cfg["balance_other_max"]
        r_up = r_lift > cfg["balance_lift"] and l_lift < cfg["balance_other_max"]
        edge("BALANCE", (l_up or r_up) and hips_y < cfg["balance_hip_max"],
             not (l_up or r_up), 0.7,
             margin=(max(l_lift, r_lift) - cfg["balance_lift"]) / cfg["balance_lift"])
        # 高抬腿: 大腿前抬 > 阈值
        thigh = max(feat["left_thigh_raise"], feat["right_thigh_raise"])
        edge("HIGH_KNEE", thigh > cfg["high_knee_deg"],
             thigh < cfg["high_knee_reset_deg"], thigh / 90.0,
             margin=(thigh - cfg["high_knee_deg"]) / cfg["high_knee_deg"])
        # 踏方块 STEP_1..4: 抬脚(candidate)-落脚判定，落点分区定方块。
        # 小挪步（峰值不够）、久抬（超时取消）、双脚同抬跳跃都不触发；
        # 该侧关键关节低可见时冻结 episode（不开始/不落脚判定）。
        out_bound = min(max(cfg["step_out_min"] * scale,
                            b["stance_half"] + cfg["step_out_extra"] * scale),
                        cfg["step_out_max"] * scale)
        lifts = {side: feat[side + "_ankle_y"] - b[side + "_ankle_y"]
                 for side in ("left", "right")}
        for side, sign, inner, outer in (("left", left_sign, "STEP_2", "STEP_1"),
                                         ("right", -left_sign, "STEP_3", "STEP_4")):
            if action_visibility(inner, vis) < vis_min:
                continue
            lift, other = lifts[side], lifts["right" if side == "left" else "left"]
            ep = self.step_ep.get(side)
            if ep is None:
                if lift > cfg["step_lift_on"]:
                    self.step_ep[side] = {
                        "t0": t, "peak": lift,
                        "jump_like": other > cfg["step_lift_on"]
                        and hips_y > cfg["jump_hip_rise"]}
            else:
                ep["peak"] = max(ep["peak"], lift)
                ep["jump_like"] = ep["jump_like"] or (
                    other > cfg["step_lift_on"] and hips_y > cfg["jump_hip_rise"])
                if lift < cfg["step_land"]:  # 落脚
                    del self.step_ep[side]
                    ankle_x = feat.get(side + "_ankle",
                                       (b[side + "_ankle_x"], 0, 0))[0]
                    outward = (ankle_x - b["hip_cx"]) * sign
                    if (ep["peak"] >= cfg["step_lift_peak"] and not ep["jump_like"]
                            and t - ep["t0"] <= cfg["step_max_air"]
                            and outward > -cfg["step_cross_max"] * scale):
                        action = outer if outward > out_bound else inner
                        amp = ep["peak"] / 0.25 * 0.6 + abs(outward) / 0.35 * 0.4
                        if self.machines[action].pulse(True, t, vis_ok(action)):
                            self._emit(events, action, amp, t,
                                       margin=(ep["peak"] - cfg["step_lift_peak"])
                                       / cfg["step_lift_peak"], vis=vis)
                elif t - ep["t0"] > cfg["step_max_air"]:
                    del self.step_ep[side]  # 久抬超时取消，落脚不再触发
        # 交叉双臂暂停 PAUSE：双腕越中线、胸口高度、近乎静止，保持
        # pause_hold 才触发一次，解开复位；低可见时冻结计时不误判。
        sh_cy = feat.get("shoulder_center", (0, hip_cy + 0.55, 0))[1]
        lw, rw = feat["left_wrist"], feat["right_wrist"]
        chest_bot = hip_cy + cfg["pause_chest_bot"] * scale
        chest_top = sh_cy - cfg["pause_chest_top"] * scale
        quiet = True
        if self.prev_t is not None and t > self.prev_t \
                and "left" in self.prev_wrist and "right" in self.prev_wrist:
            dt = t - self.prev_t
            quiet = (math.dist(lw, self.prev_wrist["left"]) / dt
                     < cfg["pause_quiet_speed"]
                     and math.dist(rw, self.prev_wrist["right"]) / dt
                     < cfg["pause_quiet_speed"])
        cross_l = -(lw[0] - sh_cx) * left_sign
        cross_r = (rw[0] - sh_cx) * left_sign
        crossed = (cross_l > cfg["pause_cross_lat"] * scale
                   and cross_r > cfg["pause_cross_lat"] * scale
                   and abs(lw[0] - rw[0]) < cfg["pause_wrist_gap"] * scale
                   and chest_bot < lw[1] < chest_top
                   and chest_bot < rw[1] < chest_top
                   and quiet)
        pause_m = self.machines["PAUSE"]
        if vis_ok("PAUSE"):
            if crossed:
                if self.pause_since is None:
                    self.pause_since = t
                    pause_m.state = "candidate"
                    pause_m.candidate_since = t
                elif t - self.pause_since >= cfg["pause_hold"] \
                        and not self.pause_fired:
                    self.pause_fired = True
                    pause_m.state = "triggered"
                    pause_m.candidate_since = None
                    if t >= pause_m.cooldown_until:
                        pause_m.cooldown_until = t + cfg["cooldown_pause"]
                        self._emit(events, "PAUSE", 1.0, t,
                                   margin=(min(cross_l, cross_r)
                                           - cfg["pause_cross_lat"] * scale)
                                   / (cfg["pause_cross_lat"] * scale), vis=vis)
            else:
                self.pause_since = None
                self.pause_fired = False
                pause_m.release(t)
                if pause_m.state == "cooldown" and t >= pause_m.cooldown_until:
                    pause_m.state = "idle"
        # 出拳: 手腕朝摄像头速度 > 阈值（模型 +Z），该侧低可见不触发
        if self.prev_t is not None and t > self.prev_t:
            for side, joints in (("left", (L_SH, L_EL, L_WR)),
                                 ("right", (R_SH, R_EL, R_WR))):
                w = feat[side + "_wrist"]
                if side in self.prev_wrist:
                    vz = (w[2] - self.prev_wrist[side][2]) / (t - self.prev_t)
                    side_vis = min(vis_at(vis, i) for i in joints)
                    if vz > cfg["punch_vz"] and self.machines["PUNCH"].pulse(
                            True, t, side_vis >= vis_min):
                        self._emit(events, "PUNCH", vz / 3.5, t,
                                   margin=(vz - cfg["punch_vz"]) / cfg["punch_vz"],
                                   vis=vis)
                self.prev_wrist[side] = w
        self.prev_t = t
        return events, round(hips_y, 3)

class PlayerTracker:
    """双人身份保持：多数姿态无跟踪 ID，用髋中心图像 x 最近邻匹配到玩家槽。

    站位规则左 P1 右 P2（图像坐标 x 小为左）。身份跟随人（最近邻），
    两人交叉换位后 swapped=True 提示归位，不静默交换 player_id。
    每槽独立 ActionDetector（各自基线/冷却/状态）。纯逻辑，可合成自测。
    detection: {"feat","pose","hip_img_x","vis"(可选)}；返回 players 列表（协议 v2 元素，
    events 未含 event_id，由发送端统一编号）。
    """
    LOST_AFTER = 0.5      # 超过此秒数无检测 -> status=lost
    RESET_AFTER = 3.0     # 离开超过此秒数回来需重新校准
    SWAP_MARGIN = 0.08    # 图像 x 反超此值才算换位（防贴身抖动）
    SWAP_HOLD = 0.5       # 换位持续此秒数才提示

    def __init__(self, num_players=2, calib_seconds=2.0, config=None,
                 quiet=False):
        self.num_players = num_players
        self.calib_seconds = calib_seconds
        self.config = config
        self.quiet = quiet
        self.slots = [{"det": ActionDetector(calib_seconds, config=config, quiet=quiet),
                       "hip_img_x": None,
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
                    sl["det"] = ActionDetector(self.calib_seconds, config=self.config, quiet=self.quiet)  # 久离重校准
                if sl["hip_img_x"] is not None and self._dt > 0:
                    inst_v = (d["hip_img_x"] - sl["hip_img_x"]) / self._dt
                    alpha = (self.config or DEFAULT_CONFIG)["tracker_vel_alpha"]
                    sl["vel"] = sl["vel"] * (1 - alpha) + inst_v * alpha
                sl["hip_img_x"] = d["hip_img_x"]
                sl["last_seen"] = t
                sl["lost_since"] = None
                events, hips_y = sl["det"].update(d["feat"], t, d.get("vis"))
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
    """骨架叠加：landmarks 为内部图像坐标 [(x,y),...]；左绿右橙躯干白。"""
    h, w = frame.shape[:2]
    pts = [(int(xy[0] * w), int(xy[1] * h)) for xy in landmarks]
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


class CameraCapture:
    """摄像头/视频采集封装：设备状态、打开重试、读取超时、帧时间戳。

    status: {"state": ready|unavailable|timeout|ended, "source", "width",
    "height", "fps", "read_failures", "last_frame_t", "last_read_ms"}。
    read() -> (ok, frame, frame_t)；frame_t 为帧读到时的单调时钟。
    cv2 延迟导入，无摄像头环境 import 本模块不受影响。
    """

    def __init__(self, source, is_video=False, width=1280, height=720,
                 read_timeout=1.0):
        self.source = source
        self.is_video = is_video
        self.width, self.height = width, height
        self.read_timeout = read_timeout
        self.cap = None
        self.state = "unavailable"
        self.read_failures = 0
        self.last_frame_t = None
        self.last_read_ms = 0.0

    def _open_once(self):
        import cv2
        cap = cv2.VideoCapture(self.source)
        cap.set(cv2.CAP_PROP_FRAME_WIDTH, self.width)
        cap.set(cv2.CAP_PROP_FRAME_HEIGHT, self.height)
        # 驱动缓冲只留 1 帧：推理慢时宁可丢旧帧，也不要队列积压拖大延迟
        cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        return cap

    def open(self, retries=10, retry_delay=0.5):
        """打开设备；摄像头模式失败重试（被占用/驱动刚就绪）。返回是否成功。"""
        self.cap = self._open_once()
        if not self.is_video:
            for _ in range(retries):
                if self.cap.isOpened():
                    break
                time.sleep(retry_delay)
                self.cap.release()
                self.cap = self._open_once()
        self.state = "ready" if self.is_opened() else "unavailable"
        return self.is_opened()

    def reopen(self):
        if self.cap is not None:
            self.cap.release()
        self.cap = self._open_once()
        self.state = "ready" if self.is_opened() else "unavailable"
        return self.is_opened()

    def is_opened(self):
        return self.cap is not None and self.cap.isOpened()

    def fps(self):
        if not self.is_opened():
            return 0.0
        import cv2
        return float(self.cap.get(cv2.CAP_PROP_FPS) or 0.0)

    def read(self):
        if not self.is_opened():
            self.state = "unavailable"
            return False, None, time.monotonic()
        t0 = time.monotonic()
        ok, frame = self.cap.read()
        now = time.monotonic()
        self.last_read_ms = (now - t0) * 1000.0
        if not ok or frame is None:
            self.read_failures += 1
            self.state = "ended" if self.is_video else "timeout"
            return False, None, now
        self.read_failures = 0
        self.last_frame_t = now
        self.state = "timeout" if (now - t0) > self.read_timeout else "ready"
        return True, frame, now

    def status(self):
        w = h = 0
        if self.is_opened():
            import cv2
            w = int(self.cap.get(cv2.CAP_PROP_FRAME_WIDTH) or 0)
            h = int(self.cap.get(cv2.CAP_PROP_FRAME_HEIGHT) or 0)
        return {"state": self.state, "source": str(self.source),
                "width": w, "height": h, "fps": round(self.fps(), 1),
                "read_failures": self.read_failures,
                "last_frame_t": self.last_frame_t,
                "last_read_ms": round(self.last_read_ms, 1)}

    def release(self):
        if self.cap is not None:
            self.cap.release()
            self.cap = None
        self.state = "unavailable"


def _lm_visibility(*lms):
    """从 MediaPipe landmark 取 visibility（Tasks 可能只有 presence）；
    都没有视为 1.0。"""
    for lm in lms:
        for attr in ("visibility", "presence"):
            v = getattr(lm, attr, None)
            if v is not None:
                try:
                    v = float(v)
                except (TypeError, ValueError):
                    continue
                if math.isfinite(v):
                    return clamp01(v)
    return 1.0


class PoseEstimator:
    """MediaPipe 封装（legacy solutions 单人 / Tasks PoseLandmarker 双人）。

    estimate(rgb, timestamp_ms) -> 内部 landmark 结构列表，每人:
      {"world": [(x,y,z)]*33, "image": [(x,y)]*33,
       "vis": [float]*33, "hip_img_x": float}
    下游只拿内部结构，不接触 MediaPipe 对象。模型文件缺失时
    __init__ 抛 FileNotFoundError（调用方打印下载提示）。
    """

    def __init__(self, players=1, model_path=""):
        import mediapipe as mp
        self._mp = mp
        self.players = players
        self._landmarker = None
        self._legacy = None
        if players > 1:
            if not os.path.exists(model_path):
                raise FileNotFoundError(model_path)
            from mediapipe.tasks import python as mp_tasks
            from mediapipe.tasks.python import vision as mp_vision
            opts = mp_vision.PoseLandmarkerOptions(
                base_options=mp_tasks.BaseOptions(model_asset_path=model_path),
                running_mode=mp_vision.RunningMode.VIDEO,
                num_poses=players,
                min_pose_detection_confidence=0.5,
                min_tracking_confidence=0.5)
            self._landmarker = mp_vision.PoseLandmarker.create_from_options(opts)
        else:
            self._legacy = mp.solutions.pose.Pose(
                model_complexity=1, min_detection_confidence=0.5,
                min_tracking_confidence=0.5)

    @property
    def connections(self):
        return self._mp.solutions.pose.POSE_CONNECTIONS

    def estimate(self, rgb, timestamp_ms=0):
        out = []
        if self._landmarker is not None:
            mp = self._mp
            img = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
            res = self._landmarker.detect_for_video(img, int(timestamp_ms))
            for wl, pl in zip(res.pose_world_landmarks or [],
                              res.pose_landmarks or []):
                out.append(self._pack(wl, pl))
        else:
            res = self._legacy.process(rgb)
            if res.pose_world_landmarks and res.pose_landmarks:
                out.append(self._pack(res.pose_world_landmarks.landmark,
                                      res.pose_landmarks.landmark))
        return out

    @staticmethod
    def _pack(world_lms, image_lms):
        world = [(float(lm.x), float(lm.y), float(lm.z)) for lm in world_lms]
        image = [(float(lm.x), float(lm.y)) for lm in image_lms]
        vis = [_lm_visibility(image_lms[i], world_lms[i])
               if i < len(image_lms) else 1.0 for i in range(len(world))]
        hip_x = (image[L_HIP][0] + image[R_HIP][0]) / 2 \
            if len(image) > R_HIP else 0.5
        return {"world": world, "image": image, "vis": vis, "hip_img_x": hip_x}

    def close(self):
        if self._legacy is not None:
            self._legacy.close()
        if self._landmarker is not None:
            self._landmarker.close()



def run_camera(args):
    import cv2

    cfg = load_config(getattr(args, "config", "") or None)
    # 双人走 Tasks API PoseLandmarker num_poses=2（旧 solutions.Pose 只支持单人）；
    # 需要模型文件 pose_landmarker.task（--model 指定路径，缺失时打印下载地址退出）
    try:
        estimator = PoseEstimator(args.players, args.model)
    except FileNotFoundError:
        print("双人模式需要 PoseLandmarker 模型文件:", args.model)
        print("下载: https://storage.googleapis.com/mediapipe-models/pose_landmarker/"
              "pose_landmarker_lite/float16/latest/pose_landmarker_lite.task")
        print("放到该路径或用 --model 指定；单人模式 --players 1 不需要模型文件")
        return 2
    capture = CameraCapture(args.video if args.video else args.camera,
                            is_video=bool(args.video))
    if not capture.open():
        # 明确报错：设备断开/被占用时不静默退出，只剩守护空转重启
        if args.video:
            print("视频打开失败:", args.video, flush=True)
        else:
            print("摄像头打开失败: index %d（设备断开或被占用？）" % args.camera,
                  flush=True)
        estimator.close()
        return 3
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    video_feed = None
    if args.video_stream:
        video_feed = VideoFeed(args.host, args.video_port, fps=args.video_fps)
        print("实拍画面流 udp:%d @%.0ffps（独立线程）" % (args.video_port, args.video_fps),
              flush=True)
    tracker = PlayerTracker(args.players, config=cfg)
    calib_file = getattr(args, "calibration_file", "") or ""
    calib_saved = False
    if calib_file:
        saved, status = load_calibration(calib_file)
        if saved is not None and tracker.slots[0]["det"].apply_calibration(saved):
            calib_saved = True
            print("已加载保存的校准基线:", calib_file, flush=True)
        else:
            print("校准文件不可用（%s），回退默认并重新校准: %s"
                  % (status, calib_file), flush=True)
    pending = []  # [player_id, event, repeat_left]
    event_seq = 0
    video_mode = bool(args.video)
    fps = 30.0
    if video_mode:
        fps = capture.fps() or 30.0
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
    connections = estimator.connections
    print("请站到镜头前校准 2 秒（站直不动）%s..." %
          ("，双人左 P1 右 P2" if args.players > 1 else ""), flush=True)
    read_failures = 0
    while capture.is_opened():
        ok, frame, frame_start = capture.read()
        if not ok or frame is None:
            if video_mode:
                break
            # 摄像头被拔/驱动抖动：退避重连而不是直接退出（守护重启是最后一道防线）
            read_failures += 1
            if read_failures > 30:
                break
            time.sleep(min(0.1 * read_failures, 1.0))
            if read_failures in (5, 15):
                capture.reopen()
            continue
        read_failures = 0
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
        raw = estimator.estimate(rgb, int(frame_start * 1000))
        infer_ms = (time.monotonic() - t_inf) * 1000.0
        if last_wall is not None and frame_start > last_wall:
            a = cfg["fps_ema_alpha"]
            fps_ema = fps_ema * (1 - a) + (1.0 / (frame_start - last_wall)) * a
        last_wall = frame_start

        detections = []
        for person in raw:
            world, hip_x = person["world"], person["hip_img_x"]
            if not _valid_world(world) or not math.isfinite(hip_x):
                continue
            pose_dict, feat = landmarks_to_pose(world, args.flip_x)
            # 验证页骨骼叠加：图像归一化坐标（不传画面流，省带宽与隐私）
            pts = [[round(person["image"][i][0], 3),
                    round(person["image"][i][1], 3)] for i in DEBUG_IDX]
            detections.append({"feat": feat, "pose": pose_dict, "vis": person["vis"],
                               "aspect": round(frame.shape[1] / max(1.0, float(frame.shape[0])), 3),
                               "hip_img_x": hip_x, "points": pts})
        players = tracker.update(detections, t)
        if calib_file and not calib_saved \
                and tracker.slots[0]["det"].calibrated:
            try:
                save_calibration(tracker.slots[0]["det"].baseline, calib_file)
                calib_saved = True
                print("校准基线已保存:", calib_file, flush=True)
            except OSError as exc:
                print("校准基线保存失败:", exc, flush=True)
                calib_saved = True  # 不每帧重试刷屏
        for pl in players:
            for e in pl["events"]:
                e.update(enrich_event(e, source="camera"))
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
                              "drop": send_errors, "camera": capture.state},
                             swapped=tracker.swapped, ball=ball)
        try:
            sock.sendto(json.dumps(msg, separators=(",", ":")).encode("utf-8"), (args.host, args.port))
            sent += 1
        except OSError:
            send_errors += 1

        if args.preview:
            for person in raw:
                _draw_skeleton(cv2, frame, person["image"], connections)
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
    capture.release()
    sock.close()
    estimator.close()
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
    # --- OpenSpec: 事件字段/confidence/可见度/校准/状态机/配置/回放 ---
    def run_events(frames, vis_seq=None, config=None):
        """校准后跑 frames（person kwargs 列表），返回 [(帧序, event)]。"""
        d = ActionDetector(calib_seconds=1.0, config=config, quiet=True)
        tt = 0.0
        for _ in range(40):
            _, f = landmarks_to_pose(person())
            d.update(f, tt); tt += 1 / 30
        out = []
        for i, kw in enumerate(frames):
            _, f = landmarks_to_pose(person(**kw))
            v = vis_seq(i) if callable(vis_seq) else vis_seq
            e, _ = d.update(f, tt, v)
            out += [(i, x) for x in e]
            tt += 1 / 30
        return out

    _ev = run_events([{"squat": 0.4}] * 5)
    _sq = [e for _i, e in _ev if e["action"] == "SQUAT"]
    check("事件带 confidence/phase/quality/source 且范围合法",
          len(_sq) == 1 and 0.0 <= _sq[0]["confidence"] <= 1.0
          and _sq[0]["phase"] == "started" and _sq[0]["source"] == "camera"
          and set(_sq[0]["quality"]) == {"visibility", "stability"}
          and all(0.0 <= q <= 1.0 for q in _sq[0]["quality"].values()))
    _step = [e for _i, e in run_events(step_frames("left", 0.30))
             if e["action"] == "STEP_1"]
    check("STEP 事件 phase=completed", len(_step) == 1
          and _step[0]["phase"] == "completed")
    check("confidence 随裕度单调",
          confidence_from_margin(0.0) < confidence_from_margin(0.5)
          < confidence_from_margin(2.0) <= 1.0)
    _shallow = [e for _i, e in run_events([{"squat": 0.25}] * 5)
                if e["action"] == "SQUAT"]
    check("深蹲 confidence 高于浅蹲",
          _shallow and _sq[0]["confidence"] > _shallow[0]["confidence"])
    check("confidence 越界钳制/NaN 回退推导",
          enrich_event({"action": "SQUAT", "confidence": 1.5})["confidence"] == 1.0
          and enrich_event({"action": "SQUAT", "confidence": -0.5})["confidence"] == 0.0
          and 0.0 <= enrich_event({"action": "SQUAT", "amplitude": 0.8,
                                   "confidence": float("nan")})["confidence"] <= 1.0)
    check("无 vis 视为 1.0 且正常触发",
          vis_at(None, L_KNEE) == 1.0 and vis_at({}, L_KNEE) == 1.0
          and len(_sq) == 1 and _sq[0]["quality"]["visibility"] == 1.0)
    # 弱可见度不完成校准；恢复后完成且基线含新字段
    _d = ActionDetector(calib_seconds=1.0, quiet=True)
    _, _f = landmarks_to_pose(person())
    for i in range(90):
        _d.update(_f, i / 30, [0.2] * 33)
    check("弱可见度不完成校准", _d.baseline is None
          and _d.calib_progress(3.0) == 0.0)
    for i in range(90, 140):
        _d.update(_f, i / 30, [1.0] * 33)
    _b = _d.baseline or {}
    check("可见度恢复后校准完成且基线含新字段",
          _d.baseline is not None
          and abs(_b.get("shoulder_width", 0) - 0.4) < 0.01
          and _b.get("arm_reach_left", 0) > 0.4
          and _b.get("arm_reach_right", 0) > 0.4
          and "knee_angle_baseline" in _b
          and _b.get("calibration_quality", 0) > 0.9
          and _d.debug_metrics(_f)["cal_quality"] == _b["calibration_quality"])
    _d = ActionDetector(calib_seconds=0.1, quiet=True)
    for i in range(10):
        _d.update(_f, i / 30)
    _few = _d.baseline is None
    for i in range(10, 30):
        _d.update(_f, i / 30)
    check("有效样本<15 不完成校准，达标后完成", _few and _d.baseline is not None)
    # 低可见度不触发、恢复后触发（关键关节最小可见度门控）
    _low = [1.0] * 33
    _low[L_KNEE] = 0.2
    _ev = run_events([{"squat": 0.4}] * 15, vis_seq=_low)
    check("低可见度不触发 SQUAT",
          not any(e["action"] == "SQUAT" for _i, e in _ev))
    _ev = run_events([{"squat": 0.4}] * 30,
                     vis_seq=lambda i: _low if i < 15 else None)
    check("可见度恢复后触发 SQUAT 一次",
          [e["action"] for _i, e in _ev].count("SQUAT") == 1)
    # 持续满足只发一次（超过冷却也不重发，须先复位）
    _ev = run_events([{"squat": 0.4}] * 90)
    check("持续下蹲只发一次 SQUAT",
          [e["action"] for _i, e in _ev].count("SQUAT") == 1)
    # 候选超时取消：低可见久蹲后恢复不补发，站直复位后可再触发
    _ev = run_events([{"squat": 0.4}] * 115 + [{}] * 15 + [{"squat": 0.4}] * 15,
                     vis_seq=lambda i: [0.2] * 33 if i < 100 else None)
    _sq_idx = [i for i, e in _ev if e["action"] == "SQUAT"]
    check("候选超时取消且复位后可再触发",
          len(_sq_idx) == 1 and _sq_idx[0] >= 130)
    # 触发时刻与迁移前一致（合成序列已知帧序）
    _par = run_events([{}] * 5 + [{"squat": 0.4}] * 10)
    check("SQUAT 触发时刻不变（第5帧）",
          [i for i, e in _par if e["action"] == "SQUAT"] == [5])
    _par = run_events([{}] * 3 + [{"jump": 0.25}] * 10)
    check("JUMP 触发时刻不变（第3帧）",
          [i for i, e in _par if e["action"] == "JUMP"] == [3])
    _par = run_events(step_frames("left", 0.30))
    check("STEP_1 落脚帧触发不变（第6帧）",
          [i for i, e in _par if e["action"] == "STEP_1"] == [6])
    _par = run_events(hand_frames("lw", (0.42, -0.85)))
    check("HAND_LEFT_UP 触发时刻不变（第0帧）",
          [i for i, e in _par if e["action"] == "HAND_LEFT_UP"] == [0])
    _par = run_events([cross] * 30)
    # 首帧腕部瞬移速度超 quiet 阈值不计时，次帧起保持 0.8s -> 第25帧（迁移前同）
    check("PAUSE 保持0.8s触发时刻不变（第25帧）",
          [i for i, e in _par if e["action"] == "PAUSE"] == [25])
    # 配置集中读取：改配置改行为，损坏回退默认
    import tempfile
    with tempfile.TemporaryDirectory() as _td:
        _cfg_path = os.path.join(_td, "cfg.json")
        with open(_cfg_path, "w", encoding="utf-8") as _fh:
            json.dump({"squat_hip_drop": 0.5}, _fh)
        _cfg = load_config(_cfg_path)
        _ev = run_events([{"squat": 0.4}] * 10, config=_cfg)
        check("配置读取生效（改阈值无需改代码）",
              _cfg["squat_hip_drop"] == 0.5
              and not any(e["action"] == "SQUAT" for _i, e in _ev))
        with open(_cfg_path, "w", encoding="utf-8") as _fh:
            _fh.write("{broken")
        check("损坏配置回退默认", load_config(_cfg_path) == DEFAULT_CONFIG)
        check("仓库配置文件与默认阈值一致",
              load_config()["squat_hip_drop"] == DEFAULT_CONFIG["squat_hip_drop"]
              and load_config()["vis_min"] == VIS_MIN)
        # 校准版本化保存/损坏回退
        _cal = os.path.join(_td, "cal.json")
        save_calibration(_b, _cal)
        _loaded, _status = load_calibration(_cal)
        check("校准保存/加载往返",
              _status == "ok" and _loaded is not None
              and abs(_loaded["shoulder_width"] - _b["shoulder_width"]) < 1e-9
              and ActionDetector(quiet=True).apply_calibration(_loaded))
        with open(_cal, "w", encoding="utf-8") as _fh:
            _fh.write("not json")
        check("损坏校准文件回退默认", load_calibration(_cal) == (None, "corrupt"))
        with open(_cal, "w", encoding="utf-8") as _fh:
            json.dump({"version": 99, "baseline": _b}, _fh)
        check("版本不兼容校准回退默认",
              load_calibration(_cal) == (None, "incompatible_version"))
        check("缺失校准文件回退默认",
              load_calibration(os.path.join(_td, "nope.json")) == (None, "missing"))
    # CameraCapture/PoseEstimator 内部结构（无 cv2/mediapipe 依赖部分）
    _cap = CameraCapture(0)
    check("CameraCapture 未打开状态明确",
          _cap.status()["state"] == "unavailable"
          and _cap.read()[0] is False)
    class _LM:
        def __init__(self, x, y, z=0.0, visibility=None, presence=None):
            self.x, self.y, self.z = x, y, z
            self.visibility, self.presence = visibility, presence
    _world = [_LM(0.0, 0.0, visibility=0.9) for _ in range(33)]
    _image = [_LM(0.5, 0.5, presence=0.7) for _ in range(33)]
    _packed = PoseEstimator._pack(_world, _image)
    check("PoseEstimator 输出内部 landmark 结构（含 vis）",
          len(_packed["world"]) == 33 and len(_packed["image"]) == 33
          and _packed["vis"][0] == 0.7 and _packed["hip_img_x"] == 0.5)
    check("visibility 缺失时 presence 回退/再缺失为1.0",
          _lm_visibility(_LM(0, 0, presence=0.3)) == 0.3
          and _lm_visibility(_LM(0, 0)) == 1.0)
    # 模拟器事件字段同步
    import sys as _sys
    _sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import simulator as _sim
    _sev = _sim.enrich_event({"action": "PUNCH", "amplitude": 0.8})
    check("simulator 事件字段同步",
          _sev["source"] == "simulator" and _sev["phase"] == "peak"
          and 0.0 <= _sev["confidence"] <= 1.0
          and _sev["quality"] == {"visibility": 1.0, "stability": 1.0})
    # 回放确定性与指标（合成固定样本集）
    import replay as _replay
    _all_ok, _det_ok = True, True
    for _name, (_frames, _labels) in _replay.synthetic_samples().items():
        _hdr = {"num_players": max(len(f["players"]) for f in _frames),
                "labels": _labels}
        _r1 = _replay.run_replay(frames=_frames, header=_hdr)
        _r2 = _replay.run_replay(frames=_frames, header=_hdr)
        _all_ok = _all_ok and _r1["metrics"]["false_positives"] == 0 \
            and _r1["metrics"]["false_negatives"] == 0
        _det_ok = _det_ok and _r1["events"] == _r2["events"]
    _m = _replay.run_replay(
        frames=_replay.synthetic_samples()["out_of_frame.jsonl"][0],
        header={"num_players": 1,
                "labels": _replay.synthetic_samples()["out_of_frame.jsonl"][1]}
    )["metrics"]
    check("回放固定样本集无误触发/漏触发", _all_ok)
    check("回放事件序列确定性", _det_ok)
    check("回放指标含跟踪丢失与 P50/P95",
          _m["tracking_lost_episodes"] == 1
          and _m["infer_ms_p50"] is not None and _m["infer_ms_p95"] >= _m["infer_ms_p50"]
          and _m["latency_ms_p95"] >= _m["latency_ms_p50"])
    with tempfile.TemporaryDirectory() as _td:
        _rp = os.path.join(_td, "rec.jsonl")
        _frames, _labels = _replay.synthetic_samples()["normal_actions.jsonl"]
        _replay.write_recording(_rp, _frames, {"labels": _labels})
        _hdr2, _frames2 = _replay.read_recording(_rp)
        check("回放录制格式读写往返",
              _hdr2["format"] == "dongzuo-replay" and len(_frames2) == len(_frames)
              and _replay.run_replay(_rp)["metrics"]["matched"] == 3)

    # --- 球检测：合成橙圆可检出、空图/绿圆不误报 ---
    try:
        import numpy as np
        import cv2 as _cv2
    except ImportError:
        print("SKIP 球检测（无 cv2/numpy 环境）")
        print("SELFTEST", "ALL PASS" if not fails else f"FAILURES {fails}")
        return 1 if fails else 0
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
    ap.add_argument("--config", default="",
                    help="阈值/冷却/滤波配置 JSON（默认同目录 perception_config.json）")
    ap.add_argument("--calibration-file", default="",
                    help="校准基线保存/加载路径（版本化 JSON；损坏回退重新校准）")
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
