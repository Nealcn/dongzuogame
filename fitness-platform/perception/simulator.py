"""感知层模拟器：程序生成骨骼流+事件流，按协议 v2 以 30fps UDP 发送。

用法: python3 perception/simulator.py [--port 9527] [--seconds 0]
seconds=0 表示无限循环。真实感知端（MediaPipe）替换 pose_at 的来源即可，
协议与发送逻辑不变。见 docs/perception-protocol.md。
"""
import argparse
import json
import math
import socket
import time

LOOP = 13.0  # 一轮动作循环秒数


def enrich_event(e):
    """与真实感知端一致的事件字段：confidence/phase/quality/source。
    confidence 由 amplitude 裕度单调推导（模拟器无真实可见度，quality=1）。"""
    amp = max(0.0, min(1.0, float(e.get("amplitude", 0.5))))
    margin = max(0.0, amp - 0.5) * 2.0
    e = dict(e)
    e["confidence"] = round(0.5 + 0.5 * (1.0 - math.exp(-margin)), 3)
    e["phase"] = {"STEP_1": "completed", "STEP_2": "completed",
                  "STEP_3": "completed", "STEP_4": "completed",
                  "PAUSE": "completed", "PUNCH": "peak"}.get(
                      e.get("action"), "started")
    e["quality"] = {"visibility": 1.0, "stability": 1.0}
    e["source"] = "simulator"
    return e


def base_pose():
    return {"hips_y": 0.0, "bones": {
        "leftUpperArm": [72.0, 0.0, 0.0],
        "rightUpperArm": [72.0, 0.0, 0.0],
        "leftLowerArm": [8.0, 0.0, 0.0],
        "rightLowerArm": [8.0, 0.0, 0.0],
    }}


def pose_at(t):
    """返回 (pose, events)。时间线: 站立→举手→蹲→扭腰→出拳→跳→站立。"""
    pose = base_pose()
    b = pose["bones"]
    events = []
    t = t % LOOP

    def near(x, eps=1 / 60):
        return abs(t - x) < eps

    if 1.0 <= t < 3.5:  # 举右手挥手
        k = min((t - 1.0) / 0.5, 1.0)
        b["rightUpperArm"] = [72.0 - 167.0 * k, 0.0, 0.0]
        b["rightLowerArm"] = [8.0 + math.sin(t * 10.0) * 28.0 * k, 0.0, 0.0]
        b["head"] = [0.0, math.sin(t * 2.0) * 10.0, 0.0]
        if near(1.5):
            events.append({"action": "RAISE_RIGHT", "amplitude": 0.9})
    elif 3.5 <= t < 5.5:  # 蹲 x2
        s = math.sin((t - 3.5) * math.pi) * 0.5 + 0.5
        pose["hips_y"] = -0.42 * s
        for side in ("left", "right"):
            b[side + "UpperLeg"] = [62.0 * s, 0.0, 0.0]
            b[side + "LowerLeg"] = [78.0 * s, 0.0, 0.0]
            b[side + "UpperArm"] = [72.0 - 30.0 * s, 0.0, 0.0]
        b["spine"] = [28.0 * s, 0.0, 0.0]
        if near(4.0) or near(5.0):
            events.append({"action": "SQUAT", "amplitude": 0.85})
    elif 5.5 <= t < 7.5:  # 扭腰
        w = math.sin((t - 5.5) * math.pi * 1.5)
        b["spine"] = [0.0, w * 32.0, 0.0]
        b["chest"] = [0.0, w * 18.0, 0.0]
        b["leftUpperArm"] = [72.0 - w * 45.0, 0.0, 0.0]
        b["rightUpperArm"] = [72.0 - w * 45.0, 0.0, 0.0]
        if near(5.83):
            events.append({"action": "TWIST", "amplitude": 0.7})
    elif 7.5 <= t < 9.5:  # 出拳 x4（左右交替）
        ph = (t - 7.5) % 0.5
        side = "right" if int((t - 7.5) / 0.5) % 2 == 0 else "left"
        k = math.sin(min(ph / 0.3, 1.0) * math.pi)
        b[side + "UpperArm"] = [72.0 - 55.0 * k, 0.0, 0.0]
        b[side + "LowerArm"] = [8.0 - 8.0 * k, 0.0, 0.0]
        b["spine"] = [10.0 * k, (18.0 if side == "right" else -18.0) * k, 0.0]
        if near(7.8) or near(8.3) or near(8.8) or near(9.3):
            events.append({"action": "PUNCH", "amplitude": 0.8})
    elif 9.5 <= t < 11.5:  # 跳 x2
        ph = (t - 9.5) % 1.0
        if ph < 0.35:
            s = ph / 0.35
            pose["hips_y"] = -0.3 * s
            for side in ("left", "right"):
                b[side + "UpperLeg"] = [55.0 * s, 0.0, 0.0]
                b[side + "LowerLeg"] = [70.0 * s, 0.0, 0.0]
        else:
            s = math.sin((ph - 0.35) / 0.65 * math.pi)
            pose["hips_y"] = 0.45 * s
            for side in ("left", "right"):
                b[side + "UpperArm"] = [72.0 - 110.0 * s, 0.0, 0.0]
                b[side + "LowerLeg"] = [35.0 * s, 0.0, 0.0]
            if near(9.85) or near(10.85):
                events.append({"action": "JUMP", "amplitude": 0.75})
    return pose, events


def debug_at(pose):
    """验证页合成骨骼点+阈值指标（图像归一化坐标，顺序同 DEBUG_IDX）。"""
    b = pose["bones"]
    hy = pose.get("hips_y", 0.0)
    hip_y = 0.55 - hy * 0.35
    sh_y = hip_y - 0.23
    def wrist(side):
        ang = math.radians(b.get(side + "UpperArm", [72.0])[0])
        # 72°垂手 / -95°上举 -> 腕高与横向近似
        above = -math.cos(ang + math.radians(18)) * 0.55
        lat = 0.10 + abs(math.sin(ang)) * 0.10
        return above, lat
    la, ll = wrist("left"); ra, rl = wrist("right")
    knee = max(b.get("leftLowerLeg", [0.0])[0], b.get("rightLowerLeg", [0.0])[0])
    pts = [[0.5, sh_y - 0.09],
           [0.42, sh_y], [0.58, sh_y],
           [0.40, sh_y + 0.13], [0.60, sh_y + 0.13],
           [0.5 - ll, sh_y - la * 0.45], [0.5 + rl, sh_y - ra * 0.45],
           [0.46, hip_y], [0.54, hip_y],
           [0.45, hip_y + 0.20], [0.55, hip_y + 0.20],
           [0.45, 0.94 - max(hy, 0.0) * 0.3], [0.55, 0.94 - max(hy, 0.0) * 0.3]]
    metrics = {"hips_y": round(hy, 3), "knee_l": round(knee, 1),
               "knee_r": round(knee, 1), "wrist_l": round(la, 3),
               "wrist_r": round(ra, 3),
               "ankle_l": round(max(hy, 0.0) * 0.5, 3),
               "ankle_r": round(max(hy, 0.0) * 0.5, 3),
               "thigh_l": round(b.get("leftUpperLeg", [0.0])[0], 1),
               "thigh_r": round(b.get("rightUpperLeg", [0.0])[0], 1),
               "torso": 0.55, "scale": 1.0, "cal_quality": 1.0}
    return {"points": [[round(x, 3), round(y, 3)] for x, y in pts],
            "metrics": metrics}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=9527)
    ap.add_argument("--seconds", type=float, default=0.0)
    ap.add_argument("--transport", choices=["udp","tcp"], default="udp")
    ap.add_argument("--speed", type=float, default=1.0, help="动作时间倍率，录制慢渲染时调小")
    ap.add_argument("--event-repeat", type=int, default=1,
                    help="事件重复发送帧数（默认1，游戏端按 event_id 去重）")
    ap.add_argument("--players", type=int, default=1, choices=(1, 2),
                    help="2=双人（P2 动作相位错开 2.5s）")
    ap.add_argument("--latency-ms", type=float, default=0.0,
                    help="模拟感知链路延迟：t_event 提前此毫秒，验证延迟补偿判定")
    args = ap.parse_args()
    sock = None
    conn = None
    if args.transport == "tcp":
        srv = socket.socket()
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind((args.host, args.port))
        srv.listen(1)
        print(f"simulator tcp listening {args.host}:{args.port}", flush=True)
        conn, _ = srv.accept()
    else:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    start = time.monotonic()
    frame = 0
    event_seq = 0
    pending = []
    while True:
        now = time.monotonic()
        elapsed = now - start
        if args.seconds and elapsed > args.seconds:
            break
        players = []
        for pid in range(args.players):
            pose, events = pose_at(elapsed * args.speed + pid * 2.5)
            for e in events:
                e = enrich_event(e)
                event_seq += 1
                e["event_id"] = event_seq
                e["src_seq"] = frame
                e["t_event"] = round(now - args.latency_ms / 1000.0, 3)
                e["player_id"] = pid
                pending.append([pid, e, max(1, args.event_repeat)])
            players.append({"id": pid, "status": "tracking", "calib": 1.0,
                            "pose": pose, "events": [],
                            "debug": debug_at(pose)})
        for pid, e, _r in pending:
            players[pid]["events"].append(e)
        for item in pending:
            item[2] -= 1
        pending = [i for i in pending if i[2] > 0]
        msg = {"v": 2, "t": round(now, 3), "seq": frame, "players": players,
               "swapped": False, "stats": {"fps": 30.0, "infer_ms": 0.0, "drop": 0},
               "pose": players[0]["pose"], "events": players[0]["events"]}
        data = json.dumps(msg).encode("utf-8")
        if conn is not None:
            try:
                conn.sendall(data + b"\n")
            except BrokenPipeError:
                break
        else:
            sock.sendto(data, (args.host, args.port))
        frame += 1
        target = start + frame / 30.0
        time.sleep(max(0.0, target - time.monotonic()))
    print(f"simulator sent {frame} frames")


if __name__ == "__main__":
    main()
