#!/usr/bin/env python3
"""字体构建检查：扫描 UI 文案字符串 vs 子集字体 cmap，缺字报错；--fix 一键补子集。

用法:
    python3 tools/check_font.py            # 只检查，缺字退出码 1 并列清单
    python3 tools/check_font.py --fix      # 从完整源字体重新子集化（保留现有字形并补齐）
    python3 tools/check_font.py --fix --source /path/NotoSansCJK-Bold.ttc

扫描范围: 项目内 .gd/.tscn/.cfg 的字符串字面量（注释不算文案），
排除 addons/（第三方）、tools/（开发工具不进 UI）、.godot/。
动态文案（档案名、日期单位等）由 EXTRA_CHARS 兜底，一并纳入子集。
依赖: fonttools（pip install fonttools）。
"""
import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SUBSET = os.path.join(ROOT, "assets/fonts/NotoSansSC-Bold-subset.ttf")
EXCLUDE_DIRS = {".godot", "addons", "tools"}
SCAN_EXTS = (".gd", ".tscn", ".cfg")

# 运行时动态拼出的文案，源码字符串里扫不到，固定纳入子集
EXTRA_CHARS = (
    "孩子妈妈爸爸爷爷奶奶哥哥姐姐弟弟妹妹家人"  # 档案预设名
    "年月日时分秒周一二三四五六天"              # 日期/周报
    "0123456789"                                 # 数字（ASCII 已含，保险）
    "◀▶↑↓·—…★♥●%％"                          # 符号（源字体没有的会跳过并提示）
)

# 完整源字体候选（--fix 时按序查找，也可用 --source 指定）
SOURCE_CANDIDATES = [
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc",
    "/usr/share/fonts/truetype/noto/NotoSansCJK-Bold.ttc",
    os.path.expanduser("~/Library/Fonts/NotoSansCJK-Bold.ttc"),
    "C:/Windows/Fonts/NotoSansCJK-Bold.ttc",
]

STRING_RE = re.compile(
    r'"""(?:.|\n)*?"""'          # 三引号
    r"|'''(?:.|\n)*?'''"
    r'|"(?:\\.|[^"\\\n])*"'      # 双引号
    r"|'(?:\\.|[^'\\\n])*'"      # 单引号
)


def strip_comments(text: str) -> str:
    """去掉 GDScript # 注释（字符串内的 # 保留），避免注释里的字误报缺字。"""
    out = []
    for line in text.splitlines():
        buf, quote, i = [], None, 0
        while i < len(line):
            c = line[i]
            if quote:
                buf.append(c)
                if c == "\\" and i + 1 < len(line):
                    buf.append(line[i + 1])
                    i += 2
                    continue
                if c == quote:
                    quote = None
            elif c in "\"'":
                quote = c
                buf.append(c)
            elif c == "#":
                break
            else:
                buf.append(c)
            i += 1
        out.append("".join(buf))
    return "\n".join(out)


def scan_ui_chars() -> dict:
    """返回 {字符: [文件:行, ...]}，只含非 ASCII 字符。"""
    found = {}
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in EXCLUDE_DIRS]
        for fn in sorted(filenames):
            if not fn.endswith(SCAN_EXTS):
                continue
            path = os.path.join(dirpath, fn)
            rel = os.path.relpath(path, ROOT)
            with open(path, encoding="utf-8", errors="ignore") as f:
                text = f.read()
            if fn.endswith(".gd"):
                text = strip_comments(text)
            for m in STRING_RE.finditer(text):
                line_no = text.count("\n", 0, m.start()) + 1
                for ch in m.group(0):
                    if ord(ch) > 127:
                        locs = found.setdefault(ch, [])
                        loc = f"{rel}:{line_no}"
                        if loc not in locs and len(locs) < 5:
                            locs.append(loc)
    return found


def load_cmap(path: str) -> set:
    from fontTools.ttLib import TTFont
    return set(TTFont(path).getBestCmap().keys())


def find_source(explicit: str) -> str:
    if explicit:
        return explicit if os.path.exists(explicit) else ""
    for cand in SOURCE_CANDIDATES:
        if os.path.exists(cand):
            return cand
    return ""


def pick_sc_face(path: str):
    """TTC 里挑 Noto Sans CJK SC Bold 那一面；普通 TTF 直接返回。"""
    from fontTools.ttLib import TTFont, TTCollection
    if path.lower().endswith(".ttc"):
        coll = TTCollection(path)
        for font in coll.fonts:
            name = font["name"].getDebugName(4) or ""
            if "SC" in name and "Bold" in name:
                return font
        return coll.fonts[0]
    return TTFont(path)


def fix_subset(source: str, needed: set) -> None:
    from fontTools import subset
    font = pick_sc_face(source)
    src_cmap = set(font.getBestCmap().keys())
    keep = sorted(c for c in needed if c in src_cmap)
    skipped = sorted(chr(c) for c in needed if c not in src_cmap)
    if skipped:
        print(f"源字体也没有这些字，跳过（UI 里别用）: {''.join(skipped)}")
    opts = subset.Options()
    opts.name_IDs = ["*"]        # 保留字体名，Godot 导入不挑
    opts.notdef_outline = True
    sub = subset.Subsetter(options=opts)
    sub.populate(unicodes=keep)
    sub.subset(font)
    tmp = SUBSET + ".tmp"
    font.save(tmp)
    os.replace(tmp, SUBSET)
    print(f"子集已重建: {len(keep)} 字形 -> {os.path.relpath(SUBSET, ROOT)}"
          f" ({os.path.getsize(SUBSET) // 1024} KB)")


def main() -> int:
    ap = argparse.ArgumentParser(description="字体子集构建检查")
    ap.add_argument("--fix", action="store_true", help="缺字时从源字体补子集")
    ap.add_argument("--source", default="", help="完整源字体路径（TTC/TTF）")
    args = ap.parse_args()

    try:
        cmap = load_cmap(SUBSET)
    except ImportError:
        print("需要 fonttools: pip install fonttools", file=sys.stderr)
        return 2

    ui = scan_ui_chars()
    needed = {ord(c) for c in ui} | {ord(c) for c in EXTRA_CHARS} | set(range(32, 127))
    missing = {c: ui[c] for c in ui if ord(c) not in cmap}
    extra_missing = [c for c in EXTRA_CHARS if ord(c) not in cmap]

    print(f"子集现有 {len(cmap)} 字形；UI 文案非 ASCII 字 {len(ui)} 个")
    if missing:
        print(f"\n缺字 {len(missing)} 个（UI 里会变豆腐块）:")
        for ch in sorted(missing):
            print(f"  {ch} U+{ord(ch):04X}  {', '.join(missing[ch])}")
    if extra_missing:
        print(f"动态兜底字缺失: {''.join(extra_missing)}")
    if not missing and not extra_missing:
        print("字体检查通过：无缺字")
        return 0
    if not args.fix:
        print("\n修复: python3 tools/check_font.py --fix")
        return 1

    source = find_source(args.source)
    if not source:
        print("找不到完整源字体 NotoSansCJK-Bold，用 --source 指定路径", file=sys.stderr)
        return 2
    print(f"源字体: {source}")
    # 保留现有子集全部字形 + 文案所需，避免补字时丢掉旧字
    fix_subset(source, needed | cmap)
    cmap2 = load_cmap(SUBSET)
    still = [c for c in ui if ord(c) not in cmap2]
    if still:
        print(f"补后仍缺（源字体无此字）: {''.join(still)}", file=sys.stderr)
        return 1
    print("字体检查通过：已补齐")
    return 0


if __name__ == "__main__":
    sys.exit(main())
