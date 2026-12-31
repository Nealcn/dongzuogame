#!/usr/bin/env python3
"""构建 UI 字体子集：Regular + Bold 两个字重（同源 Noto Sans SC 可变字体）。

用法:
    python3 tools/build_fonts.py                 # 自动找源字体（NotoSansSC-VF.ttf）
    python3 tools/build_fonts.py --source /path/NotoSansSC-VF.ttf

做三件事:
  1. 从可变字体实例化 wght=400（Regular）与 wght=700（Bold）。
  2. 按当前 UI 文案字符集（tools/check_font.py 同款扫描）做子集，保留现有子集全部字形。
  3. 写入 assets/fonts/NotoSansSC-Regular-subset.ttf / NotoSansSC-Bold-subset.ttf。

依赖: fonttools（pip install fonttools）。
设计系统见 core/ui_style.gd：正文/说明用 Regular，标题/数值用 Bold。
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_font as cf

from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools import subset

FONT_DIR = os.path.join(cf.ROOT, "assets", "fonts")
TARGETS = [("Regular", 400), ("Bold", 700)]

# 源字体候选：可变字体优先（两个字重从同一文件实例化）
VF_CANDIDATES = [
    "C:/Windows/Fonts/NotoSansSC-VF.ttf",
    os.path.expanduser("~/Library/Fonts/NotoSansSC-VF.ttf"),
    "/usr/share/fonts/opentype/noto/NotoSansSC-VF.ttf",
    "/usr/share/fonts/truetype/noto/NotoSansSC-VF.ttf",
]


def subset_path(weight_name: str) -> str:
    return os.path.join(FONT_DIR, "NotoSansSC-%s-subset.ttf" % weight_name)


def find_vf(explicit: str) -> str:
    if explicit:
        return explicit if os.path.exists(explicit) else ""
    for cand in VF_CANDIDATES:
        if os.path.exists(cand):
            return cand
    return ""


def needed_chars() -> set:
    """UI 文案字符 + 兜底字符 + ASCII；并保留现有两个字重子集已有字形。"""
    ui = cf.scan_ui_chars()
    needed = {ord(c) for c in ui} | {ord(c) for c in cf.EXTRA_CHARS} | set(range(32, 127))
    for _name, _wght in TARGETS:
        path = subset_path(_name)
        if os.path.exists(path):
            needed |= cf.load_cmap(path)
    return needed


def build(vf_path: str, needed: set) -> int:
    base = TTFont(vf_path)
    base_cmap = set(base.getBestCmap().keys())
    keep = sorted(c for c in needed if c in base_cmap)
    skipped = sorted(chr(c) for c in needed if c not in base_cmap)
    if skipped:
        print("源字体没有这些字，跳过（UI 里别用）: %s" % "".join(skipped))
    for weight_name, wght in TARGETS:
        font = instantiateVariableFont(TTFont(vf_path), {"wght": wght})
        opts = subset.Options()
        opts.name_IDs = ["*"]
        opts.notdef_outline = True
        sub = subset.Subsetter(options=opts)
        sub.populate(unicodes=keep)
        sub.subset(font)
        out = subset_path(weight_name)
        tmp = out + ".tmp"
        font.save(tmp)
        os.replace(tmp, out)
        print("子集已生成: %s (%d 字形, %d KB)" % (
            os.path.relpath(out, cf.ROOT), len(keep), os.path.getsize(out) // 1024))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description="构建 Regular/Bold 字体子集")
    ap.add_argument("--source", default="", help="Noto Sans SC 可变字体路径")
    args = ap.parse_args()
    vf = find_vf(args.source)
    if not vf:
        print("找不到 Noto Sans SC 可变字体（NotoSansSC-VF.ttf），用 --source 指定", file=sys.stderr)
        return 2
    print("源字体: %s" % vf)
    return build(vf, needed_chars())


if __name__ == "__main__":
    sys.exit(main())
