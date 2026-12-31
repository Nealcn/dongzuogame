#!/usr/bin/env python3
"""自选歌曲导入工具（律动 MVP）：本地音频 -> 自动节拍检测 -> 谱面歌曲包。

用法:
    python3 tools/import_song.py <音频.mp3|wav|ogg> [--out-dir 目录] [--title 歌名]
    python3 tools/import_song.py <音频> --chart-only chart.json   # 只出谱面 JSON

默认输出歌曲包目录（默认 ./custom_songs/<歌名>/，内含 audio.<ext> + chart.json），
把该目录放进游戏 user://custom_songs/ 后选歌页即可列出游玩；也可以在游戏里按 I
选音频文件导入（同目录有 chart.json 时直接导入歌曲包）。

方法（纯 numpy + ffmpeg 解码，不依赖 librosa）:
  1. ffmpeg 解码为 22050Hz 单声道 PCM。
  2. STFT 谱通量（spectral flux）+ 低频能量通量合成 onset 包络。
  3. onset 自相关 + 谐波求和估全局 BPM（50~180，折叠到 70~140 优先）。
  4. Ellis 式动态规划拍点跟踪：onset 强度奖励 - 拍间隔偏离先验周期惩罚，
     允许速度随段落漂移（真人歌曲/变速编曲）。
  5. 按现有难度密度口径出三档谱面（RULES-rhythm.md §4）:
     简单=每 2 拍 1 音符、只踏方块+上方位伸手；普通=每拍 1 音符少量休止、全八动作；
     困难=每拍 1 音符 + 强 onset 半拍加音。动作分配种子化确定性、左右交替、
     同动作间隔 >= 0.30s（感知约束，与 logic/chart_generator.gd 一致）。
"""
import argparse
import hashlib
import json
import os
import random
import shutil
import subprocess
import sys

import numpy as np

SR = 22050
HOP = 512            # 帧移 ~23.2ms
FRAME = 1024
# 动作集/约束与 data/rhythm_songs.json 同源（与 GDScript RhythmData 读同一份文件）
_DATA_JSON = os.path.join(os.path.dirname(__file__), "..", "data", "rhythm_songs.json")
with open(_DATA_JSON, "r", encoding="utf-8") as _fh:
    _TABLE = json.load(_fh)
_SETS = _TABLE.get("action_sets", {})
STEP_ACTIONS = _SETS["step_actions"]
HAND_ACTIONS = _SETS["hand_actions"]
EASY_ACTIONS = _SETS["easy_actions"]
LEFT = {"step_1", "step_2", "hand_lu", "hand_ld"}
SAME_ACTION_MIN = float(_TABLE.get("constraints", {}).get("same_action_min", 0.30))


def decode(path: str) -> np.ndarray:
    """ffmpeg 解码为单声道 float32 PCM。"""
    if shutil.which("ffmpeg") is None:
        raise SystemExit("需要 ffmpeg 解码音频（mp3/wav/ogg），请先安装 ffmpeg")
    cmd = ["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR),
           "-f", "s16le", "-"]
    out = subprocess.run(cmd, capture_output=True)
    if out.returncode != 0 or not out.stdout:
        raise SystemExit(f"ffmpeg 解码失败: {path}\n{out.stderr.decode(errors='replace')[:400]}")
    return np.frombuffer(out.stdout, dtype=np.int16).astype(np.float32) / 32768.0


def onset_envelope(x: np.ndarray) -> np.ndarray:
    """谱通量 + 低频通量 onset 包络，帧率 SR/HOP。"""
    n_frames = 1 + max(0, (len(x) - FRAME) // HOP)
    window = np.hanning(FRAME).astype(np.float32)
    idx = np.arange(FRAME)[None, :] + HOP * np.arange(n_frames)[:, None]
    frames = x[idx] * window
    mag = np.abs(np.fft.rfft(frames, axis=1))          # (T, 513)
    freqs = np.fft.rfftfreq(FRAME, 1.0 / SR)

    def band_flux(lo: float, hi: float) -> np.ndarray:
        sel = (freqs >= lo) & (freqs < hi)
        lm = np.log1p(20.0 * mag[:, sel])
        f = np.maximum(np.diff(lm, axis=0), 0.0).sum(axis=1)
        return np.concatenate([[0.0], f]) / (np.median(f) + 1e-6)

    # 分频段谱通量：低频（kick/贝斯）权重最高——拍点主要由低频定，
    # 高频 hat 常在半拍，全频等权会把拍点锁偏半拍（霓虹热身实测）。
    env = (5.0 * band_flux(20, 200) + 1.0 * band_flux(200, 2000)
           + 0.3 * band_flux(2000, 8000))
    # 局部归一化（约 1s 窗口中位数），压段落音量差；log 压缩防强度并列
    win = int(SR / HOP)
    pad = np.pad(env, win // 2, mode="edge")
    local_med = np.array([np.median(pad[i:i + win]) for i in range(len(env))])
    return np.log1p(env / (local_med + 1e-6)).astype(np.float64)


def estimate_bpm(env: np.ndarray) -> float:
    """自相关 + 谐波求和估 BPM。"""
    fps = SR / HOP
    e = env - env.mean()
    corr = np.correlate(e, e, mode="full")[len(e) - 1:]
    corr /= (corr[0] + 1e-9)
    best_bpm, best_score = 100.0, -1e18
    for bpm10 in range(500, 1801, 5):                  # 50.0~180.0，步长 0.5
        bpm = bpm10 / 10.0
        lag = 60.0 * fps / bpm
        score = 0.0
        for harm, w in ((1, 1.0), (2, 0.5), (3, 0.33), (4, 0.25)):
            li = int(round(lag * harm))
            if li < len(corr):
                score += w * corr[li]
        # 弱先验：偏好 70~140（健身律动常用区），防倍速/半速误判
        if bpm < 70 or bpm > 140:
            score *= 0.82
        if score > best_score:
            best_bpm, best_score = bpm, score
    return best_bpm


def track_beats(env: np.ndarray, bpm: float) -> list:
    """Ellis DP 拍点跟踪，返回拍点时刻（秒）列表。"""
    fps = SR / HOP
    period = 60.0 * fps / bpm                          # 先验拍间隔（帧）
    lo = max(4, int(period * 0.55))
    hi = int(period * 1.8) + 1
    lags = np.arange(lo, hi)
    # 转移惩罚：间隔偏离先验周期的对数比平方（紧度 alpha）
    alpha = 60.0
    trans = -alpha * (np.log(lags / period) ** 2)
    n = len(env)
    score = np.full(n, -1e18)
    prev = np.full(n, -1, dtype=int)
    # 起始：前 hi 帧可直接起拍
    score[:hi] = env[:hi]
    for t in range(hi, n):
        cand = score[t - lags] + trans
        k = int(np.argmax(cand))
        if cand[k] > 0 or score[t] < cand[k] + env[t]:
            score[t] = cand[k] + env[t]
            prev[t] = t - lags[k]
    # 回溯：从末尾 hi 帧内最高分处开始
    end = n - hi + int(np.argmax(score[n - hi:]))
    beats = []
    t = end
    while t >= 0:
        beats.append(t)
        t = int(prev[t])
    beats.reverse()
    # +1 帧偏移修正：谱通量峰值系统性早约一帧（霓虹热身实测中位 -28ms -> -6ms）
    times = [b * HOP / SR + HOP / SR for b in beats]
    strengths = [float(env[b]) for b in beats]
    return times, strengths


def pick_actions(times: list, diff_id: str, seed_key: str) -> list:
    """种子化动作分配：踏为主手为辅、左右交替偏好、同动作间隔>=0.30s、不连出3次。"""
    rng = random.Random(hashlib.sha256((seed_key + diff_id).encode()).hexdigest())
    pool_all = EASY_ACTIONS if diff_id == "easy" else STEP_ACTIONS + HAND_ACTIONS
    notes = []
    last_action, last_side, repeat, since_hand = "", "", 0, 99
    last_time_by_action = {}
    for t in times:
        best = None
        for _ in range(24):
            r = rng.random()
            if diff_id == "easy":
                a = rng.choice(STEP_ACTIONS) if r < 0.70 else rng.choice(["hand_lu", "hand_ru"])
            elif r < 0.56:
                a = rng.choice(STEP_ACTIONS)
            else:
                a = rng.choice(HAND_ACTIONS)
            side = "L" if a in LEFT else "R"
            if a == last_action and repeat >= 2:
                continue
            if t - last_time_by_action.get(a, -9.0) < SAME_ACTION_MIN:
                continue
            # 左右交替偏好：同侧连出两次后强行换边（候选不够时放宽）
            if side == last_side and notes and _ < 16 and rng.random() < 0.75:
                continue
            best = a
            break
        if best is None:  # 兜底：池中找满足同动作间隔的第一个
            for a in pool_all:
                if t - last_time_by_action.get(a, -9.0) >= SAME_ACTION_MIN and a != last_action:
                    best = a
                    break
            else:
                best = "step_1" if last_action != "step_1" else "step_4"
        repeat = repeat + 1 if best == last_action else 1
        last_action = best
        last_side = "L" if best in LEFT else "R"
        since_hand = 0 if best in HAND_ACTIONS else since_hand + 1
        last_time_by_action[best] = t
        notes.append({"time": round(float(t), 3), "action": best})
    return notes


def build_charts(beats: list, strengths: list, env: np.ndarray,
                 duration: float, seed_key: str) -> dict:
    """三档谱面，密度口径对齐 RULES-rhythm.md §4。"""
    fps = SR / HOP
    # 首尾各留约 2 拍不出音符（引入/收尾），与内置谱面首小节留白同理但更短
    core = [(t, s) for i, (t, s) in enumerate(zip(beats, strengths))
            if 2 <= i < len(beats) - 2 and t < duration - 0.5]
    if len(core) < 8:
        core = list(zip(beats, strengths))
    s_arr = np.array([s for _, s in core])
    weak_cut = np.percentile(s_arr, 15) if len(s_arr) else 0.0
    # 段落强度：拍强度 8 拍滑动均值，低强度段（前奏/间奏/尾声近似）谱面更疏，
    # 对齐内置谱面「前奏/间奏/尾声间隔翻倍、副歌最密」的密度口径。
    inten = np.convolve(s_arr, np.ones(8) / 8.0, mode="same") if len(s_arr) >= 8 else s_arr
    low_cut = np.percentile(inten, 30) if len(inten) else 0.0
    high_cut = np.percentile(inten, 60) if len(inten) else 0.0

    easy_times = [t for i, (t, s) in enumerate(core) if i % 2 == 0]
    # 普通：每拍一音符，弱拍少量休止（每 4 拍首拍不休）；低强度段每 2 拍一音符
    normal_times = [t for i, (t, s) in enumerate(core)
                    if (i % 4 == 0 or s > weak_cut)
                    and (inten[i] > low_cut or i % 2 == 0)]
    # 困难：每拍一音符（低强度段每 2 拍）+ 高强度段半拍强 onset 加音
    hard_times = [t for i, (t, s) in enumerate(core)
                  if inten[i] > low_cut or i % 2 == 0]
    for i in range(len(core) - 1):
        if inten[i] <= high_cut:
            continue
        t0, s0 = core[i]
        t1, s1 = core[i + 1]
        mid = (t0 + t1) / 2.0
        f = int(mid * fps)
        lo_f, hi_f = max(0, f - 2), min(len(env), f + 3)
        mid_strength = float(env[lo_f:hi_f].max()) if hi_f > lo_f else 0.0
        if mid_strength >= 0.65 * max(s0, s1) and mid_strength > weak_cut:
            hard_times.append(mid)
    hard_times.sort()
    return {
        "easy": pick_actions(easy_times, "easy", seed_key),
        "normal": pick_actions(normal_times, "normal", seed_key),
        "hard": pick_actions(hard_times, "hard", seed_key),
    }


def analyze(path: str) -> dict:
    x = decode(path)
    duration = len(x) / SR
    env = onset_envelope(x)
    bpm = estimate_bpm(env)
    beats, strengths = track_beats(env, bpm)
    # 实际拍间隔中位数反推 BPM（跟踪后更准，含变速时为中位速度）
    if len(beats) > 4:
        median_spb = float(np.median(np.diff(beats)))
        tracked_bpm = 60.0 / median_spb if median_spb > 0 else bpm
    else:
        tracked_bpm = bpm
    title = os.path.splitext(os.path.basename(path))[0]
    charts = build_charts(beats, strengths, env, duration, title)
    return {
        "version": 1,
        "title": title,
        "style": "自选歌曲",
        "bpm": round(float(tracked_bpm), 1),
        "bpm_autocorr": round(float(bpm), 1),
        "duration": round(float(duration), 3),
        "audio_file": "audio.ogg",  # 歌曲包统一转码 OGG，游戏端加载最稳
        "beats": [round(float(t), 3) for t in beats],
        "charts": charts,
        "generated_by": "tools/import_song.py (numpy onset+autocorr+DP beat tracking)",
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="自选歌曲导入：音频 -> 谱面歌曲包")
    ap.add_argument("audio", help="本地音频文件 mp3/wav/ogg")
    ap.add_argument("--out-dir", default=None,
                    help="歌曲包输出目录（默认 ./custom_songs/<歌名>）")
    ap.add_argument("--title", default=None, help="显示歌名（默认文件名）")
    ap.add_argument("--chart-only", default=None, help="只写谱面 JSON 到此路径")
    args = ap.parse_args()
    if not os.path.isfile(args.audio):
        raise SystemExit(f"找不到音频文件: {args.audio}")
    chart = analyze(args.audio)
    if args.title:
        chart["title"] = args.title
    if args.chart_only:
        with open(args.chart_only, "w", encoding="utf-8") as f:
            json.dump(chart, f, ensure_ascii=False, indent=1)
        out = args.chart_only
    else:
        out = args.out_dir or os.path.join("custom_songs", chart["title"])
        os.makedirs(out, exist_ok=True)
        # 转码为 OGG Vorbis（Godot 运行时加载最稳，mp3/wav 亦可由游戏兜底解析）
        enc = subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-i", args.audio,
             "-c:a", "libvorbis", "-q:a", "5",
             os.path.join(out, chart["audio_file"])],
            capture_output=True)
        if enc.returncode != 0:  # 无 libvorbis 时退回原样拷贝并改 audio_file
            ext = os.path.splitext(args.audio)[1].lower()
            chart["audio_file"] = "audio" + ext
            shutil.copyfile(args.audio, os.path.join(out, chart["audio_file"]))
        with open(os.path.join(out, "chart.json"), "w", encoding="utf-8") as f:
            json.dump(chart, f, ensure_ascii=False, indent=1)
    counts = {k: len(v) for k, v in chart["charts"].items()}
    print(json.dumps({"out": out, "title": chart["title"], "bpm": chart["bpm"],
                      "bpm_autocorr": chart["bpm_autocorr"],
                      "duration": chart["duration"], "beats": len(chart["beats"]),
                      "notes": counts}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
