class_name UIStyle
extends RefCounted
## UI 设计系统最小集（2026-12-31）：字体 + 字号标尺。
## 字体两个字重：Bold（标题/数值/按钮）、Regular（正文/说明/提示）。
## 字号只用 5 档：DISPLAY / TITLE / BODY / SECONDARY / CAPTION，禁止再散写别的值。
## 构建字体子集：tools/build_fonts.py；缺字检查：tools/check_font.py。

const FONT_BOLD_PATH := "res://assets/fonts/NotoSansSC-Bold-subset.ttf"
const FONT_REGULAR_PATH := "res://assets/fonts/NotoSansSC-Regular-subset.ttf"

const SIZE_DISPLAY := 44    # 页面主标题
const SIZE_TITLE := 32      # 卡片/区块标题
const SIZE_BODY := 24       # 正文、主要数值、按钮
const SIZE_SECONDARY := 18  # 次要说明
const SIZE_CAPTION := 14    # 注释/提示/最小字

## 字号标尺 -> 选字重：小字（<= SECONDARY）用 Regular，大字用 Bold
static func weight_for(size: int) -> String:
	return "regular" if size <= SIZE_SECONDARY else "bold"
