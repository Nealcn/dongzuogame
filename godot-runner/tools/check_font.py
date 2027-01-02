#!/usr/bin/env python3
"""字体构建检查：扫描 UI 文案字符串 vs Regular/Bold 子集字体 cmap，缺字报错。

用法:
    python3 tools/check_font.py            # 只检查，缺字退出码 1 并列清单
    python3 tools/check_font.py --fix      # 重建 Regular + Bold 子集（tools/build_fonts.py）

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
FONT_DIR = os.path.join(ROOT, "assets", "fonts")
SUBSETS = {
    "Bold": os.path.join(FONT_DIR, "NotoSansSC-Bold-subset.ttf"),
    "Regular": os.path.join(FONT_DIR, "NotoSansSC-Regular-subset.ttf"),
}
EXCLUDE_DIRS = {".godot", "addons", "tools"}
SCAN_EXTS = (".gd", ".tscn", ".cfg")

# 运行时动态拼出的文案，源码字符串里扫不到，固定纳入子集
EXTRA_CHARS = (
    "孩子妈妈爸爸爷爷奶奶哥哥姐姐弟弟妹妹家人"  # 档案预设名
    "年月日时分秒周一二三四五六天"              # 日期/周报
    "0123456789"                                 # 数字（ASCII 已含，保险）
    "◀▶↑↓·—…★♥●%％"                          # 符号（源字体没有的会跳过并提示）
)

# 完整源字体候选（--fix 时按序查找，也可用 --source 指定；可变字体两个字重同源）
SOURCE_CANDIDATES = [
    "C:/Windows/Fonts/NotoSansSC-VF.ttf",
    os.path.expanduser("~/Library/Fonts/NotoSansSC-VF.ttf"),
    "/usr/share/fonts/opentype/noto/NotoSansSC-VF.ttf",
    "/usr/share/fonts/truetype/noto/NotoSansSC-VF.ttf",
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
            if fn == "ink_fruit_demo.gd":
                continue  # 水墨 Demo 自带衬线子集字体，不用主字体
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


def main() -> int:
    ap = argparse.ArgumentParser(description="字体子集构建检查（Regular + Bold）")
    ap.add_argument("--fix", action="store_true", help="重建 Regular + Bold 子集")
    ap.add_argument("--source", default="", help="Noto Sans SC 可变字体路径")
    args = ap.parse_args()

    try:
        import fontTools  # noqa: F401
    except ImportError:
        print("需要 fonttools: pip install fonttools", file=sys.stderr)
        return 2

    ui = scan_ui_chars()
    needed = {ord(c) for c in ui} | {ord(c) for c in EXTRA_CHARS} | set(range(32, 127))

    any_missing = False
    for name, path in SUBSETS.items():
        if not os.path.exists(path):
            print(f"[{name}] 子集字体不存在: {os.path.relpath(path, ROOT)}")
            any_missing = True
            continue
        cmap = load_cmap(path)
        missing = {c: ui[c] for c in ui if ord(c) not in cmap}
        extra_missing = [c for c in EXTRA_CHARS if ord(c) not in cmap]
        print(f"[{name}] 子集 {len(cmap)} 字形；UI 非 ASCII 字 {len(ui)} 个")
        if missing:
            any_missing = True
            print(f"  缺字 {len(missing)} 个（UI 里会变豆腐块）:")
            for ch in sorted(missing):
                print(f"    {ch} U+{ord(ch):04X}  {', '.join(missing[ch])}")
        if extra_missing:
            any_missing = True
            print(f"  动态兜底字缺失: {''.join(extra_missing)}")
    if not any_missing:
        print("字体检查通过：Regular/Bold 均无缺字")
        return 0
    if not args.fix:
        print("\n修复: python3 tools/build_fonts.py")
        return 1
    source = find_source(args.source)
    if not source:
        print("找不到 Noto Sans SC 可变字体（NotoSansSC-VF.ttf），用 --source 指定", file=sys.stderr)
        return 2
    print(f"源字体: {source}")
    import build_fonts
    build_fonts.build(source, needed)
    return 0


if __name__ == "__main__":
    sys.exit(main())
