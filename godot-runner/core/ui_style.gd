class_name UIStyle
extends RefCounted
## UI 设计系统（2026-12-31：字体/字号 + 间距/圆角/阴影/按钮五态/颜色令牌）。
## 字体两个字重：Bold（标题/数值/按钮）、Regular（正文/说明/提示）。
## 字号只用 5 档：DISPLAY / TITLE / BODY / SECONDARY / CAPTION，禁止再散写别的值。
## 颜色令牌引用 RunnerData.PALETTE（色板单一来源）；中性灰由色板自检豁免。
## 构建字体子集：tools/build_fonts.py；缺字检查：tools/check_font.py。

const FONT_BOLD_PATH := "res://assets/fonts/NotoSansSC-Bold-subset.ttf"
const FONT_REGULAR_PATH := "res://assets/fonts/NotoSansSC-Regular-subset.ttf"

const SIZE_DISPLAY := 44    # 页面主标题
const SIZE_TITLE := 32      # 卡片/区块标题
const SIZE_BODY := 24       # 正文、主要数值、按钮
const SIZE_SECONDARY := 18  # 次要说明
const SIZE_CAPTION := 14    # 注释/提示/最小字

## ---- 间距（4pt 网格）----
const SP_XS := 4
const SP_S := 8
const SP_M := 12
const SP_L := 16
const SP_XL := 24
const SP_XXL := 32

## ---- 圆角 ----
const RADIUS_S := 8
const RADIUS_M := 12
const RADIUS_L := 16
const RADIUS_XL := 24
const RADIUS_PILL := 999

## ---- 阴影（白卡柔和投影，与 v29 白卡一致）----
const SHADOW_SIZE := 6
const SHADOW_OFFSET := Vector2(0, 2)
const SHADOW_COLOR := Color(0, 0, 0, 0.06)

## ---- 颜色令牌 ----
## 中性灰（r=g=b）不占色板额度；有彩色一律取 RunnerData.PALETTE。
const COLOR_BG := Palettes.UI["bg"]
const COLOR_CARD := Color(1, 1, 1)
const COLOR_TEXT := Palettes.UI["ink"]
const COLOR_MUTED := Palettes.UI["muted"]
const COLOR_LINE := Palettes.UI["line"]
const COLOR_ACCENT := Palettes.UI["accent"]
const COLOR_ACCENT_SOFT := Palettes.UI["blue"]
const COLOR_ON_ACCENT := Color(1, 1, 1)
const COLOR_SUCCESS := Palettes.UI["green"]
const COLOR_DANGER := Palettes.UI["cover_fruit"]
const COLOR_WARNING := Palettes.UI["orange"]

## ---- 按钮五态（默认 / 悬停 / 按下 / 禁用 / 聚焦）----
const BUTTON_STATES := {
	"default": {"bg": Palettes.UI["accent"], "fg": Color(1, 1, 1),
		"border": Color(0, 0, 0, 0)},
	"hover": {"bg": Palettes.UI["blue"], "fg": Color(1, 1, 1),
		"border": Color(0, 0, 0, 0)},
	"pressed": {"bg": Palettes.UI["cyan"], "fg": Color(1, 1, 1),
		"border": Color(0, 0, 0, 0)},
	"disabled": {"bg": Color(0.80, 0.80, 0.80), "fg": Color(0.52, 0.52, 0.52),
		"border": Color(0, 0, 0, 0)},
	"focus": {"bg": Palettes.UI["accent"], "fg": Color(1, 1, 1),
		"border": Palettes.UI["yellow"]},
}

static var _font_bold: Font = null
static var _font_regular: Font = null


## 字号标尺 -> 选字重：小字（<= SECONDARY）用 Regular，大字用 Bold
static func weight_for(size: int) -> String:
	return "regular" if size <= SIZE_SECONDARY else "bold"


static func font_bold() -> Font:
	if _font_bold != null:
		return _font_bold
	var f: FontFile = load(FONT_BOLD_PATH)
	if f != null:
		_font_bold = f
	else:
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Noto Sans CJK SC", "Microsoft YaHei", "sans-serif"])
		sys.font_weight = 700
		_font_bold = sys
	return _font_bold


static func font_regular() -> Font:
	if _font_regular != null:
		return _font_regular
	var f: FontFile = load(FONT_REGULAR_PATH)
	if f != null:
		_font_regular = f
	else:
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Noto Sans CJK SC", "Microsoft YaHei", "sans-serif"])
		sys.font_weight = 400
		_font_regular = sys
	return _font_regular


## 字号 -> 字体（与 home 的 _font_for 同规则：>= TITLE 用 Bold，其余 Regular）
static func font_for(size: int) -> Font:
	return font_bold() if size >= SIZE_TITLE else font_regular()


## 按钮五态取色：{bg, fg, border}
static func button_colors(state: String) -> Dictionary:
	return BUTTON_STATES.get(state, BUTTON_STATES["default"])

## ---- 安全区（HUD 距屏幕边缘 >= SAFE_MARGIN；基准 1280x720，随窗口高度缩放）----
const SAFE_MARGIN := 24

## ---- 状态反馈（Perfect / Good / Miss 飘字 + 暂停；四游戏统一）----
const FEEDBACK_PERFECT := Palettes.UI["yellow"]
const FEEDBACK_GOOD := Palettes.UI["green"]
const FEEDBACK_MISS := Palettes.UI["blue"]
const FEEDBACK_POPUP_DURATION := 0.95
const FEEDBACK_POPUP_SCALE_FROM := 1.35
const FEEDBACK_POPUP_SCALE_TIME := 0.30
const FEEDBACK_SMALL_POPUP_DURATION := 0.8
const FEEDBACK_POP_SCALE := 1.14
const FEEDBACK_POP_TIME := 0.28
const PAUSE_TITLE := "暂停"


static func safe_margin(viewport_h: float) -> float:
	return SAFE_MARGIN * clampf(viewport_h / 720.0, 0.6, 1.6)


static func safe_rect(viewport: Vector2) -> Rect2:
	var m := safe_margin(viewport.y)
	return Rect2(m, m, viewport.x - m * 2.0, viewport.y - m * 2.0)


static func feedback_color(result: String) -> Color:
	match result:
		"perfect":
			return FEEDBACK_PERFECT
		"good":
			return FEEDBACK_GOOD
	return FEEDBACK_MISS
