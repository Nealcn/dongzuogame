extends Control
## 霓虹切水果 Demo：复刻 WarmingFUN 双光剑版式（独立场景，不影响现版本）。
## 启动 --neon-fruit；鼠标挥切（左半蓝剑/右半粉剑），Q/E 切左/右，S 蹲，W 跳，Esc 返回。
## --demo 自动演示；--shot=path --shot-frame=N 截图。

const BLUE := Color(0.25, 0.85, 1.0)
const PINK := Color(1.0, 0.25, 0.85)
const YEL := Color(1.0, 0.85, 0.1)
var font: Font
var rng := RandomNumberGenerator.new()
var t := 0.0
var score := 0
var combo := 0
var fruits_cut := 0
var kcal := 0
var level := 3
var speed_mul := 1.5
var state := "play"
var demo := false
var shot_path := ""
var shot_frame := 240
var shot_frames := 0
var items: Array = []  # {kind:fruit/wall/hurdle, lane:-1/1, z:0..1, ftype, gold, done}
var halves: Array = []
var particles: Array = []
var popups: Array = []
var trail_l: Array = []
var trail_r: Array = []
var spawn_t := 0.5
var prompt := "SLICE FAST!"
var prompt_icon := "slice"
var banner := ""
var banner_t := 0.0
var duck_t := 0.0
var jump_t := 0.0
var cam_y := 0.0
var saber_l := Vector2(180, 620)
var saber_r := Vector2(1100, 620)
var saber_l_prev := saber_l
var saber_r_prev := saber_r
var demo_phase := 0.0
const FTYPES := [
	[Color(0.2, 0.75, 0.25), Color(0.95, 0.2, 0.3)],   # 西瓜
	[Color(0.95, 0.5, 0.1), Color(1.0, 0.65, 0.2)],    # 橙
	[Color(0.9, 0.15, 0.2), Color(1.0, 0.4, 0.4)],     # 苹果
	[Color(0.6, 0.2, 0.9), Color(0.8, 0.5, 1.0)],      # 葡萄
]

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--demo" or a == "--neon-fruit-demo":
			demo = true
		elif a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--shot-frame="):
			shot_frame = int(a.trim_prefix("--shot-frame="))
	font = load("res://assets/fonts/NotoSansSC-Bold-subset.ttf")
	if font == null:
		font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_FULL_RECT)
	rng.seed = 20270102
	banner = "LEVEL 3: 1.5X SPEED"
	banner_t = 2.2

func _proj(lane_x: float, z: float, y_off: float = 0.0) -> Vector2:
	# z 0=远 1=近；透视投影
	var s := pow(z, 1.7)
	var x := 640.0 + lane_x * (40.0 + 460.0 * s)
	var y := 305.0 + 330.0 * s + y_off * (0.2 + s) + cam_y
	return Vector2(x, y)

func _spawn() -> void:
	var r := rng.randf()
	if r < 0.18:
		items.append({"kind": "wall", "lane": 0.0, "z": 0.0, "done": false})
		prompt = "DUCK!"; prompt_icon = "duck"
	elif r < 0.34:
		items.append({"kind": "hurdle", "lane": 0.0, "z": 0.0, "done": false})
		prompt = "JUMP!"; prompt_icon = "jump"
	else:
		var lane := -1.0 if rng.randf() < 0.5 else 1.0
		var gold := rng.randf() < 0.12
		items.append({"kind": "fruit", "lane": lane, "z": 0.0, "ftype": rng.randi_range(0, 3), "gold": gold, "done": false, "spin": rng.randf_range(-2, 2)})
		prompt = "BOTH SABERS!" if rng.randf() < 0.3 else "SLICE FAST!"
		prompt_icon = "slice"
		if gold:
			banner = "BONUS! 金色水果双倍分！"; banner_t = 1.6

func _slice(item: Dictionary) -> void:
	item.done = true
	combo += 1
	fruits_cut += 1
	var perfect: bool = item.z > 0.82
	var pts := (300 if perfect else 150) * (2 if item.gold else 1)
	score += pts
	kcal = fruits_cut / 6
	var p := _proj(item.lane, item.z, -90)
	popups.append({"pos": p + Vector2(60, -60), "text": "PERFECT!" if perfect else "GREAT!", "t": 0.0, "color": BLUE if item.lane < 0 else PINK})
	for side in [-1.0, 1.0]:
		halves.append({"pos": p, "vel": Vector2(side * 260, -160), "ftype": item.ftype, "gold": item.gold, "side": side, "rot": 0.0, "t": 0.0, "r": 34.0 + 36.0 * item.z})
	for i in 22:
		particles.append({"pos": p, "vel": Vector2(rng.randf_range(-320, 320), rng.randf_range(-320, 120)), "t": 0.0, "color": Color(1, 0.85, 0.2) if item.gold else FTYPES[item.ftype][1]})

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_Q: _try_slice(-1.0)
			KEY_E: _try_slice(1.0)
			KEY_S, KEY_DOWN: duck_t = 0.55
			KEY_W, KEY_UP, KEY_SPACE: jump_t = 0.55
			KEY_ESCAPE:
				if not demo and ResourceLoader.exists("res://home.tscn"):
					get_tree().change_scene_to_file("res://home.tscn")
				else:
					get_tree().quit()

func _try_slice(lane: float) -> void:
	var best: Dictionary = {}
	for it in items:
		if it.kind == "fruit" and not it.done and signf(it.lane) == lane and it.z > 0.62:
			if best.is_empty() or it.z > best.z:
				best = it
	if not best.is_empty():
		_slice(best)

func _process(delta: float) -> void:
	t += delta
	banner_t = maxf(0.0, banner_t - delta)
	duck_t = maxf(0.0, duck_t - delta)
	jump_t = maxf(0.0, jump_t - delta)
	cam_y = (55.0 if duck_t > 0 else 0.0) - (70.0 * sin(PI * clampf(jump_t / 0.55, 0, 1)) if jump_t > 0 else 0.0)
	saber_l_prev = saber_l; saber_r_prev = saber_r
	if demo:
		_demo(delta)
	else:
		var m := get_global_mouse_position()
		if m.x < 640:
			saber_l = m
		else:
			saber_r = m
		# 鼠标挥切：剑尖近水果且速度够
		for it in items:
			if it.kind == "fruit" and not it.done and it.z > 0.62:
				var p := _proj(it.lane, it.z, -90)
				var saber := saber_l if it.lane < 0 else saber_r
				var prev := saber_l_prev if it.lane < 0 else saber_r_prev
				if saber.distance_to(p) < 110 and saber.distance_to(prev) / maxf(delta, 0.001) > 500:
					_slice(it)
	trail_l.append({"pos": saber_l, "t": t})
	trail_r.append({"pos": saber_r, "t": t})
	while trail_l.size() > 0 and t - trail_l[0].t > 0.22: trail_l.pop_front()
	while trail_r.size() > 0 and t - trail_r[0].t > 0.22: trail_r.pop_front()
	spawn_t -= delta
	if spawn_t <= 0:
		_spawn()
		spawn_t = rng.randf_range(0.75, 1.15) / speed_mul * 1.5
	for it in items:
		it.z += delta * 0.34 * speed_mul
		if not it.done and it.z >= 1.02:
			it.done = true
			if it.kind == "fruit":
				combo = 0
				popups.append({"pos": Vector2(640, 360), "text": "MISS", "t": 0.0, "color": Color(1, 0.3, 0.3)})
			elif it.kind == "wall" and duck_t <= 0:
				combo = 0
			elif it.kind == "hurdle" and jump_t <= 0:
				combo = 0
	items = items.filter(func(it): return it.z < 1.25)
	for h in halves:
		h.t += delta; h.vel.y += 900 * delta; h.pos += h.vel * delta; h.rot += delta * 4 * h.side
	halves = halves.filter(func(h): return h.t < 0.9)
	for p in particles:
		p.t += delta; p.vel.y += 700 * delta; p.pos += p.vel * delta
	particles = particles.filter(func(p): return p.t < 0.7)
	for p in popups:
		p.t += delta; p.pos.y -= 40 * delta
	popups = popups.filter(func(p): return p.t < 0.9)
	queue_redraw()
	if shot_path != "":
		shot_frames += 1
		if shot_frames >= shot_frame:
			var img := get_viewport().get_texture().get_image()
			img.save_png(shot_path)
			get_tree().quit()

func _demo(delta: float) -> void:
	demo_phase += delta
	# 双剑待机摆动 + 找最近水果挥切
	saber_l = Vector2(300 + 70 * sin(t * 2.1), 430 + 50 * cos(t * 1.7))
	saber_r = Vector2(980 + 70 * cos(t * 1.9), 430 + 50 * sin(t * 2.3))
	for it in items:
		if it.done: continue
		if it.kind == "fruit" and it.z > 0.80:
			var p := _proj(it.lane, it.z, -90)
			if it.lane < 0: saber_l = p
			else: saber_r = p
			_slice(it)
		elif it.kind == "wall" and it.z > 0.86 and duck_t <= 0:
			duck_t = 0.55
		elif it.kind == "hurdle" and it.z > 0.86 and jump_t <= 0:
			jump_t = 0.55

func _draw() -> void:
	_draw_bg()
	# 远到近画物品
	var sorted := items.duplicate()
	sorted.sort_custom(func(a, b): return a.z < b.z)
	for it in sorted:
		if it.done and it.kind == "fruit": continue
		match it.kind:
			"fruit": _draw_fruit(it)
			"wall": _draw_wall(it)
			"hurdle": _draw_hurdle(it)
	for h in halves:
		_draw_half(h)
	for p in particles:
		draw_circle(p.pos, 5.0 * (1.0 - p.t / 0.7) + 1.0, Color(p.color, 1.0 - p.t / 0.7))
	_draw_saber(trail_l, saber_l, BLUE, Vector2(60, 720))
	_draw_saber(trail_r, saber_r, PINK, Vector2(1220, 720))
	_draw_hud()
	for p in popups:
		draw_string(font, p.pos, p.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 44, Color(p.color, 1.0 - p.t / 0.9))
	if banner_t > 0:
		var a: float = clampf(banner_t, 0, 1)
		draw_string(font, Vector2(90, 250), banner, HORIZONTAL_ALIGNMENT_CENTER, 1100, 52, Color(1, 0.55, 0.9, a))
		draw_string(font, Vector2(90, 300), "第三关：霓虹赛场 快速切", HORIZONTAL_ALIGNMENT_CENTER, 1100, 34, Color(1, 0.8, 0.95, a))

func _draw_bg() -> void:
	# 天空渐变 + 落日
	for i in 24:
		var f := float(i) / 24.0
		draw_rect(Rect2(0, f * 305, 1280, 305.0 / 24 + 1), Color(0.05 + 0.25 * f, 0.02, 0.18 + 0.1 * f).lerp(Color(0.9, 0.3, 0.45), f * f * 0.55))
	# 条纹太阳
	for i in 9:
		var y := 150.0 + i * 17.0
		var w := sqrt(maxf(0.0, 150.0 * 150.0 - pow(y - 285.0, 2))) if absf(y - 285) < 150 else 0.0
		if w > 4:
			draw_rect(Rect2(640 - w, y, w * 2, 11), Color(1.0, 0.55 + i * 0.04, 0.25, 0.9))
	# 城市/山剪影 + 窗光
	for i in 26:
		var x := i * 52.0
		var h := 60.0 + 70.0 * absf(sin(i * 2.7))
		draw_rect(Rect2(x, 305 - h, 44, h), Color(0.04, 0.03, 0.12))
		for j in 6:
			if sin(i * 13.0 + j * 7.0) > 0.1:
				draw_rect(Rect2(x + 6 + (j % 3) * 13, 305 - h + 10 + (j / 3) * 22, 6, 8), Color(0.4, 0.9, 1, 0.8) if j % 2 == 0 else Color(1, 0.85, 0.3, 0.8))
	# 地面
	draw_rect(Rect2(0, 305, 1280, 415), Color(0.07, 0.03, 0.16))
	# 纵向放射线
	for i in range(-8, 9):
		var col := BLUE if i < 0 else (PINK if i > 0 else Color(0.8, 0.8, 1))
		draw_line(Vector2(640 + i * 14, 305), Vector2(640 + i * 175, 720), Color(col, 0.75), 3.0)
	# 横向滚动线
	for i in 14:
		var z := fmod(float(i) / 14.0 + t * 0.34 * speed_mul, 1.0)
		var y := 305.0 + 415.0 * pow(z, 1.7)
		draw_line(Vector2(0, y), Vector2(1280, y), Color(0.3, 0.8, 1, 0.25 + 0.6 * z), 2.0 + 3.0 * z)
	# 两侧立柱
	for side in [-1.0, 1.0]:
		for i in 5:
			var z := fmod(float(i) / 5.0 + t * 0.34 * speed_mul, 1.0)
			var base := _proj(side * 1.55, z)
			var h := 40.0 + 300.0 * pow(z, 1.7)
			var w := 8.0 + 34.0 * z
			draw_rect(Rect2(base.x - w / 2, base.y - h, w, h), Color(0.55, 0.6, 0.75, 0.35 + 0.5 * z))
			draw_line(Vector2(base.x - w / 2, base.y - h), Vector2(base.x - w / 2, base.y), BLUE if side < 0 else PINK, 3.0)
	# 棕榈剪影
	for px in [90.0, 1190.0]:
		var dir := 1.0 if px < 640 else -1.0
		draw_line(Vector2(px, 330), Vector2(px + dir * 18, 190), Color(0.03, 0.02, 0.08), 13.0)
		for k in 6:
			var ang := -0.4 - k * 0.42
			var tip := Vector2(px + dir * 18, 190) + Vector2(cos(ang) * dir, sin(ang)) * 95.0 + Vector2(0, 34)
			draw_line(Vector2(px + dir * 18, 190), tip, Color(0.03, 0.02, 0.08), 7.0)
			draw_line(Vector2(px + dir * 18, 190), tip, Color(BLUE if px < 640 else PINK, 0.5), 2.0)

func _draw_fruit(it: Dictionary) -> void:
	var p := _proj(it.lane, it.z, -90)
	var r := 14.0 + 62.0 * pow(it.z, 1.4)
	var col: Color = Color(1, 0.85, 0.15) if it.gold else FTYPES[it.ftype][0]
	var ring := BLUE if it.lane < 0 else PINK
	draw_arc(p, r + 14, 0, TAU, 48, Color(ring, 0.95), 5.0)
	draw_arc(p, r + 22, t * 2, t * 2 + 4.2, 32, Color(ring, 0.5), 3.0)
	draw_circle(p, r, col)
	draw_circle(p + Vector2(-r * 0.35, -r * 0.4), r * 0.32, Color(1, 1, 1, 0.55))
	if it.ftype == 0 and not it.gold:
		for k in range(-2, 3):
			draw_arc(p, r * (0.45 + 0.18 * absf(k)), PI * 0.15, PI * 0.85, 24, Color(0.08, 0.4, 0.15), 4.0)
	draw_line(p + Vector2(0, -r), p + Vector2(6, -r - 14), Color(0.35, 0.2, 0.08), 5.0)
	draw_circle(p + Vector2(16, -r - 10), r * 0.22, Color(0.25, 0.8, 0.3))

func _draw_half(h: Dictionary) -> void:
	var col: Color = Color(1, 0.85, 0.15) if h.gold else FTYPES[h.ftype][0]
	var inner: Color = Color(1, 0.95, 0.5) if h.gold else FTYPES[h.ftype][1]
	var a: float = 1.0 - h.t / 0.9
	var pts := PackedVector2Array()
	for k in 17:
		var ang := -PI / 2 + PI * float(k) / 16.0
		pts.append(h.pos + Vector2(cos(ang) * h.side, sin(ang)).rotated(h.rot) * h.r)
	draw_colored_polygon(pts, Color(col, a))
	var pts2 := PackedVector2Array()
	for k in 17:
		var ang := -PI / 2 + PI * float(k) / 16.0
		pts2.append(h.pos + Vector2(cos(ang) * h.side, sin(ang)).rotated(h.rot) * h.r * 0.78)
	draw_colored_polygon(pts2, Color(inner, a))

func _draw_wall(it: Dictionary) -> void:
	var z: float = it.z
	var bl := _proj(-1.5, z); var br := _proj(1.5, z)
	var h := 60.0 + 330.0 * pow(z, 1.7)
	var rect := Rect2(bl.x, bl.y - h, br.x - bl.x, h * 0.62)
	draw_rect(rect, Color(1, 0.12, 0.25, 0.88))
	draw_rect(rect, Color(1, 0.5, 0.6), false, 4.0)
	for k in 3:
		var cx := rect.position.x + rect.size.x * (0.25 + 0.25 * k)
		var cy := rect.position.y + rect.size.y * 0.45
		var s := 14.0 + 42.0 * z
		draw_line(Vector2(cx - s, cy - s * 0.6), Vector2(cx, cy + s * 0.4), Color.WHITE, 7.0)
		draw_line(Vector2(cx, cy + s * 0.4), Vector2(cx + s, cy - s * 0.6), Color.WHITE, 7.0)

func _draw_hurdle(it: Dictionary) -> void:
	var z: float = it.z
	var bl := _proj(-0.85, z); var br := _proj(0.85, z)
	var h := 26.0 + 95.0 * pow(z, 1.7)
	draw_rect(Rect2(bl.x, bl.y - h, br.x - bl.x, h * 0.55), Color(0.15, 0.75, 1, 0.9))
	draw_rect(Rect2(bl.x, bl.y - h, br.x - bl.x, h * 0.55), Color(0.8, 0.97, 1), false, 3.0)
	for k in 3:
		var cx := bl.x + (br.x - bl.x) * (0.25 + 0.25 * k)
		var cy := bl.y - h * 0.72
		var s := 10.0 + 30.0 * z
		draw_line(Vector2(cx - s, cy + s * 0.5), Vector2(cx, cy - s * 0.5), Color.WHITE, 6.0)
		draw_line(Vector2(cx, cy - s * 0.5), Vector2(cx + s, cy + s * 0.5), Color.WHITE, 6.0)

func _draw_saber(trail: Array, tip: Vector2, col: Color, base: Vector2) -> void:
	# 拖尾
	for i in range(1, trail.size()):
		var f := float(i) / maxf(1.0, trail.size())
		draw_line(trail[i - 1].pos, trail[i].pos, Color(col, f * 0.55), 26.0 * f)
	# 光剑本体：底座到剑尖，白芯+彩晕
	draw_line(base, tip, Color(col, 0.35), 30.0)
	draw_line(base, tip, col, 15.0)
	draw_line(base, tip, Color.WHITE, 6.0)
	draw_circle(tip, 13, Color(col, 0.6))
	draw_circle(tip, 7, Color.WHITE)

func _box(rect: Rect2, col: Color) -> void:
	draw_rect(rect, Color(0.05, 0.04, 0.14, 0.82))
	draw_rect(rect, col, false, 3.0)

func _draw_hud() -> void:
	_box(Rect2(24, 18, 330, 92), Color(0.3, 0.95, 0.8))
	draw_string(font, Vector2(40, 52), "LEVEL 3", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color.WHITE)
	draw_string(font, Vector2(178, 52), "1.5X SPEED", HORIZONTAL_ALIGNMENT_RIGHT, 160, 22, YEL)
	draw_string(font, Vector2(40, 82), "LASER ARENA", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.7, 0.95, 1))
	draw_string(font, Vector2(168, 82), "%d FRUITS" % fruits_cut, HORIZONTAL_ALIGNMENT_RIGHT, 170, 22, YEL)
	draw_rect(Rect2(40, 94, 298, 8), Color(0.2, 0.2, 0.3))
	draw_rect(Rect2(40, 94, 298 * clampf(float(fruits_cut) / 60.0, 0, 1), 8), Color(0.3, 0.95, 0.6))
	_box(Rect2(472, 18, 336, 78), BLUE)
	draw_string(font, Vector2(540, 44), "SCORE", HORIZONTAL_ALIGNMENT_CENTER, 200, 20, Color(0.7, 0.9, 1))
	draw_string(font, Vector2(490, 88), "%06d" % score, HORIZONTAL_ALIGNMENT_CENTER, 300, 46, Color.WHITE)
	_box(Rect2(472, 104, 336, 34), Color(0.6, 0.5, 0.9))
	draw_string(font, Vector2(486, 128), "ENERGY", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color.WHITE)
	for i in 16:
		var f := float(i) / 16.0
		if f < clampf(float(combo) / 24.0 + 0.25, 0, 1):
			draw_rect(Rect2(576 + i * 10, 114, 8, 14), Color(1, 0.85, 0.2).lerp(PINK, f))
	draw_string(font, Vector2(684, 128), "%d KCAL" % kcal, HORIZONTAL_ALIGNMENT_RIGHT, 110, 18, YEL)
	_box(Rect2(986, 18, 270, 92), PINK)
	var mult := 1 + mini(7, combo / 6)
	draw_arc(Vector2(1040, 64), 34, 0, TAU, 40, YEL, 5.0)
	draw_string(font, Vector2(995, 76), "X%d" % mult, HORIZONTAL_ALIGNMENT_CENTER, 90, 32, Color.WHITE)
	draw_string(font, Vector2(1100, 58), "COMBO", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 0.8, 0.95))
	draw_string(font, Vector2(1100, 96), str(combo), HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color.WHITE)
	# 右下黄圆提示
	var c := Vector2(1150, 545)
	var pulse := 1.0 + 0.06 * sin(t * 6)
	draw_circle(c, 72 * pulse, YEL)
	draw_arc(c, 72 * pulse, 0, TAU, 48, Color(0.9, 0.6, 0), 4.0)
	match prompt_icon:
		"slice":
			draw_line(c + Vector2(-30, 30), c + Vector2(30, -34), Color(0.1, 0.1, 0.1), 9.0)
			draw_line(c + Vector2(30, 30), c + Vector2(-30, -34), Color(0.1, 0.1, 0.1), 9.0)
			draw_circle(c + Vector2(0, -6), 13, Color(0.95, 0.5, 0.1))
		"duck":
			draw_circle(c + Vector2(0, -28), 13, Color(0.1, 0.1, 0.1))
			draw_line(c + Vector2(0, -14), c + Vector2(-6, 16), Color(0.1, 0.1, 0.1), 11.0)
			draw_line(c + Vector2(-6, 16), c + Vector2(-30, 38), Color(0.1, 0.1, 0.1), 10.0)
			draw_line(c + Vector2(-6, 16), c + Vector2(24, 34), Color(0.1, 0.1, 0.1), 10.0)
		"jump":
			draw_circle(c + Vector2(6, -34), 13, Color(0.1, 0.1, 0.1))
			draw_line(c + Vector2(2, -20), c + Vector2(-8, 8), Color(0.1, 0.1, 0.1), 11.0)
			draw_line(c + Vector2(-8, 8), c + Vector2(-34, 26), Color(0.1, 0.1, 0.1), 10.0)
			draw_line(c + Vector2(-8, 8), c + Vector2(22, 30), Color(0.1, 0.1, 0.1), 10.0)
			draw_line(c + Vector2(0, -8), c + Vector2(34, -30), Color(0.1, 0.1, 0.1), 9.0)
	draw_string(font, c + Vector2(-120, 104), prompt, HORIZONTAL_ALIGNMENT_CENTER, 240, 28, Color.WHITE)
	draw_string(font, Vector2(30, 700), "WarmingFUN 风格复刻 Demo", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1, 0.45))
