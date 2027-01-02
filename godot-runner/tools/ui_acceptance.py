#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""UI 视觉验收截图集（OpenSpec improve-game-experience 2.5）。

用法（任意目录）：
    python godot-runner/tools/ui_acceptance.py
    python godot-runner/tools/ui_acceptance.py --only home_settings rhythm_fp_play
    python godot-runner/tools/ui_acceptance.py --godot <godot.exe> --out <dir>
    python godot-runner/tools/ui_acceptance.py --list

输出：默认 <repo>/style-ref/ui_acceptance/<size>/<name>.png
  base   = 1280x720（项目默认）
  narrow = 1024x768（4:3 窄窗）
  wide   = 1600x720（20:9 宽窗）
base 跑全部页面；narrow / wide 跑 KEY 关键页面（首页/设置/档案/律动/跑酷/验证页）。
每张图是 Godot 在真实游戏里用各场景的 --shot 机制截图，不是拼图/PS。
"""
import argparse
import os
import shutil
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PROJECT = os.path.join(ROOT, "godot-runner")
DEFAULT_OUT = os.path.join(ROOT, "style-ref", "ui_acceptance")

# name -> (scene, extra args)
PAGES = [
    ("home_home", "home.tscn", []),
    ("home_more", "home.tscn", ["--shot-page=more"]),
    ("home_settings", "home.tscn", ["--shot-page=settings"]),
    ("home_profiles", "home.tscn", ["--demo-profiles"]),
    ("home_achieve", "home.tscn", ["--shot-page=achieve"]),
    ("home_report", "home.tscn", ["--shot-page=report"]),
    ("rhythm_ready", "rhythm.tscn", ["--shot-frame=90"]),
    ("rhythm_fp_play", "rhythm.tscn", ["--demo-rhythm", "--fp", "--shot-frame=330"]),
    ("rhythm_leader_play", "rhythm.tscn", ["--demo-rhythm", "--leader", "--shot-frame=330"]),
    ("runner_entry", "runner3d.tscn", ["--shot-frame=60"]),
    ("runner_play", "runner3d.tscn", ["--demo", "--shot-frame=200"]),
    ("runner_pastoral", "runner3d.tscn", ["--record", "--theme=pastoral", "--shot-frame=160"]),
    ("runner_future", "runner3d.tscn", ["--record", "--theme=future", "--shot-frame=160"]),
    ("basketball_ready", "basketball.tscn", ["--shot-frame=90"]),
    ("basketball_play", "basketball.tscn", ["--autostart", "--shot-state=play", "--shot-frame=200"]),
    ("fruit_ready", "fruit_slice.tscn", ["--shot-frame=90"]),
    ("fruit_play", "fruit_slice.tscn", ["--autostart", "--shot-state=play", "--shot-frame=260"]),
    ("rhythm_fp_milestone", "rhythm.tscn", ["--demo-rhythm", "--fp", "--shot-frame=600"]),
    ("fruit_result", "fruit_slice.tscn", ["--autostart", "--shot-state=result", "--shot-frame=60"]),
    ("neon_fruit_play", "neon_fruit_demo.tscn", ["--demo", "--shot-frame=200"]),
    ("runner_settings", "runner3d.tscn", ["--open-settings", "--shot-frame=45"]),
    ("taichi_preview", "taichi_preview.tscn", ["--shot-frame=95"]),
    ("camera_check", "camera_check.tscn", ["--demo-check"]),
]
SIZES = {"base": None, "narrow": "1024x768", "wide": "1600x720"}
KEY = {"home_home", "home_settings", "home_profiles", "rhythm_ready",
       "rhythm_fp_play", "runner_play", "runner_future", "basketball_ready",
       "basketball_play", "fruit_play", "taichi_preview", "camera_check"}


def find_godot(cli: str) -> str:
    cands = [cli, os.environ.get("GODOT_BIN", ""), shutil.which("godot") or ""]
    cands += [
        os.path.join(ROOT, ".tools", "godot", "Godot_v4.3-stable_win64_console.exe"),
        os.path.join(ROOT, ".tools", "godot", "Godot_v4.3-stable_win64.exe"),
    ]
    for c in cands:
        if c and os.path.isfile(c):
            return c
    sys.exit("找不到 Godot 可执行文件：用 --godot <path> 或设置环境变量 GODOT_BIN")


def main() -> None:
    ap = argparse.ArgumentParser(description="UI 视觉验收截图集")
    ap.add_argument("--godot", default="", help="Godot 4.3 可执行文件")
    ap.add_argument("--out", default=DEFAULT_OUT, help="输出目录")
    ap.add_argument("--only", nargs="*", help="只跑指定名字（见 --list）")
    ap.add_argument("--sizes", nargs="*", choices=list(SIZES) + ["all"],
                    default=["base", "narrow", "wide"])
    ap.add_argument("--list", action="store_true", help="列出所有截图名")
    args = ap.parse_args()
    if args.list:
        for name, scene, extra in PAGES:
            print("%-22s %-18s %s" % (name, scene, " ".join(extra)))
        print("KEY(narrow/wide):", " ".join(sorted(KEY)))
        return

    godot = find_godot(args.godot)
    names = args.only or [n for n, _, _ in PAGES]
    unknown = [n for n in names if n not in {p[0] for p in PAGES}]
    if unknown:
        sys.exit("未知截图名: %s" % unknown)
    sizes = list(SIZES) if "all" in args.sizes else args.sizes
    done = 0
    for size in sizes:
        res = SIZES[size]
        outdir = os.path.join(args.out, size)
        os.makedirs(outdir, exist_ok=True)
        for name, scene, extra in PAGES:
            if name not in names:
                continue
            if size != "base" and name not in KEY:
                continue
            png = os.path.join(outdir, name + ".png")
            cmd = [godot, "--path", PROJECT]
            if res:
                cmd += ["--resolution", res]
            cmd += ["res://" + scene, "--", "--shot=" + png] + extra
            t0 = time.time()
            r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               timeout=180)
            out = r.stdout or b""
            ok = os.path.isfile(png) and os.path.getsize(png) > 1000
            bad = (b"SCRIPT ERROR" in out) or (b"Parse Error" in out)
            print(("OK   " if ok and not bad else "FAIL ") +
                  "%-6s %-20s %5.1fs  %s" % (size, name, time.time() - t0, png))
            if not ok or bad:
                sys.exit(1)
            done += 1
    print("UI acceptance shots: %d saved under %s" % (done, args.out))


if __name__ == "__main__":
    main()
