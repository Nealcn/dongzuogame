extends Control
## 太极八段锦 概念演示页（首页入口锁定；OpenSpec improve-game-experience 5.5）。
## 美术方向：松石绿 / 米白 / 淡金、晨雾山峦、呼吸光环、大字短句、三段「起势—展开—收势」。
## 只做视觉预览，不含动作判定（模式尚未开放）。
## 用法：godot --path godot-runner res://taichi_preview.tscn -- --shot=/path/out.png [--shot-frame=90]

var shot_path := ""
var shot_frame := 60
var shot_frames := 0
var t := 0.0
var phase_t := 0.0

const PHASES := [
	["起势", "双脚站好 · 呼吸放缓"],
	["展开", "双臂展开 · 气行周身"],
	["收势", "缓缓收势 · 呼吸归元"],
]


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--shot-frame="):
			shot_frame = int(a.trim_prefix("--shot-frame="))
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	t += delta
	phase_t += delta
	queue_redraw()
	if shot_path != "":
		shot_frames += 1
		if shot_frames >= shot_frame:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(shot_path)
			print("SHOT saved ", shot_path)
			get_tree().quit()


func _font(size: int) -> Font:
	return UIStyle.font_for(size)


func _txt_center(text: String, cx: float, y: float, size: int, color: Color) -> void:
	var f := _font(size)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(f, Vector2(cx - w / 2.0, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _mountain(base_y: float, amp: float, color: Color, seed: int) -> void:
	# 晨雾山峦层：平滑起伏的低多边形山脊
	var pts := PackedVector2Array()
	pts.append(Vector2(0, size.y))
	var n := 9
	for i in range(n + 1):
		var x := size.x * float(i) / float(n)
		var h := amp * (0.55 + 0.45 * sin(float(i) * 0.9 + seed) * cos(float(i) * 0.37 + seed * 0.5))
		pts.append(Vector2(x, base_y - h))
	pts.append(Vector2(size.x, size.y))
	draw_colored_polygon(pts, color)


func _draw() -> void:
	var w := size.x
	var h := size.y
	var tc := Palettes.TAICHI
	# 米白晨雾天空（上浅下暖）
	draw_rect(Rect2(0, 0, w, h), tc["mist"])
	draw_rect(Rect2(0, h * 0.30, w, h * 0.70), tc["sun"])
	# 淡金日光
	var sun_p := Vector2(w * 0.74, h * 0.26)
	for i in 4:
		draw_circle(sun_p, 150.0 - i * 26.0, Color(tc["gold"], 0.10 + i * 0.06))
	# 三层晨雾山峦
	_mountain(h * 0.60, 150.0, Color(tc["sky"], 0.95), 0.4)
	_mountain(h * 0.69, 120.0, Color(tc["stone"], 0.95), 1.7)
	_mountain(h * 0.78, 95.0, Color(tc["bamboo"], 0.95), 3.1)
	# 水面 + 呼吸光环
	draw_rect(Rect2(0, h * 0.80, w, h * 0.20), Color(tc["water"], 0.95))
	for i in 5:
		var yy := h * 0.82 + i * 18.0
		draw_arc(Vector2(w * 0.5, yy + 200.0), 240.0 - i * 22.0, -PI * 0.82, -PI * 0.18, 36,
			Color(tc["mist"], 0.20), 3.0)
	# 呼吸光环：三层同心圆随呼吸缩放（呼应领舞/镜像，非判定）
	var pulse := 0.5 + 0.5 * sin(t * 1.2)
	var center := Vector2(w * 0.74, h * 0.52)
	for i in 3:
		var r := 90.0 + i * 46.0 + 10.0 * pulse
		draw_arc(center, r, 0, TAU, 64, Color(tc["turquoise"], 0.55 - i * 0.12), 6.0 - i)
		draw_arc(center, r + 8.0, 0, TAU, 64, Color(tc["mist"], 0.35), 2.0)
	draw_circle(center, 26.0 + 4.0 * pulse, Color(tc["sun"], 0.9))
	# 大字短句：三段式
	_txt_center("太极八段锦", w * 0.30, h * 0.30, 84, tc["ink"])
	_txt_center("晨雾山景 · 呼吸光环 · 新中式风格", w * 0.30, h * 0.38, UIStyle.SIZE_BODY, tc["teal_deep"])
	var phase := int(fmod(phase_t / 4.0, 3.0))
	for i in range(3):
		var col: Color = tc["turquoise"] if i == phase else Color(tc["ink"], 0.45)
		_txt_center(PHASES[i][0], w * (0.18 + i * 0.12), h * 0.56, UIStyle.SIZE_DISPLAY, col)
		var line_col: Color = tc["gold"] if i == phase else Color(tc["stone"], 0.7)
		draw_rect(Rect2(w * (0.18 + i * 0.12) - 36, h * 0.60, 72, 5), line_col)
	_txt_center("「 %s 」" % PHASES[phase][1], w * 0.30, h * 0.70, UIStyle.SIZE_TITLE, tc["ink"])
	_txt_center("入口锁定 · 设计预览页（动作判定尚未开放）", w * 0.5, h - 34, UIStyle.SIZE_SECONDARY, tc["ink"])
