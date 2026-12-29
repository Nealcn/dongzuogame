"""感知层模拟器：程序生成骨骼流+事件流，按协议 v1 以 30fps UDP 发送。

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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=9527)
    ap.add_argument("--seconds", type=float, default=0.0)
    ap.add_argument("--transport", choices=["udp","tcp"], default="udp")
    ap.add_argument("--speed", type=float, default=1.0, help="动作时间倍率，录制慢渲染时调小")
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
    # 事件重复发送 3 帧防丢（协议约定）
    pending = []
    while True:
        now = time.monotonic()
        elapsed = now - start
        if args.seconds and elapsed > args.seconds:
            break
        pose, events = pose_at(elapsed * args.speed)
        for e in events:
            pending.append([e, 3])
        send_events = []
        for item in pending:
            send_events.append(item[0])
            item[1] -= 1
        pending = [i for i in pending if i[1] > 0]
        msg = {"v": 1, "t": round(now, 3), "pose": pose, "events": send_events}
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
