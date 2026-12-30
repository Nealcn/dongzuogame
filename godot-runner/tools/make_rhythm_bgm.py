#!/usr/bin/env python3
"""程序生成音乐律动跟练整首歌 BGM：3 首曲目 x 3 难度共 9 个 OGG。

结构（与 rhythm.gd SONGS / DIFFICULTIES 保持一致，改一处改两处）：
  前奏4小节 -> 主歌12 -> 副歌12 -> 间奏4 -> 主歌12 -> 副歌12 -> 尾声4，共240拍。
  实际 BPM = 难度基准(简单90/普通105/困难120) x 段落BPM / 曲目峰值BPM。
编曲随段落：前奏稀疏 -> 主歌加旋律 -> 副歌加拍手/八度闪光/贝斯八分
  -> 间奏减半鼓点 -> 尾声渐弱。kick 落每拍、clap 落 2/4 拍、hat 落半拍，
  BGM 起播 = song_t 0，节拍点与谱面时间轴严格对齐。
输出 assets/audio/rhythm_{song}_{diff}.ogg（22050Hz 单声道，libvorbis q4）。
"""
import os
import subprocess
import tempfile
import wave

import numpy as np

SR = 22050
ROOT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio")

# 段落: (名称, BPM, 小节数, 类型)
SONGS = [
    {
        "id": "neon", "title": "霓虹热身", "peak": 116,
        "sections": [("前奏", 96, 4, "intro"), ("主歌", 104, 12, "verse"),
                     ("副歌", 112, 12, "chorus"), ("间奏", 100, 4, "interlude"),
                     ("主歌", 108, 12, "verse"), ("副歌", 116, 12, "chorus"),
                     ("尾声", 96, 4, "outro")],
        # C大调 I-V-vi-IV，贝斯根音 / 五声音阶旋律
        "bass": [130.81, 196.00, 220.00, 174.61],
        "scale": [523.25, 587.33, 659.25, 783.99, 880.00, 1046.50],
        "verse_mel": [0, 2, 1, 2, 3, 2, 1, 0, 0, 2, 3, 4, 3, 2, 1, -1],
        "chorus_mel": [4, 3, 2, 3, 5, 4, 3, 2, 4, 3, 2, 1, 2, 1, 0, -1],
        "soft": False,
    },
    {
        "id": "morning", "title": "晨光跃动", "peak": 110,
        "sections": [("前奏", 92, 4, "intro"), ("主歌", 100, 12, "verse"),
                     ("副歌", 108, 12, "chorus"), ("间奏", 96, 4, "interlude"),
                     ("主歌", 104, 12, "verse"), ("副歌", 110, 12, "chorus"),
                     ("尾声", 92, 4, "outro")],
        # G大调 I-V-vi-IV 明亮流行走向
        "bass": [98.00, 146.83, 164.81, 130.81],
        "scale": [587.33, 659.25, 783.99, 880.00, 987.77, 1174.66],
        "verse_mel": [0, 1, 2, 1, 3, 2, 1, 0, 2, 3, 4, 3, 2, 1, 0, -1],
        "chorus_mel": [3, 4, 5, 4, 3, 2, 3, 4, 2, 3, 1, 2, 0, 1, 2, -1],
        "soft": False,
    },
    {
        "id": "star", "title": "星空漫步", "peak": 104,
        "sections": [("前奏", 84, 4, "intro"), ("主歌", 92, 12, "verse"),
                     ("副歌", 100, 12, "chorus"), ("间奏", 88, 4, "interlude"),
                     ("主歌", 96, 12, "verse"), ("副歌", 104, 12, "chorus"),
                     ("尾声", 84, 4, "outro")],
        # D小调 vi-IV-I-V 走向（Dm-Bb-F-C），柔和五声旋律
        "bass": [146.83, 116.54, 174.61, 130.81],
        "scale": [440.00, 523.25, 587.33, 659.25, 783.99, 880.00],
        "verse_mel": [1, -1, 2, -1, 3, -1, 2, 1, 0, -1, 1, -1, 2, -1, -1, -1],
        "chorus_mel": [3, 2, 1, 2, 4, 3, 2, 1, 2, 3, 2, 1, 0, 1, -1, -1],
        "soft": True,
    },
]
DIFFS = [("easy", 90), ("normal", 105), ("hard", 120)]


def beat_grid(song, base_bpm):
    """返回 [(起始时刻, spb, 段落类型, 段内拍序, 全局拍序)] 与总时长。"""
    beats, t = [], 0.0
    for _name, bpm, bars, kind in song["sections"]:
        eff = round(base_bpm * bpm / song["peak"])
        spb = 60.0 / eff
        for i in range(bars * 4):
            beats.append((t, spb, kind, i, len(beats)))
            t += spb
    return beats, t


def synth(song, base_bpm):
    beats, total = beat_grid(song, base_bpm)
    n = int((total + 0.8) * SR)
    buf = np.zeros(n, dtype=np.float64)
    soft = song["soft"]

    def add(start, dur, samples, vol):
        i0 = int(start * SR)
        m = min(len(samples), int(dur * SR), n - i0)
        if m > 0 and i0 >= 0:
            buf[i0:i0 + m] += vol * samples[:m]

    def env(dur, attack, decay):
        t = np.arange(int(dur * SR)) / SR
        return t, np.minimum(1.0, t * attack) * np.exp(-t * decay)

    def kick(dur=0.28):
        t = np.arange(int(dur * SR)) / SR
        f = 150.0 * np.exp(-t * 18) + 45.0
        return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9)

    def hat(dur=0.06):
        t = np.arange(int(dur * SR)) / SR
        return np.sign(np.sin(2 * np.pi * 6800 * t)) * np.exp(-t * 60) * 0.5

    def clap(dur=0.18):
        t = np.arange(int(dur * SR)) / SR
        v = np.zeros_like(t)
        for off in (0.0, 0.012, 0.024):
            m = t >= off
            v[m] += np.sin(2 * np.pi * 1700 * (t[m] - off)) * np.exp(-(t[m] - off) * 35)
        return v * 0.6

    def tone(freq, dur):
        t, e = env(dur, 25 if soft else 40, 1.8 if soft else 3.2)
        harm = 0.15 if soft else 0.35
        return (np.sin(2 * np.pi * freq * t)
                + harm * np.sin(4 * np.pi * freq * t)) * e

    def bass_tone(freq, dur):
        t, e = env(dur, 30, 2.2 if soft else 4.5)
        return np.sin(2 * np.pi * freq * t) * e

    kick_s, hat_s, clap_s = kick(), hat(), clap()
    for bt, spb, kind, sec_i, gi in beats:
        bar = gi // 4
        beat_in_bar = gi % 4
        # 尾声最后 2 小节渐弱
        fade = 1.0
        if kind == "outro":
            fade = max(0.15, 1.0 - sec_i / 16.0 * 0.85)
        # 鼓：kick 每拍（间奏减半），hat 半拍，clap 2/4 拍（主歌/副歌）
        if kind != "interlude" or beat_in_bar in (0, 2):
            add(bt, 0.28, kick_s, (0.55 if soft else 0.85) * fade)
        if kind in ("verse", "chorus") or (kind == "intro" and beat_in_bar % 2 == 0):
            add(bt + spb / 2, 0.06, hat_s, (0.07 if soft else 0.16) * fade)
        if kind == "chorus" or (kind == "verse" and not soft):
            if beat_in_bar in (1, 3):
                add(bt, 0.18, clap_s, (0.22 if soft else 0.40) * fade)
        # 贝斯：每小节换根音；副歌八分音符
        root = song["bass"][bar % 4]
        if kind == "chorus" and not soft:
            add(bt, spb * 0.48, bass_tone(root, spb * 0.48), 0.40 * fade)
            add(bt + spb / 2, spb * 0.48, bass_tone(root * 1.5, spb * 0.48), 0.30 * fade)
        elif kind in ("interlude", "outro"):
            if beat_in_bar == 0:
                add(bt, spb * 3.8, bass_tone(root, spb * 3.8), 0.36 * fade)
        else:
            add(bt, spb * 0.95, bass_tone(root, spb * 0.95), 0.42 * fade)
        # 旋律：前奏/间奏/尾声只在小节首拍点缀，主歌/副歌走乐句
        pat = song["chorus_mel"] if kind == "chorus" else song["verse_mel"]
        deg = pat[gi % 16]
        if kind in ("intro", "interlude", "outro"):
            if beat_in_bar == 0 and deg >= 0:
                add(bt, spb * 1.9, tone(song["scale"][deg], spb * 1.9), 0.20 * fade)
        elif deg >= 0:
            add(bt, spb * 0.95, tone(song["scale"][deg], spb * 0.95),
                (0.24 if soft else 0.30) * fade)
            if kind == "chorus" and not soft:
                # 副歌半拍八度闪光
                add(bt + spb / 2, spb * 0.45,
                    tone(song["scale"][deg] * 2, spb * 0.45), 0.10 * fade)
    # 首尾防爆音淡入淡出
    fi = int(0.03 * SR)
    buf[:fi] *= np.linspace(0, 1, fi)
    peak = max(0.001, np.max(np.abs(buf)))
    return buf * (0.82 / peak), total


def write_ogg(samples, path):
    pcm = (np.clip(samples, -1, 1) * 32767).astype("<i2").tobytes()
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
        tmp = tf.name
    with wave.open(tmp, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm)
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", tmp,
                    "-c:a", "libvorbis", "-q:a", "4", path], check=True)
    os.unlink(tmp)


if __name__ == "__main__":
    os.makedirs(ROOT, exist_ok=True)
    for song in SONGS:
        for diff, base in DIFFS:
            samples, total = synth(song, base)
            path = os.path.join(ROOT, "rhythm_%s_%s.ogg" % (song["id"], diff))
            write_ogg(samples, path)
            print(path, "dur %.1fs (%.0f:%02.0f)" % (total, total // 60, total % 60),
                  "size %.2fMB" % (os.path.getsize(path) / 1e6))
