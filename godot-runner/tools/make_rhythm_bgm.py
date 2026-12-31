#!/usr/bin/env python3
"""程序生成音乐律动跟练整首歌 BGM：3 首曲目 x 3 难度共 9 个 OGG（44.1kHz 立体声）。

结构（与 data/rhythm_songs.json 同源，单一来源，改一处即改两处）：
  前奏4小节 -> 主歌12 -> 副歌12 -> 间奏4 -> 主歌12 -> 副歌12 -> 尾声4，共240拍。
  实际 BPM = 难度基准(简单90/普通105/困难120) x 段落BPM / 曲目峰值BPM。

v28 编曲（更丰富）：
  和弦铺底（I-V-vi-IV 三和弦，慢起慢收，左右展宽） / 琶音（副歌16分、主歌8分）
  / 底鼓每拍 + 副歌拍手+军鼓2/4拍 + 8/16分嗨帽 / 八分贝斯（副歌八度跳）
  / 乐句旋律（副歌半拍八度闪光） / 段末 16 分军鼓填充 / 进副歌前的噪声过门
  / 副歌首拍低频撞击 + 镲。段落之间有声场与密度差：前奏稀疏 -> 主歌 -> 副歌 ->
  间奏半速 -> 再主歌副歌 -> 尾声渐弱。

动作提示音层（让动作和音乐踩在点上）：
  tools/export_charts.gd 把谱面导到 data/charts_export.json；
  本脚本给每个音符在其时间点加一声短促提示音（踏步=亮音 880Hz，手部=叮音 1318Hz），
  玩家听到那一声时做动作即踩在点上。谱面是确定性的，导出结果与运行时一致。
  若 charts_export.json 不存在，则只生成音乐、不加提示音（并打印提醒）。

输出 assets/audio/rhythm_{song}_{diff}.ogg（44.1kHz 立体声，OGG Vorbis / libsndfile 编码）。
"""
import json
import os

import numpy as np

SR = 44100
ROOT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio")
# 曲目/难度单一来源：与 GDScript data/rhythm_data.gd 读同一份文件
DATA_JSON = os.path.join(os.path.dirname(__file__), "..", "data", "rhythm_songs.json")
CHART_JSON = os.path.join(os.path.dirname(__file__), "..", "data", "charts_export.json")

with open(DATA_JSON, "r", encoding="utf-8") as fh:
    _TABLE = json.load(fh)
try:
    with open(CHART_JSON, "r", encoding="utf-8") as fh:
        _CHARTS = json.load(fh)
except OSError:
    _CHARTS = {}

# 段落: [名称, BPM, 小节数, 类型]；_TABLE["songs"] 缺编曲参数时用下方兜底
SONGS = _TABLE["songs"]
DIFFS = [(d["id"], d["bpm"]) for d in _TABLE["difficulties"]]

# 每首曲目的编曲参数（乐理：和弦根音 / 音阶 / 主歌旋律级 / 副歌旋律级 / 柔和音 / 和弦性质）
_ARRANGEMENTS = {
    "neon": {
        # C大调 I-V-vi-IV，贝斯根音 / 五声音阶旋律（C G Am F）
        "bass": [130.81, 196.00, 220.00, 174.61],
        "chord_q": [0, 0, 1, 0],  # 0 大三和弦 / 1 小三和弦
        "scale": [523.25, 587.33, 659.25, 783.99, 880.00, 1046.50],
        "verse_mel": [0, 2, 1, 2, 3, 2, 1, 0, 0, 2, 3, 4, 3, 2, 1, -1],
        "chorus_mel": [4, 3, 2, 3, 5, 4, 3, 2, 4, 3, 2, 1, 2, 1, 0, -1],
        "soft": False,
    },
    "morning": {
        # G大调 I-V-vi-IV 明亮流行走向（G D Em C）
        "bass": [98.00, 146.83, 164.81, 130.81],
        "chord_q": [0, 0, 1, 0],
        "scale": [587.33, 659.25, 783.99, 880.00, 987.77, 1174.66],
        "verse_mel": [0, 1, 2, 1, 3, 2, 1, 0, 2, 3, 4, 3, 2, 1, 0, -1],
        "chorus_mel": [3, 4, 5, 4, 3, 2, 3, 4, 2, 3, 1, 2, 0, 1, 2, -1],
        "soft": False,
    },
    "star": {
        # D小调 vi-IV-I-V 走向（Dm-Bb-F-C），柔和五声旋律
        "bass": [146.83, 116.54, 174.61, 130.81],
        "chord_q": [1, 0, 0, 0],
        "scale": [440.00, 523.25, 587.33, 659.25, 783.99, 880.00],
        "verse_mel": [1, -1, 2, -1, 3, -1, 2, 1, 0, -1, 1, -1, 2, -1, -1, -1],
        "chorus_mel": [3, 2, 1, 2, 4, 3, 2, 1, 2, 3, 2, 1, 0, 1, -1, -1],
        "soft": True,
    },
}

for _s in SONGS:
    _s.update(_ARRANGEMENTS.get(_s["id"], {"bass": [130.81], "chord_q": [0, 0, 0, 0],
        "scale": [523.25], "verse_mel": [0] * 16, "chorus_mel": [0] * 16, "soft": False}))


def beat_grid(song, base_bpm):
    """返回 (beats, total, secs)。
    beats: [(起始时刻, spb, 段落类型, 段内拍序, 全局拍序)]
    secs:  [(段落类型, 起始全局拍, 结束全局拍)]（结束为开区间）"""
    beats, t, secs = [], 0.0, []
    gi = 0
    for _name, bpm, bars, kind in song["sections"]:
        eff = round(base_bpm * bpm / song["peak"])
        spb = 60.0 / eff
        secs.append((kind, gi, gi + bars * 4))
        for i in range(bars * 4):
            beats.append((t, spb, kind, i, gi))
            t += spb
            gi += 1
    return beats, t, secs


def synth(song, base_bpm, diff_id=""):
    beats, total, secs = beat_grid(song, base_bpm)
    n = int((total + 1.2) * SR)
    buf = np.zeros((n, 2), dtype=np.float64)
    soft = song["soft"]
    rng = np.random.default_rng(sum(ord(ch) for ch in song["id"]) * 31
                                 + sum(ord(ch) for ch in diff_id))

    def tarr(dur):
        return np.arange(int(dur * SR)) / SR

    def add(start, samples, vol=1.0, pan=0.0):
        i0 = int(round(start * SR))
        if i0 < 0:
            i0 = 0
        if i0 >= n:
            return
        m = min(len(samples), n - i0)
        if m <= 0:
            return
        s = samples[:m]
        if s.ndim == 1:
            a = (pan + 1.0) * 0.25 * np.pi  # 等功率声像
            buf[i0:i0 + m, 0] += s * vol * np.cos(a)
            buf[i0:i0 + m, 1] += s * vol * np.sin(a)
        else:
            buf[i0:i0 + m] += s * vol

    def noise(dur, decay, bright=1.0):
        t = tarr(dur)
        z = np.diff(rng.standard_normal(len(t) + 1)) * 0.5 * bright
        return z * np.exp(-t * decay)

    def kick(dur=0.30):
        t = tarr(dur)
        f = 48 + 130 * np.exp(-t * 26)
        body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9)
        return body * 0.9 + noise(dur, 200, 0.6) * 0.25

    def hat(dur=0.055):
        return noise(dur, 90, 1.0) * 0.5

    def snare(dur=0.20):
        t = tarr(dur)
        body = np.sin(2 * np.pi * 180 * t) * np.exp(-t * 28)
        return noise(dur, 26, 0.9) * 0.7 + body * 0.45

    def clap(dur=0.22):
        t = tarr(dur)
        z = rng.standard_normal(len(t))
        env = np.zeros_like(t)
        for off in (0.0, 0.012, 0.024, 0.036):
            e = np.where(t >= off, np.exp(-(t - off) * 60), 0.0)
            env += e
        return z * env * 0.25

    def tone(freq, dur, attack=0.01, decay=3.0, harm=0.35, vib=0.0):
        t = tarr(dur)
        ph = 2 * np.pi * freq * t
        if vib:
            ph += vib * np.sin(2 * np.pi * 5.2 * t)
        v = np.sin(ph) + harm * np.sin(2 * ph) + 0.12 * np.sin(3 * ph)
        e = np.minimum(1.0, t / max(attack, 1e-4)) * np.exp(-t * decay)
        tail = min(int(0.01 * SR), len(e))
        if tail > 0:
            e[-tail:] *= np.linspace(1.0, 0.0, tail)
        return v * e

    def bass_tone(freq, dur):
        t = tarr(dur)
        ph = 2 * np.pi * freq * t
        v = np.sin(ph) + 0.30 * np.sin(2 * ph) + 0.12 * np.sin(3 * ph)
        return v * np.minimum(1.0, t / 0.006) * np.exp(-t * 2.6)

    def pad_chord(freqs, dur, detune=0.003):
        t = tarr(dur)
        v = np.zeros_like(t)
        for f in freqs:
            for d in (-detune, 0.0, detune):
                v += np.sin(2 * np.pi * f * (1 + d) * t)
        v /= max(1, len(freqs))
        e = np.clip(np.minimum(1.0, t / 0.35) * np.minimum(1.0, (dur - t) / 0.4), 0.0, 1.0)
        return v * e

    def arp_tone(freq, dur):
        t = tarr(dur)
        ph = 2 * np.pi * freq * t
        return (np.sin(ph) + 0.35 * np.sin(3 * ph)) * np.exp(-t * 16)

    def riser(dur):
        t = tarr(dur)
        return noise(dur, 0.0, 1.0) * (t / max(dur, 1e-4)) ** 2

    def impact(dur=0.6):
        t = tarr(dur)
        f = 40 + 60 * np.exp(-t * 12)
        return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 4)

    kick_s, hat_s, snare_s, clap_s = kick(), hat(), snare(), clap()
    sec_end, next_kind = {}, {}
    for i, (kind, sgi, egi) in enumerate(secs):
        for g in range(sgi, egi):
            sec_end[g] = egi
        next_kind[egi - 1] = secs[i + 1][0] if i + 1 < len(secs) else ""
    chorus_starts = {sgi for (kind, sgi, _e) in secs if kind == "chorus"}

    for bt, spb, kind, sec_i, gi in beats:
        bar = gi // 4
        b4 = gi % 4
        last_in_sec = gi == sec_end[gi] - 1
        fade = 1.0
        if kind == "outro":
            fade = max(0.12, 1.0 - sec_i / 16.0 * 0.88)

        # ---- 底鼓 ----
        kv = (0.65 if soft else 0.9) * fade
        if kind in ("verse", "chorus"):
            add(bt, kick_s, kv)
        elif kind == "intro" and b4 % 2 == 0:
            add(bt, kick_s, kv * 0.7)
        elif kind in ("interlude", "outro") and b4 in (0, 2):
            add(bt, kick_s, kv * 0.8)
        # ---- 嗨帽 ----
        if kind in ("verse", "chorus"):
            hv = (0.09 if soft else 0.15) * fade
            add(bt + spb * 0.5, hat_s, hv, 0.35)
            if kind == "chorus":
                add(bt + spb * 0.25, hat_s, hv * 0.6, -0.35)
                add(bt + spb * 0.75, hat_s, hv * 0.6, -0.35)
        elif kind in ("intro", "interlude"):
            add(bt + spb * 0.5, hat_s, 0.07 * fade, 0.3)
        # ---- 拍手 / 军鼓（2/4 拍）----
        if kind == "chorus":
            if b4 in (1, 3):
                add(bt, clap_s, 0.42 * fade, -0.15)
                add(bt, snare_s, 0.25 * fade, 0.15)
        elif kind == "verse" and not soft and b4 == 3:
            add(bt, snare_s, 0.22 * fade, 0.1)
        # ---- 16 分军鼓填充 ----
        if kind in ("verse", "chorus") and gi % 8 == 7:
            for k in range(3):
                add(bt + spb * (0.25 + 0.25 * k), snare_s, 0.16 + 0.05 * k, 0.2)
        # ---- 进副歌的过门 + 副歌首拍撞击 ----
        if last_in_sec and next_kind.get(gi) == "chorus":
            add(bt - spb, riser(spb * 2.0), 0.16)
        if gi in chorus_starts:
            add(bt, impact(), 0.5)
            add(bt, noise(0.5, 6.0, 1.0), 0.12)
        # ---- 和弦 / 贝斯 ----
        root = song["bass"][bar % 4]
        q = song.get("chord_q", [0, 0, 0, 0])[bar % 4]
        third = 3 if q == 1 else 4
        chord_freqs = [root * 2.0, root * 2.0 * 2 ** (third / 12.0),
                       root * 2.0 * 2 ** (7 / 12.0)]
        if kind == "chorus" and not soft:
            add(bt, bass_tone(root, spb * 0.46), 0.42 * fade)
            add(bt + spb * 0.5, bass_tone(root * 1.5, spb * 0.46), 0.32 * fade)
        elif kind in ("interlude", "outro", "intro"):
            if b4 == 0:
                add(bt, bass_tone(root, spb * 3.8),
                    (0.30 if kind == "intro" else 0.38) * fade)
        else:
            add(bt, bass_tone(root, spb * 0.95), 0.44 * fade)
        pad_vol = {"intro": 0.16, "verse": 0.10, "chorus": 0.17,
                   "interlude": 0.20, "outro": 0.16}.get(kind, 0.0)
        if b4 == 0 and pad_vol > 0:
            add(bt, pad_chord(chord_freqs, spb * 4.0 * 0.98), pad_vol * fade)
        # ---- 琶音 ----
        arp_vol = {"chorus": 0.14, "verse": 0.065, "intro": 0.09,
                   "interlude": 0.10, "outro": 0.07}.get(kind, 0.0) * fade
        steps = 4 if kind == "chorus" else (2 if arp_vol > 0 else 0)
        for k in range(steps):
            idx = (gi * steps + k) % len(chord_freqs)
            octave = 2.0 if (gi + k) % 4 == 3 else 1.0
            add(bt + spb * k / steps,
                arp_tone(chord_freqs[idx] * octave, spb / steps * 0.8),
                arp_vol, 0.6 if (gi + k) % 2 else -0.6)
        # ---- 旋律 ----
        pat = song["chorus_mel"] if kind == "chorus" else song["verse_mel"]
        deg = pat[gi % 16]
        if kind in ("intro", "interlude", "outro"):
            if b4 == 0 and deg >= 0:
                add(bt, tone(song["scale"][deg], spb * 1.9, 0.08,
                             1.6 if soft else 2.4, 0.3), 0.18 * fade, 0.2)
        elif deg >= 0:
            add(bt, tone(song["scale"][deg], spb * 0.95, 0.01, 3.2, 0.3),
                (0.24 if soft else 0.30) * fade, -0.15)
            if kind == "chorus" and not soft and b4 in (1, 3):
                add(bt + spb * 0.5, tone(song["scale"][deg] * 2, spb * 0.45,
                                         0.005, 5.0, 0.2), 0.09 * fade, 0.3)

    # ---- 动作提示音层：每个音符一声（踏步亮音 / 手部叮音）----
    notes = _CHARTS.get(song["id"], {}).get(diff_id, [])
    for t, action in notes:
        if str(action).startswith("step"):
            add(float(t), arp_tone(880.0, 0.07), 0.10)
        else:
            add(float(t), arp_tone(1318.5, 0.09), 0.085)

    # 首尾淡入淡出 + 防爆音
    fi = int(0.03 * SR)
    buf[:fi] *= np.linspace(0, 1, fi)[:, None]
    fo = int(2.0 * SR)
    buf[-fo:] *= np.linspace(1, 0, fo)[:, None]
    peak = max(0.001, float(np.max(np.abs(buf))))
    return buf * (0.92 / peak), total


def write_ogg(samples, path):
    # 用 libsndfile 写 OGG Vorbis（不依赖系统 ffmpeg）；
    # 整段大数组一次写入会让 libsndfile 的 Vorbis 编码器栈溢出，改为分块写。
    import soundfile as sf
    with sf.SoundFile(path, mode="w", samplerate=SR, channels=2,
                      format="OGG", subtype="VORBIS") as fh:
        step = 16384
        for i in range(0, len(samples), step):
            fh.write(samples[i:i + step].astype(np.float32))


if __name__ == "__main__":
    os.makedirs(ROOT, exist_ok=True)
    if not _CHARTS:
        print("警告：data/charts_export.json 不存在，本次 BGM 不含动作提示音层；"
              "先跑：godot --headless --path <项目> --script res://tools/export_charts.gd")
    for song in SONGS:
        for diff, base in DIFFS:
            samples, total = synth(song, base, diff)
            path = os.path.join(ROOT, "rhythm_%s_%s.ogg" % (song["id"], diff))
            write_ogg(samples, path)
            print(path, "dur %.1fs (%.0f:%02.0f)" % (total, total // 60, total % 60),
                  "size %.2fMB" % (os.path.getsize(path) / 1e6))
