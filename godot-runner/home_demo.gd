extends Control
## 通用首页设计样张（只做截图对比，不接逻辑）
## 用法: --variant=A|B|C --shot=/path/out.png
## A 极简卡片式 / B 侧边导航式 / C 电视大屏式；中性白/浅灰风格

var variant := "A"
var shot_path := ""
var font: Font

const BG := Color(0.949, 0.953, 0.961)        # #F2F3F5
const CARD := Color.WHITE
const INK := Color(0.133, 0.149, 0.169)       # #22262B
const MUTED := Color(0.478, 0.51, 0.557)      # #7A828E
const LINE := Color(0.878, 0.89, 0.902)       # #E0E3E6
const ACCENT := Color(0.357, 0.486, 0.6)      # #5B7C99 中性蓝灰
const SIDEBAR := Color(0.91, 0.918, 0.929)    # #E8EAED

# name, desc, best, cover color, locked, motif id
const GAMES := [
	["体感跑酷", "全身动作躲避障碍\n跳跃下蹲左右摘星", "最佳成绩 2548", Color(0.42, 0.62, 0.55), false, 0],
	["音乐律动跟练", "踩点踏步跟拍节奏\n四方位手部触碰", "最佳成绩 2714", Color(0.45, 0.47, 0.65), false, 1],
	["篮球运球", "左右手运球与变向\n球感和协调训练", "敬请期待", Color(0.72, 0.5, 0.38), true, 2],
	["太极八段锦", "慢动作跟练修身养性\n适合全家一起练", "敬请期待", Color(0.52, 0.6, 0.52), true, 3],
]
const STATS := [["今日运动", "25 分钟"], ["消耗热量", "186 千卡"], ["连续运动", "7 天"]]

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--variant="):
			variant = a.trim_prefix("--variant=").to_upper()
		elif a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
	font = load("res://assets/fonts/NotoSansSC-Bold-subset.ttf")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if shot_path != "":
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot_path)
		get_tree().quit()

func _sb(c: Color, r: int = 16, border: Color = Color.TRANSPARENT, bw: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.corner_radius_top_left = r
	s.corner_radius_top_right = r
	s.corner_radius_bottom_left = r
	s.corner_radius_bottom_right = r
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	s.shadow_color = Color(0, 0, 0, 0.06)
	s.shadow_size = 6
	s.shadow_offset = Vector2(0, 2)
	return s

func _rect(r: Rect2, c: Color, rad: int = 16, border: Color = Color.TRANSPARENT, bw: int = 0) -> void:
	draw_style_box(_sb(c, rad, border, bw), r)

func _txt(t: String, p: Vector2, size: int, c: Color = INK, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw_string(font, p, t, align, w, size, c)

func _txt_c(t: String, cx: float, y: float, size: int, c: Color = INK) -> void:
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_txt(t, Vector2(cx - w / 2.0, y), size, c)

func _avatar(center: Vector2, r: float) -> void:
	draw_circle(center, r, ACCENT)
	_txt_c("N", center.x, center.y + r * 0.38, int(r * 1.05), Color.WHITE)

func _motif(id: int, r: Rect2, locked: bool) -> void:
	var a := 0.35 if locked else 0.85
	var w := Color(1, 1, 1, a)
	var c := r.get_center()
	match id:
		0: # 跑酷: 三道前进箭头
			for i in 3:
				var x := c.x - 44.0 + i * 44.0
				var pts := PackedVector2Array([Vector2(x - 14, c.y - 26), Vector2(x + 16, c.y), Vector2(x - 14, c.y + 26), Vector2(x - 2, c.y)])
				draw_colored_polygon(pts, Color(1, 1, 1, a - i * 0.18))
		1: # 律动: 节奏柱
			var hs := [34.0, 58.0, 44.0, 66.0, 38.0]
			for i in 5:
				var x := c.x - 56.0 + i * 28.0
				draw_rect(Rect2(x - 7, c.y - hs[i] / 2.0, 14, hs[i]), w)
		2: # 篮球: 圆 + 纬线
			draw_arc(c, 34, 0, TAU, 48, w, 4.0)
			draw_line(c + Vector2(-34, 0), c + Vector2(34, 0), w, 3.0)
			draw_line(c + Vector2(0, -34), c + Vector2(0, 34), w, 3.0)
			draw_arc(c + Vector2(-52, 0), 40, -0.9, 0.9, 24, w, 3.0)
			draw_arc(c + Vector2(52, 0), 40, PI - 0.9, PI + 0.9, 24, w, 3.0)
		3: # 太极: 双鱼简形
			draw_arc(c, 34, 0, TAU, 48, w, 4.0)
			draw_circle(c + Vector2(0, -17), 17, w)
			draw_circle(c + Vector2(0, 17), 17, Color(1, 1, 1, a * 0.35))
			draw_circle(c + Vector2(0, -17), 5, Color(0.52, 0.6, 0.52, a))
			draw_circle(c + Vector2(0, 17), 5, w)

func _game_card(r: Rect2, g: Array, focus: bool = false, big: bool = false) -> void:
	var locked: bool = g[4]
	_rect(r, CARD, 18, ACCENT if focus else LINE, 3 if focus else 1)
	var cover := Rect2(r.position + Vector2(14, 14), Vector2(r.size.x - 28, r.size.y * (0.42 if big else 0.38)))
	var cc: Color = g[3]
	if locked:
		cc = cc.lerp(Color(0.75, 0.76, 0.78), 0.55)
	_rect(cover, cc, 12)
	_motif(g[5], cover, locked)
	if locked:
		var tag := Rect2(cover.position + Vector2(10, 10), Vector2(64, 28))
		_rect(tag, Color(0, 0, 0, 0.35), 14)
		_txt_c("锁定", tag.get_center().x, tag.get_center().y + 6, 16, Color.WHITE)
	var x := r.position.x + 20
	var y := cover.end.y + (44 if big else 38)
	_txt(g[0], Vector2(x, y), 30 if big else 25, MUTED if locked else INK)
	var lines: PackedStringArray = String(g[1]).split("\n")
	if r.size.y < 260:
		lines = PackedStringArray([lines[0]])
	for i in lines.size():
		_txt(lines[i], Vector2(x, y + 30 + i * 24), 17, MUTED)
	_txt(g[2], Vector2(x, r.end.y - 20), 18, MUTED if locked else ACCENT)

func _stats_row(x: float, y: float, gap: float, size: int = 20) -> void:
	for i in STATS.size():
		var sx := x + i * gap
		_txt(STATS[i][0], Vector2(sx, y), 16, MUTED)
		_txt(STATS[i][1], Vector2(sx, y + 30), size, INK)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	match variant:
		"B":
			_draw_b()
		"C":
			_draw_c()
		_:
			_draw_a()

func _draw_a() -> void:
	# 顶部账号栏
	_rect(Rect2(40, 32, 1200, 104), CARD, 18, LINE, 1)
	_avatar(Vector2(104, 84), 34)
	_txt("Neal", Vector2(156, 80), 30)
	_txt("等级 Lv.12", Vector2(156, 112), 18, MUTED)
	_stats_row(640, 66, 200)
	# 游戏大卡片
	_txt("选择游戏", Vector2(44, 196), 28)
	var cw := 288.0
	for i in 4:
		_game_card(Rect2(40 + i * (cw + 16), 216, cw, 340), GAMES[i], i == 0)
	# 底部入口
	var items := ["成就", "周报", "设置"]
	for i in 3:
		var r := Rect2(40 + i * 216, 592, 200, 72)
		_rect(r, CARD, 16, LINE, 1)
		_txt_c(items[i], r.get_center().x, r.get_center().y + 9, 24)
	_txt("方向键选择 · 回车确认", Vector2(980, 640), 18, MUTED)

func _draw_b() -> void:
	# 左侧导航
	draw_rect(Rect2(0, 0, 248, 720), SIDEBAR)
	_avatar(Vector2(56, 64), 28)
	_txt("Neal", Vector2(98, 60), 26)
	_txt("等级 Lv.12", Vector2(98, 88), 16, MUTED)
	var nav := ["首页", "游戏", "成就", "周报", "设置"]
	for i in nav.size():
		var r := Rect2(20, 140 + i * 64, 208, 52)
		if i == 0:
			_rect(r, CARD, 12)
			draw_rect(Rect2(20, 152 + i * 64, 5, 28), ACCENT)
		_txt(nav[i], Vector2(52, 140 + i * 64 + 35), 22, INK if i == 0 else MUTED)
	_txt("今日运动 25 分钟", Vector2(28, 660), 17, MUTED)
	_txt("消耗 186 千卡 · 连续 7 天", Vector2(28, 688), 17, MUTED)
	# 主区
	_txt("下午好，Neal", Vector2(292, 76), 34)
	_txt("今天想练点什么？", Vector2(292, 112), 19, MUTED)
	_rect(Rect2(292, 132, 948, 92), CARD, 16, LINE, 1)
	_stats_row(332, 162, 300, 24)
	var cw := 466.0
	for i in 4:
		var col := i % 2
		var row := i / 2
		_game_card(Rect2(292 + col * (cw + 16), 248 + row * 224, cw, 208), GAMES[i], i == 0)

func _draw_c() -> void:
	# 电视大屏: 大标题 + 大图标横向 + 底部大字数据
	_txt("体感健身", Vector2(56, 92), 52)
	_txt("选择游戏开始运动", Vector2(58, 132), 22, MUTED)
	var pill := Rect2(928, 40, 296, 72)
	_rect(pill, CARD, 36, LINE, 1)
	_avatar(Vector2(972, 76), 26)
	_txt("Neal · Lv.12", Vector2(1012, 86), 24)
	var cw := 288.0
	for i in 4:
		_game_card(Rect2(40 + i * (cw + 16), 176, cw, 380), GAMES[i], i == 0, true)
	_rect(Rect2(40, 592, 1200, 88), CARD, 18, LINE, 1)
	_stats_row(84, 622, 320, 26)
	_txt("成就 · 周报 · 设置", Vector2(1000, 650), 22, MUTED)
