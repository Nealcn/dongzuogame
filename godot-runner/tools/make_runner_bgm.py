#!/usr/bin/env python3
"""程序生成跑酷 BGM（打磨升级）：16 小节 120BPM 分段编曲无缝循环。

段落：前奏 2 小节（鼓+贝斯）-> 主歌 6（+旋律）-> 副歌 6（+拍手/琶音/
八度闪光）-> 收尾 2（减层回前奏）-> 循环。C-G-Am-F 和弦进行，
kick 每拍、clap 2/4、hat 半拍，旋律五声音阶乐句。
输出 assets/audio/bgm_loop.ogg（22050Hz 单声道，libvorbis q4，Godot loop）。
"""
import os
import subprocess
import tempfile
import wave

import numpy as np

SR = 22050
BPM = 120
SPB = 60.0 / BPM
BARS = 16
ROOT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio")
BASS = [130.81, 196.00, 220.00, 174.61]          # C G Am F 根音
CHORDS = [[261.63, 329.63, 392.00], [246.94, 293.66, 392.00],
          [220.00, 261.63, 329.63], [174.61, 220.00, 261.63]]
SCALE = [523.25, 587.33, 659.25, 783.99, 880.00, 1046.50]
VERSE = [0, 2, 1, 2, 3, 2, 1, 0, 0, 2, 3, 4, 3, 2, 1, -1]
CHORUS = [4, 3, 2, 3, 5, 4, 3, 2, 4, 3, 2, 1, 2, 1, 0, -1]


def synth():
    total = BARS * 4 * SPB
    n = int(total * SR)
    buf = np.zeros(n, dtype=np.float64)

    def add(start, samples, vol):
        # 循环写入：尾音溢出绕回开头，保证无缝 loop
        i0 = int(start * SR)
        for off in (0, -n, n):
            s = i0 + off
            lo, hi = max(s, 0), min(s + len(samples), n)
            if hi > lo:
                buf[lo:hi] += vol * samples[lo - s:hi - s]

    def env(dur, attack, decay):
        t = np.arange(int(dur * SR)) / SR
        return t, np.minimum(1.0, t * attack) * np.exp(-t * decay)

    def kick():
        t = np.arange(int(0.28 * SR)) / SR
        f = 150.0 * np.exp(-t * 18) + 45.0
        return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9)

    def hat():
        t = np.arange(int(0.06 * SR)) / SR
        return np.sign(np.sin(2 * np.pi * 6800 * t)) * np.exp(-t * 60) * 0.5

    def clap():
        t = np.arange(int(0.18 * SR)) / SR
        v = np.zeros_like(t)
        for off in (0.0, 0.012, 0.024):
            m = t >= off
            v[m] += np.sin(2 * np.pi * 1700 * (t[m] - off)) * np.exp(-(t[m] - off) * 35)
        return v * 0.6

    def tone(freq, dur, decay=3.0):
        t, e = env(dur, 40, decay)
        return (np.sin(2 * np.pi * freq * t)
                + 0.3 * np.sin(4 * np.pi * freq * t)) * e

    def pad(freq, dur):
        t, e = env(dur, 3, 0.35)
        return (np.sin(2 * np.pi * freq * t)
                + 0.4 * np.sin(2 * np.pi * freq * 1.003 * t)) * e

    kick_s, hat_s, clap_s = kick(), hat(), clap()
    for bar in range(BARS):
        if bar < 2:
            section = "intro"
        elif bar < 8:
            section = "verse"
        elif bar < 14:
            section = "chorus"
        else:
            section = "outro"
        chord = CHORDS[bar % 4]
        root = BASS[bar % 4]
        bar_t = bar * 4 * SPB
        # 和声垫：主歌起每小节长音
        if section in ("verse", "chorus"):
            for f in chord:
                add(bar_t, pad(f, SPB * 3.9), 0.055)
        for beat in range(4):
            bt = bar_t + beat * SPB
            gi = bar * 4 + beat
            add(bt, kick_s, 0.8)
            add(bt + SPB / 2, hat_s, 0.15 if section == "chorus" else 0.10)
            if section == "chorus" and beat in (1, 3):
                add(bt, clap_s, 0.38)
            # 贝斯：副歌八分律动，其余每拍根音
            if section == "chorus":
                add(bt, tone(root, SPB * 0.48, 4.5), 0.38)
                add(bt + SPB / 2, tone(root * 1.5, SPB * 0.48, 4.5), 0.28)
            else:
                add(bt, tone(root, SPB * 0.95, 4.0), 0.40)
            # 琶音：副歌半拍和弦音上行
            if section == "chorus":
                add(bt + SPB / 2, tone(chord[beat % 3] * 2, SPB * 0.45, 5.0), 0.10)
            # 旋律乐句
            pat = CHORUS if section == "chorus" else VERSE
            deg = pat[gi % 16]
            if section in ("verse", "chorus") and deg >= 0:
                add(bt, tone(SCALE[deg], SPB * 0.95), 0.28)
                if section == "chorus":
                    add(bt + SPB / 2, tone(SCALE[deg] * 2, SPB * 0.4, 5.0), 0.08)
            elif section in ("intro", "outro") and beat == 0 and deg >= 0:
                add(bt, tone(SCALE[deg], SPB * 1.9, 1.8), 0.18)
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
    samples, total = synth()
    path = os.path.join(ROOT, "bgm_loop.ogg")
    write_ogg(samples, path)
    print(path, "dur %.1fs" % total, "size %.2fMB" % (os.path.getsize(path) / 1e6))
