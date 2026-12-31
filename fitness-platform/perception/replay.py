"""离线回放：脱敏录制格式读写 + 固定样本集 + 回放运行器与指标。

格式见 docs/replay-format.md。录制只存骨骼点（landmarks+visibility），
默认不存画面；可选 video_ref 仅为本地引用字符串，不随样本分发。
用法:
  python perception/replay.py perception/replay_samples/normal_actions.jsonl
  python perception/replay.py --make-samples perception/replay_samples
输出 JSON: {events: [...], metrics: {误触发/漏触发/跟踪丢失/
推理耗时与端到端延迟 P50/P95, ...}}。同一录制+同一配置事件序列确定。
"""
import argparse
import json
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mediapipe_source import (  # noqa: E402
    L_ANK, L_EL, L_HIP, L_KNEE, L_SH, L_WR, NOSE, PlayerTracker, R_ANK,
    R_EL, R_HIP, R_KNEE, R_SH, R_WR, _valid_world, landmarks_to_pose,
    load_config)

FORMAT = "dongzuo-replay"
FORMAT_VERSION = 1


# --- 录制格式读写 ---
def write_recording(path, frames, header=None):
    """frames: [{t, players:[{landmarks:[[x,y,z,vis]*33]|None, hip_img_x}],
    labels?: [{action,t,player_id}], infer_ms?, latency_ms?}]"""
    hdr = {"format": FORMAT, "version": FORMAT_VERSION,
           "source": "synthetic", "video_ref": None,
           "privacy": "landmarks+visibility only; no image/video",
           "num_players": max((len(f.get("players", [])) for f in frames),
                              default=1),
           "labels": []}
    if header:
        hdr.update(header)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(json.dumps(hdr, ensure_ascii=False) + "\n")
        for f in frames:
            fh.write(json.dumps(f, ensure_ascii=False) + "\n")
    return hdr


def read_recording(path):
    """-> (header, frames)。格式/版本不符抛 ValueError。"""
    with open(path, encoding="utf-8") as fh:
        lines = [ln for ln in fh if ln.strip()]
    if not lines:
        raise ValueError("empty recording")
    try:
        header = json.loads(lines[0])
        frames = [json.loads(ln) for ln in lines[1:]]
    except ValueError as exc:
        raise ValueError("corrupt recording: %s" % exc) from exc
    if not isinstance(header, dict) or header.get("format") != FORMAT:
        raise ValueError("not a %s recording" % FORMAT)
    if header.get("version") != FORMAT_VERSION:
        raise ValueError("unsupported replay version: %r" % header.get("version"))
    for f in frames:
        if not isinstance(f, dict) or not isinstance(f.get("t"), (int, float)):
            raise ValueError("frame missing numeric t")
    return header, frames


# --- 指标 ---
def percentile(values, q):
    if not values:
        return None
    vals = sorted(values)
    if len(vals) == 1:
        return round(float(vals[0]), 3)
    pos = (len(vals) - 1) * q
    lo, hi = int(math.floor(pos)), int(math.ceil(pos))
    return round(float(vals[lo] + (vals[hi] - vals[lo]) * (pos - lo)), 3)


def match_labels(events, labels, tolerance=0.75):
    """贪心最近匹配（同动作/同玩家/容差内）-> (matched, fp, fn)。"""
    used = [False] * len(events)
    matched = 0
    for lab in sorted(labels, key=lambda x: x["t"]):
        best, best_dt = None, None
        for i, e in enumerate(events):
            if used[i] or e["action"] != lab["action"] \
                    or e.get("player_id", 0) != lab.get("player_id", 0):
                continue
            dt = abs(e["t"] - lab["t"])
            if dt <= tolerance and (best_dt is None or dt < best_dt):
                best, best_dt = i, dt
        if best is not None:
            used[best] = True
            matched += 1
    return matched, len(events) - matched, len(labels) - matched


def run_replay(path=None, frames=None, header=None, config=None,
               calib_seconds=2.0, tolerance=0.75):
    """回放一遍 -> {events, metrics}。config 可为 dict 或配置路径。"""
    if path is not None:
        header, frames = read_recording(path)
    header = header or {}
    frames = frames or []
    cfg = load_config(config) if isinstance(config, str) else config
    num_players = int(header.get("num_players") or
                      max((len(f.get("players", [])) for f in frames),
                          default=1))
    tracker = PlayerTracker(num_players, calib_seconds=calib_seconds,
                            config=cfg, quiet=True)
    events, infer, latency = [], [], []
    labels = list(header.get("labels") or [])
    lost_episodes = lost_frames = dropped = 0
    prev_status = [None] * num_players
    for frame in frames:
        t = float(frame["t"])
        labels.extend(frame.get("labels") or [])
        t0 = time.perf_counter()
        detections = []
        for pl in frame.get("players", []):
            lm = pl.get("landmarks") if isinstance(pl, dict) else None
            if not lm:
                continue
            world = [(float(p[0]), float(p[1]), float(p[2])) for p in lm]
            if not _valid_world(world):
                dropped += 1
                continue
            vis = [float(p[3]) if len(p) > 3 else 1.0 for p in lm]
            pose, feat = landmarks_to_pose(world)
            detections.append({"feat": feat, "pose": pose, "vis": vis,
                               "hip_img_x": float(pl.get("hip_img_x", 0.5))})
        players = tracker.update(detections, t)
        proc_ms = (time.perf_counter() - t0) * 1000.0
        infer.append(float(frame["infer_ms"]) if "infer_ms" in frame
                     else proc_ms)
        latency.append(float(frame["latency_ms"]) if "latency_ms" in frame
                       else proc_ms)
        for pl in players:
            pid = pl["id"]
            if pl["status"] == "lost":
                lost_frames += 1
                if prev_status[pid] not in (None, "lost", "absent"):
                    lost_episodes += 1
            prev_status[pid] = pl["status"]
            for e in pl["events"]:
                events.append({"t": round(t, 3), "player_id": pid,
                               "action": e["action"],
                               "amplitude": e.get("amplitude"),
                               "confidence": e.get("confidence"),
                               "phase": e.get("phase"),
                               "quality": e.get("quality"),
                               "source": e.get("source")})
    matched, fp, fn = match_labels(events, labels, tolerance)
    metrics = {
        "frames": len(frames), "events": len(events), "labels": len(labels),
        "matched": matched, "false_positives": fp, "false_negatives": fn,
        "precision": round(matched / len(events), 3) if events else None,
        "recall": round(matched / len(labels), 3) if labels else None,
        "tracking_lost_episodes": lost_episodes,
        "tracking_lost_frames": lost_frames,
        "dropped_invalid_frames": dropped,
        "infer_ms_p50": percentile(infer, 0.50),
        "infer_ms_p95": percentile(infer, 0.95),
        "latency_ms_p50": percentile(latency, 0.50),
        "latency_ms_p95": percentile(latency, 0.95),
        "tolerance_s": tolerance,
    }
    return {"events": events, "metrics": metrics}


# --- 合成固定样本集 ---
def _person(squat=0.0, jump=0.0, left_arm="down", vis=1.0):
    """合成站立/蹲/跳/举手骨骼（world 坐标，约定同 mediapipe_source）。"""
    p = [(0.0, 0.0, 0.0)] * 33
    p = list(p)
    dy = squat - jump
    p[L_HIP], p[R_HIP] = (0.10, dy, 0.0), (-0.10, dy, 0.0)
    p[L_SH], p[R_SH] = (0.20, -0.55 + dy, 0.0), (-0.20, -0.55 + dy, 0.0)
    p[NOSE] = (0.0, -0.75 + dy, -0.05)
    knee_fwd = -0.05 * (squat / 0.4) if squat else 0.0  # 膝弯>45 且大腿前抬<55，不串 HIGH_KNEE
    p[L_KNEE], p[R_KNEE] = (0.11, 0.45, knee_fwd), (-0.11, 0.45, knee_fwd)
    ank_z = 0.05 * (squat / 0.4) if squat else 0.0
    p[L_ANK], p[R_ANK] = (0.11, 0.90 - jump, ank_z), (-0.11, 0.90 - jump, ank_z)
    if left_arm == "up":
        p[L_EL], p[L_WR] = (0.20, -0.85 + dy, 0.0), (0.16, -1.15 + dy, 0.0)
    else:
        p[L_EL], p[L_WR] = (0.24, -0.28 + dy, 0.0), (0.26, -0.02 + dy, 0.0)
    p[R_EL], p[R_WR] = (-0.24, -0.28 + dy, 0.0), (-0.26, -0.02 + dy, 0.0)
    return [[round(x, 4), round(y, 4), round(z, 4), vis] for x, y, z in p]


def _frames(segments, fps=30.0):
    """segments: [(n_frames, [player_dict|None,...])] -> frames+段起始时刻。"""
    frames, starts, i = [], [], 0
    for n, players in segments:
        starts.append(round(i / fps, 3))
        for _ in range(n):
            frames.append({
                "t": round(i / fps, 3),
                "players": players,
                "infer_ms": 10.0 + (i % 5), "latency_ms": 20.0 + (i % 7)})
            i += 1
    return frames, starts


def _pl(lm, x=0.5):
    return {"landmarks": lm, "hip_img_x": x}


def synthetic_samples():
    """固定样本集：正常/边界/遮挡/出画/多人交叉。返回 {文件名: (frames, labels)}。"""
    stand, squat = _pl(_person()), _pl(_person(squat=0.4))
    samples = {}
    frames, st = _frames([(70, [stand]), (15, [squat]), (15, [stand]),
                          (15, [_pl(_person(left_arm="up"))]), (15, [stand]),
                          (15, [_pl(_person(jump=0.25))]), (15, [stand])])
    samples["normal_actions.jsonl"] = (frames, [
        {"action": "SQUAT", "t": st[1], "player_id": 0},
        {"action": "RAISE_LEFT", "t": st[3], "player_id": 0},
        {"action": "JUMP", "t": st[5], "player_id": 0}])
    frames, st = _frames([(70, [stand]),
                          (15, [_pl(_person(squat=0.15))]), (15, [stand]),
                          (15, [squat]), (15, [stand])])
    samples["boundary.jsonl"] = (frames, [
        {"action": "SQUAT", "t": st[3], "player_id": 0}])
    # 遮挡：低可见下蹲不触发，可见度恢复（仍蹲）才触发，标注记恢复时刻
    frames, st = _frames([(70, [stand]),
                          (15, [_pl(_person(squat=0.4, vis=0.2))]),
                          (15, [squat]), (15, [stand])])
    samples["occlusion.jsonl"] = (frames, [
        {"action": "SQUAT", "t": st[2], "player_id": 0}])
    frames, st = _frames([(70, [stand]), (30, [{"landmarks": None}]),
                          (15, [stand]), (15, [squat]), (15, [stand])])
    samples["out_of_frame.jsonl"] = (frames, [
        {"action": "SQUAT", "t": st[3], "player_id": 0}])
    # 多人交叉：P1 左->右、P2 右->左，之后 P1（已在右）下蹲
    segs = [(70, [_pl(_person(), 0.30), _pl(_person(), 0.70)])]
    cross = []
    for i in range(60):
        x1 = 0.30 + 0.40 * i / 59
        cross.append((1, [_pl(_person(), round(x1, 3)),
                          _pl(_person(), round(1.0 - x1, 3))]))
    segs += cross
    segs += [(15, [_pl(_person(), 0.70), _pl(_person(), 0.30)]),
             (15, [_pl(_person(squat=0.4), 0.70), _pl(_person(), 0.30)]),
             (15, [_pl(_person(), 0.70), _pl(_person(), 0.30)])]
    frames, st = _frames(segs)
    samples["multi_cross.jsonl"] = (frames, [
        {"action": "SQUAT", "t": st[-2], "player_id": 0}])
    return samples


def make_samples(directory):
    os.makedirs(directory, exist_ok=True)
    written = []
    for name, (frames, labels) in synthetic_samples().items():
        path = os.path.join(directory, name)
        write_recording(path, frames, {"labels": labels,
                                       "scenario": name[:-6]})
        written.append(path)
    return written


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("recording", nargs="?", help="录制文件 .jsonl")
    ap.add_argument("--make-samples", metavar="DIR",
                    help="生成合成固定样本集到该目录")
    ap.add_argument("--config", default="", help="感知配置 JSON 路径")
    ap.add_argument("--tolerance", type=float, default=0.75,
                    help="标注匹配容差秒（默认 0.75）")
    args = ap.parse_args()
    if args.make_samples:
        for pth in make_samples(args.make_samples):
            print("wrote", pth)
    elif args.recording:
        result = run_replay(args.recording,
                            config=args.config or None,
                            tolerance=args.tolerance)
        print(json.dumps(result, ensure_ascii=False, indent=1))
    else:
        ap.error("需要录制文件或 --make-samples")
