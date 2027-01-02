extends Control
## 霓虹切水果 Demo：复刻 WarmingFUN 双光剑版式（独立场景，不影响现版本）。
## 入口：切水果准备页按 N / 点「霓虹版」按钮，或启动参数 --neon-fruit。
## 体感双刀：左手腕控左（蓝）剑、右手腕控右（粉）剑；未接摄像头时鼠标（左半蓝右半粉）；
## Q/E 切左/右，S 蹲，W 跳，Esc 返回切水果准备页。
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
var banner_sub := ""
var banner_t := 0.0
var perception: PerceptionClient
var duck_t := 0.0
var jump_t := 0.0
var cam_y := 0.0
var saber_l := Vector2(180, 620)
var saber_r := Vector2(1100, 620)
var saber_l_prev := saber_l
var saber_r_prev := saber_r
var demo_phase := 0.0
const FNAMES := ["melon", "orange", "apple", "banana", "strawberry"]
var tex: Dictionary = {}
const FTYPES := [
	[Color(0.2, 0.75, 0.25), Color(0.95, 0.2, 0.3)],   # 西瓜
	[Color(0.95, 0.5, 0.1), Color(1.0, 0.65, 0.2)],    # 橙
	[Color(0.9, 0.15, 0.2), Color(1.0, 0.4, 0.4)],     # 苹果
	[Color(0.6, 0.2, 0.9), Color(0.8, 0.5, 1.0)],      # 香蕉
	[Color(0.95, 0.15, 0.25), Color(1.0, 0.45, 0.5)],  # 草莓
]

func _load_tex(path: String) -> Texture2D:
	# 贴图兜底：项目未导入（.godot/imported 无 .ctex）时直接从源 PNG/JPG 造 ImageTexture，Demo 不依赖编辑器导入
	var r: Variant = load(path)
	if r is Texture2D:
		return r
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		var img := Image.new()
		if img.load(abs_path) == OK:
			return ImageTexture.create_from_image(img)
	return null


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--demo" or a == "--neon-fruit-demo":
			demo = true
		elif a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--shot-frame="):
			shot_frame = int(a.trim_prefix("--shot-frame="))
	for n in FNAMES + ["gold"]:
		tex[n] = _load_tex("res://assets/neon_fruit/%s.png" % n)
		tex[n + "_half"] = _load_tex("res://assets/neon_fruit/%s_half.png" % n)
	font = load("res://assets/fonts/NotoSansSC-Bold-subset.ttf")
	if font == null:
		font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_FULL_RECT)
	rng.seed = 20270102
	banner = "LEVEL 3: 1.5X SPEED"
	banner_sub = "第三关：霓虹赛场 快速切"
	banner_t = 2.2
	if not OS.has_feature("web"):
		perception = PerceptionClient.new()
		add_child(perception)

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
	elif r < 0.34:
		items.append({"kind": "hurdle", "lane": 0.0, "z": 0.0, "done": false})
	else:
		var lane := -1.0 if rng.randf() < 0.5 else 1.0
		var gold := rng.randf() < 0.12
		items.append({"kind": "fruit", "lane": lane, "z": 0.0, "ftype": rng.randi_range(0, 4), "gold": gold, "done": false, "spin": rng.randf_range(-2, 2)})
		if gold:
			banner = "BONUS! 金色水果双倍分！"; banner_sub = ""; banner_t = 1.6

func _slice(item: Dictionary) -> void:
	item.done = true
	combo += 1
	fruits_cut += 1
	var perfect: bool = item.z > 0.82
	var pts := (300 if perfect else 150) * (2 if item.gold else 1)
	score += pts
	kcal = fruits_cut / 6
	var p := _proj(item.lane, item.z, -90)
	popups.append({"pos": Vector2(300 if item.lane < 0 else 980, 285), "text": "PERFECT!" if perfect else "GREAT!", "t": 0.0, "color": Color(1, 0.9, 0.15) if perfect else Color(0.45, 0.95, 1)})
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
				if ResourceLoader.exists("res://fruit_slice.tscn"):
					get_tree().change_scene_to_file("res://fruit_slice.tscn")
				elif ResourceLoader.exists("res://home.tscn"):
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
		# 体感双刀：左手腕→左（蓝）剑、右手腕→右（粉）剑（与主切水果同源镜像坐标，
		# 双手各对应一把）；未接摄像头/无骨骼数据时退回鼠标（左右半屏各控一把）。
		var dbg: Dictionary = {} if perception == null else perception.last_debug.get(0, {})
		var pts: PackedVector2Array = dbg.get("points", PackedVector2Array())
		var hands: bool = perception != null and pts.size() >= 7 \
			and perception.now_game() - float(dbg.get("at", -99.0)) <= 0.35
		if hands:
			var vs: Vector2 = size
			saber_l = Vector2((1.0 - pts[5].x) * vs.x, pts[5].y * vs.y)
			saber_r = Vector2((1.0 - pts[6].x) * vs.x, pts[6].y * vs.y)
		else:
			var m := get_global_mouse_position()
			if m.x < 640:
				saber_l = m
			else:
				saber_r = m
		# 挥切：剑尖近水果且速度够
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
	_update_prompt()
	queue_redraw()
	if shot_path != "":
		shot_frames += 1
		if shot_frames >= shot_frame:
			var img := get_viewport().get_texture().get_image()
			img.save_png(shot_path)
			get_tree().quit()

func _update_prompt() -> void:
	# 提示随「最近的未完成物品」实时变化（墙→DUCK / 跨栏→JUMP / 水果→SLICE FAST），
	# 不再由 _spawn 时决定而一直滞后
	var best: Dictionary = {}
	for it in items:
		if it.done:
			continue
		if best.is_empty() or it.z > best.z:
			best = it
	if best.is_empty():
		prompt = "SLICE FAST!"; prompt_icon = "slice"
		return
	match best.kind:
		"wall":
			prompt = "DUCK!"; prompt_icon = "duck"
		"hurdle":
			prompt = "JUMP!"; prompt_icon = "jump"
		_:
			prompt = "SLICE FAST!"; prompt_icon = "slice"


func _demo(delta: float) -> void:
	demo_phase += delta
	# 双剑待机摆动 + 找最近水果挥切
	saber_l = Vector2(260 + 150 * sin(t * 2.1), 360 + 130 * cos(t * 1.7))
	saber_r = Vector2(1020 + 150 * cos(t * 1.9), 360 + 130 * sin(t * 2.3))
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
	# 先画障碍（远到近），再画水果：水果永远可见，不被墙/跨栏挡住
	var sorted := items.duplicate()
	sorted.sort_custom(func(a, b): return a.z < b.z)
	for it in sorted:
		if it.done:
			continue
		if it.kind == "wall":
			_draw_wall(it)
		elif it.kind == "hurdle":
			_draw_hurdle(it)
	for it in sorted:
		if not it.done and it.kind == "fruit":
			_draw_fruit(it)
	for h in halves:
		_draw_half(h)
	for p in particles:
		draw_circle(p.pos, 5.0 * (1.0 - p.t / 0.7) + 1.0, Color(p.color, 1.0 - p.t / 0.7))
	_draw_saber(trail_l, saber_l, Color(0.25, 0.85, 1), Vector2(150, 760))
	_draw_saber(trail_r, saber_r, Color(1, 0.3, 0.9), Vector2(1130, 760))
	_draw_hud()
	for p in popups:
		var sc := 1.0 + 0.35 * maxf(0.0, 1.0 - p.t * 5.0)
		draw_set_transform(p.pos, -0.04, Vector2(sc * 1.08, sc))
		_gtext(Vector2(-150, 0), p.text, 46, Color(p.color, clampf(1.15 - p.t / 0.9, 0, 1)), HORIZONTAL_ALIGNMENT_CENTER, 300)
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if banner_t > 0:
		# 横幅放到顶部 HUD 下方，不再压水果/飘字；副标题只在关卡横幅显示
		var a: float = clampf(banner_t, 0, 1)
		draw_string(font, Vector2(90, 196), banner, HORIZONTAL_ALIGNMENT_CENTER, 1100, 40, Color(1, 0.55, 0.9, a))
		if banner_sub != "":
			draw_string(font, Vector2(90, 236), banner_sub, HORIZONTAL_ALIGNMENT_CENTER, 1100, 26, Color(1, 0.8, 0.95, a))


func _glow_line(a: Vector2, b: Vector2, col: Color, w: float) -> void:
	draw_line(a, b, Color(col, 0.14), w * 4.2)
	draw_line(a, b, Color(col, 0.30), w * 2.2)
	draw_line(a, b, col, w)

func _draw_bg() -> void:
	# 天花板深紫 + 中央粉辉光
	for i in 20:
		var f := float(i) / 20.0
		draw_rect(Rect2(0, f * 170, 1280, 170.0 / 20 + 1), Color(0.10, 0.02, 0.20).lerp(Color(0.35, 0.05, 0.38), f))
	for i in 8:
		draw_circle(Vector2(640, 120), 420.0 - i * 45.0, Color(1, 0.2, 0.8, 0.028))
	# 竞技场弧形墙面
	var wall := PackedVector2Array([Vector2(0, 150), Vector2(1280, 150), Vector2(1280, 330), Vector2(900, 302), Vector2(380, 302), Vector2(0, 330)])
	draw_colored_polygon(wall, Color(0.13, 0.14, 0.24))
	for i in range(-10, 11):
		var tx := 640.0 + i * 128.0
		var bx := 640.0 + i * 42.0
		draw_line(Vector2(tx, 150), Vector2(bx, 305), Color(0.35, 0.38, 0.55, 0.55), 2.0)
	for yy in [178.0, 208.0, 240.0, 272.0]:
		var sag: float = (yy - 150.0) * 0.10
		var pts := PackedVector2Array()
		for k in 33:
			var fx := float(k) / 32.0
			pts.append(Vector2(fx * 1280, yy + sag * pow(absf(fx - 0.5) * 2.0, 2.0)))
		for i in range(1, pts.size()):
			_glow_line(pts[i - 1], pts[i], Color(1, 0.25, 0.9), 2.2)
	# 白色立柱（透视排布）
	for side in [-1.0, 1.0]:
		for cfg in [[610.0, 58.0, 250.0], [440.0, 36.0, 205.0], [300.0, 24.0, 168.0], [195.0, 16.0, 140.0], [120.0, 11.0, 118.0]]:
			var cx: float = 640.0 + side * float(cfg[0])
			var w: float = float(cfg[1])
			var top := 305.0 - float(cfg[2]) * 0.62
			var bot := 305.0 + float(cfg[2]) * 0.55
			draw_rect(Rect2(cx - w / 2, top, w, bot - top), Color(0.72, 0.76, 0.88))
			draw_rect(Rect2(cx - w / 2, top, w * 0.38, bot - top), Color(0.88, 0.92, 1.0))
			_glow_line(Vector2(cx + side * w / 2, top), Vector2(cx + side * w / 2, bot), PINK, 2.0)
	# 地面
	draw_rect(Rect2(0, 302, 1280, 418), Color(0.05, 0.04, 0.14))
	for i in range(-9, 10):
		var col := Color(0.3, 0.85, 1, 0.35) if i < 0 else Color(1, 0.3, 0.9, 0.35)
		draw_line(Vector2(640 + i * 26, 302), Vector2(640 + i * 190, 720), col, 2.0)
	for i in 13:
		var z := fmod(float(i) / 13.0 + t * 0.34 * speed_mul, 1.0)
		var y := 302.0 + 418.0 * pow(z, 1.8)
		draw_line(Vector2(0, y), Vector2(1280, y), Color(1, 0.35, 0.9, 0.18 + 0.55 * z), 1.5 + 3.0 * z)
	# 中央轨道：左青右粉渐变带
	var track_l := PackedVector2Array([Vector2(595, 302), Vector2(640, 302), Vector2(640, 720), Vector2(265, 720)])
	var track_r := PackedVector2Array([Vector2(640, 302), Vector2(685, 302), Vector2(1015, 720), Vector2(640, 720)])
	draw_colored_polygon(track_l, Color(0.06, 0.16, 0.30, 0.92))
	draw_colored_polygon(track_r, Color(0.28, 0.06, 0.30, 0.92))
	for f in [0.33, 0.66]:
		draw_line(Vector2(lerpf(595, 640, f), 302), Vector2(lerpf(265, 640, f), 720), Color(0.65, 0.4, 1, 0.8), 2.5)
		draw_line(Vector2(lerpf(640, 685, f), 302), Vector2(lerpf(640, 1015, f), 720), Color(0.85, 0.4, 1, 0.8), 2.5)
	_glow_line(Vector2(595, 302), Vector2(265, 720), Color(0.2, 0.9, 1), 4.5)
	_glow_line(Vector2(685, 302), Vector2(1015, 720), Color(1, 0.25, 0.9), 4.5)
	# 轨道前沿横杆
	_glow_line(Vector2(360, 692), Vector2(640, 692), Color(1, 0.3, 0.95), 7.0)
	_glow_line(Vector2(640, 692), Vector2(920, 692), Color(0.25, 0.9, 1), 7.0)


func _draw_fruit(it: Dictionary) -> void:
	var p := _proj(it.lane, it.z, -90)
	var r := 13.0 + 78.0 * pow(it.z, 1.35)
	var ring := Color(0.3, 0.9, 1) if it.lane < 0 else Color(1, 0.35, 0.9)
	draw_arc(p, r + 20, 0, TAU, 56, Color(ring, 0.25), 9.0)
	draw_arc(p, r + 20, 0, TAU, 56, Color(ring, 0.95), 3.5)
	var name: String = "gold" if it.gold else FNAMES[it.ftype]
	var texture: Texture2D = tex[name]
	var sz := r * 2.25
	draw_set_transform(p, sin(t * 2.0 + it.spin * 3.0) * 0.16, Vector2.ONE)
	if texture != null:
		draw_texture_rect(texture, Rect2(-sz / 2, -sz / 2, sz, sz), false)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if it.gold:
		for k in 6:
			var a := t * 3.0 + k * TAU / 6.0
			draw_circle(p + Vector2(cos(a), sin(a)) * (r + 30), 4.0, Color(1, 0.9, 0.3, 0.9))


func _draw_half(h: Dictionary) -> void:
	var name: String = ("gold" if h.gold else FNAMES[h.ftype]) + "_half"
	var texture: Texture2D = tex[name]
	var sz: float = h.r * 2.3
	var a: float = clampf(1.25 - h.t / 0.9, 0, 1)
	draw_set_transform(h.pos, h.rot, Vector2(h.side, 1))
	if texture != null:
		draw_texture_rect(texture, Rect2(-sz / 2, -sz / 2, sz, sz), false, Color(1, 1, 1, a))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

func _draw_wall(it: Dictionary) -> void:
	# 尺寸上限 + 降不透明度：不再放大到铺满整屏挡视野
	var z: float = minf(it.z, 0.80)
	var bl := _proj(-1.0, z); var br := _proj(1.0, z)
	var h := 60.0 + 330.0 * pow(z, 1.7)
	var rect := Rect2(bl.x, bl.y - h, br.x - bl.x, h * 0.55)
	draw_rect(rect, Color(1, 0.12, 0.25, 0.62))
	draw_rect(rect, Color(1, 0.5, 0.6), false, 4.0)
	for k in 3:
		var cx := rect.position.x + rect.size.x * (0.25 + 0.25 * k)
		var cy := rect.position.y + rect.size.y * 0.45
		var s := 14.0 + 42.0 * z
		draw_line(Vector2(cx - s, cy - s * 0.6), Vector2(cx, cy + s * 0.4), Color.WHITE, 7.0)
		draw_line(Vector2(cx, cy + s * 0.4), Vector2(cx + s, cy - s * 0.6), Color.WHITE, 7.0)

func _draw_hurdle(it: Dictionary) -> void:
	var z: float = minf(it.z, 0.86)
	var bl := _proj(-0.85, z); var br := _proj(0.85, z)
	var h := 26.0 + 95.0 * pow(z, 1.7)
	draw_colored_polygon(PackedVector2Array([Vector2(bl.x, bl.y), Vector2(bl.x + 18 * z, bl.y - h), Vector2(br.x - 18 * z, bl.y - h), Vector2(br.x, bl.y)]), Color(0.15, 0.75, 1, 0.88))
	draw_rect(Rect2(bl.x, bl.y - h, br.x - bl.x, h * 0.55), Color(0.8, 0.97, 1), false, 3.0)
	for k in 3:
		var cx := bl.x + (br.x - bl.x) * (0.25 + 0.25 * k)
		var cy := bl.y - h * 0.72
		var s := 10.0 + 30.0 * z
		draw_line(Vector2(cx - s, cy + s * 0.5), Vector2(cx, cy - s * 0.5), Color.WHITE, 6.0)
		draw_line(Vector2(cx, cy - s * 0.5), Vector2(cx + s, cy + s * 0.5), Color.WHITE, 6.0)


func _draw_saber(trail: Array, tip: Vector2, col: Color, base: Vector2) -> void:
	for i in range(1, trail.size()):
		var f := float(i) / maxf(1.0, trail.size())
		draw_line(trail[i - 1].pos, trail[i].pos, Color(col, f * 0.20), 54.0 * f)
		draw_line(trail[i - 1].pos, trail[i].pos, Color(1, 1, 1, f * 0.35), 14.0 * f)
	draw_line(base, tip, Color(col, 0.13), 72.0)
	draw_line(base, tip, Color(col, 0.22), 46.0)
	draw_line(base, tip, Color(col, 0.45), 28.0)
	draw_line(base, tip, col, 16.0)
	draw_line(base, tip, Color.WHITE, 8.0)
	draw_circle(tip, 26, Color(col, 0.35))
	draw_circle(tip, 12, Color(col, 0.8))
	draw_circle(tip, 6, Color.WHITE)

func _box(rect: Rect2, col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.03, 0.13, 0.78)
	sb.border_color = col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.shadow_color = Color(col, 0.45)
	sb.shadow_size = 8
	draw_style_box(sb, rect)

func _gtext(pos: Vector2, txt: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	for off in [Vector2(-2, 0), Vector2(2, 0), Vector2(0, -2), Vector2(0, 2)]:
		draw_string(font, pos + off, txt, align, width, size, Color(0, 0, 0.05, 0.85))
	draw_string(font, pos, txt, align, width, size, col)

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
	draw_string(font, Vector2(30, 700), "WarmingFUN 风格复刻 · 双手各控一把刀 · Esc 返回切水果", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1, 0.45))
