class_name UIKit
extends RefCounted
## 统一 UI 组件（OpenSpec improve-game-experience 2.2）：令牌来自 UIStyle，纯表现。
## 立即模式（_draw 自绘页）：draw_panel / draw_card / draw_button / draw_label /
##   draw_label_centered / draw_popup / draw_chip
## 节点模式（PanelContainer / Label 页）：stylebox / panel_style / make_label / style_label
## 不参与判定、计分、存档。

const TRANSPARENT := Color(0, 0, 0, 0)


static func stylebox(bg: Color, radius: int = UIStyle.RADIUS_M, border: Color = TRANSPARENT,
		width: int = 0, margin: int = 0, shadow: bool = false,
		bottom_border: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if width > 0:
		sb.set_border_width_all(width)
		sb.border_color = border
	if bottom_border > 0:
		sb.border_width_bottom = bottom_border
		sb.border_color = border
	if margin > 0:
		sb.set_content_margin_all(margin)
	if shadow:
		sb.shadow_color = UIStyle.SHADOW_COLOR
		sb.shadow_size = UIStyle.SHADOW_SIZE
		sb.shadow_offset = UIStyle.SHADOW_OFFSET
	return sb


## 节点模式：PanelContainer 用的面板样式（默认白卡 + 柔和投影）
static func panel_style(bg: Color, radius: int = UIStyle.RADIUS_XL,
		border: Color = TRANSPARENT, width: int = 0, margin: int = UIStyle.SP_L,
		shadow: bool = true, bottom_border: int = 0) -> StyleBoxFlat:
	return stylebox(bg, radius, border, width, margin, shadow, bottom_border)


static func draw_panel(canvas: CanvasItem, rect: Rect2, bg: Color,
		radius: int = UIStyle.RADIUS_M, border: Color = TRANSPARENT, width: int = 0,
		shadow: bool = false) -> void:
	canvas.draw_style_box(stylebox(bg, radius, border, width, 0, shadow), rect)


static func draw_card(canvas: CanvasItem, rect: Rect2, bg: Color = UIStyle.COLOR_CARD,
		radius: int = UIStyle.RADIUS_XL, border: Color = TRANSPARENT, width: int = 0) -> void:
	draw_panel(canvas, rect, bg, radius, border, width, true)


static func draw_label(canvas: CanvasItem, text: String, pos: Vector2, size: int,
		color: Color = UIStyle.COLOR_TEXT, font: Font = null) -> void:
	var f: Font = font if font != null else UIStyle.font_for(size)
	canvas.draw_string(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


static func draw_label_centered(canvas: CanvasItem, text: String, cx: float, y: float,
		size: int, color: Color = UIStyle.COLOR_TEXT, font: Font = null) -> void:
	var f: Font = font if font != null else UIStyle.font_for(size)
	var w: float = f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	canvas.draw_string(f, Vector2(cx - w / 2.0, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## 立即模式按钮：五态（default / hover / pressed / disabled / focus）
static func draw_button(canvas: CanvasItem, rect: Rect2, text: String,
		state: String = "default", size: int = UIStyle.SIZE_BODY, radius: int = -1,
		border_width: int = 0, font: Font = null) -> void:
	var st: Dictionary = UIStyle.button_colors(state)
	var rad: int = radius if radius >= 0 else int(rect.size.y * 0.5)
	var bw: int = maxi(border_width, 2 if state == "focus" else 0)
	draw_panel(canvas, rect, st["bg"], rad, st["border"], bw, false)
	draw_label_centered(canvas, text, rect.get_center().x, rect.get_center().y + size * 0.36,
		size, st["fg"], font)


## 立即模式弹窗：白色圆角卡片 + 居中标题（遮罩 / 正文由调用方补）
static func draw_popup(canvas: CanvasItem, rect: Rect2, title: String,
		title_color: Color = UIStyle.COLOR_TEXT, font: Font = null) -> void:
	draw_card(canvas, rect)
	draw_label_centered(canvas, title, rect.get_center().x,
		rect.position.y + UIStyle.SP_XXL + UIStyle.SIZE_TITLE, UIStyle.SIZE_TITLE,
		title_color, font)


## 立即模式胶囊标签
static func draw_chip(canvas: CanvasItem, rect: Rect2, text: String,
		bg: Color = UIStyle.COLOR_LINE, fg: Color = UIStyle.COLOR_TEXT,
		size: int = UIStyle.SIZE_CAPTION, font: Font = null) -> void:
	draw_panel(canvas, rect, bg, int(rect.size.y * 0.5))
	draw_label_centered(canvas, text, rect.get_center().x, rect.get_center().y + size * 0.36,
		size, fg, font)


## 节点模式：给 Label 套令牌字号 / 颜色 / 字体（可选描边）
static func style_label(label: Label, size: int, color: Color = UIStyle.COLOR_TEXT,
		align: int = HORIZONTAL_ALIGNMENT_CENTER, font: Font = null,
		outline: int = 0, outline_color: Color = TRANSPARENT) -> void:
	label.horizontal_alignment = align
	label.add_theme_font_override("font", font if font != null else UIStyle.font_for(size))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	if outline > 0:
		label.add_theme_color_override("font_outline_color", outline_color)
		label.add_theme_constant_override("outline_size", outline)


## 节点模式：新建套好令牌的 Label
static func make_label(text: String, size: int, color: Color = UIStyle.COLOR_TEXT,
		align: int = HORIZONTAL_ALIGNMENT_CENTER, font: Font = null,
		outline: int = 0, outline_color: Color = TRANSPARENT) -> Label:
	var l := Label.new()
	l.text = text
	style_label(l, size, color, align, font, outline, outline_color)
	return l
