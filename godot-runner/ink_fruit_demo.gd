extends Control
## 水墨切水果 Demo（独立场景，不影响现版本 fruit_slice / 首页入口）。
## 启动：godot --path . res://ink_fruit_demo.tscn  或  --ink-fruit（见 home.gd 隐藏参数，如已接）
## 操作：挥动手臂切开（速度够快才切得开）；空格开始/再来一局；Esc 返回首页/退出。
## 演示：--demo 自动挥切（录制用）；--shot=<path> --shot-frame=N 截图。

const GRAVITY := 1220.0
const ROUND_TIME := 60.0
const HEARTS_MAX := 5
const SLICE_SPEED := 260.0
const INK := Color(0.13, 0.12, 0.14)
const PAPER := Color(0.96, 0.93, 0.86)
const SEAL := Color(0.78, 0.16, 0.13)
# kind: [皮色, 瓤色, 半径]
const KINDS := [
	[Color(0.16, 0.42, 0.24), Color(0.92, 0.20, 0.28), 108.0],  # 西瓜
	[Color(0.92, 0.52, 0.12), Color(0.98, 0.62, 0.16), 84.0],   # 橙
	[Color(0.80, 0.18, 0.20), Color(0.94, 0.36, 0.32), 82.0],   # 苹果
]
const TEX_WHOLE := ["melon", "orange", "apple"]
const TEX_HALF := ["melon_half", "orange_half", "apple_half"]

var font: Font
var rng := RandomNumberGenerator.new()
var state := "ready"  # ready / play / result
var score := 0
var combo := 0
var max_combo := 0
var hearts := HEARTS_MAX
var timer_left := ROUND_TIME
var cut_count := 0
var fruits: Array = []   # {pos, vel, kind, rot, vr, bomb}
var halves: Array = []   # {pos, vel, kind, side, rot, vr, alpha}
var splashes: Array = [] # {pos, vel, r, color, alpha}
var popups: Array = []   # {pos, text, alpha, color}
var trail: Array = []    # {pos, t}
var blade_pos := Vector2(640, 500)
var blade_prev := Vector2(640, 500)
var blade_speed := 0.0
var spawn_t := 0.0
var t := 0.0
var demo := false
var demo_target := Vector2.ZERO
var demo_sweep := 0
var demo_phase := 0.0
var demo_start := Vector2.ZERO
var demo_end := Vector2.ZERO
var demo_perp := Vector2.ZERO
var demo_prog := 1.0
var shot_path := ""
var shot_frame := 300
var shot_frames := 0
var speckles: Array = []
var tex := {}
var slashes: Array = []  # {pos, angle, alpha, scale}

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
		if a == "--demo" or a == "--ink-fruit-demo":
			demo = true
		elif a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--shot-frame="):
			shot_frame = int(a.trim_prefix("--shot-frame="))
	# Demo 自带衬线子集（含墨斩笔魂划），不动主字体；未导入时用动态字体兜底
	var fv: Variant = load("res://assets/ink_fruit/serif.ttf")
	if fv is Font:
		font = fv
	else:
		var ff := FontFile.new()
		if ff.load_dynamic_font(ProjectSettings.globalize_path("res://assets/ink_fruit/serif.ttf")) == OK:
			font = ff
		else:
			font = ThemeDB.fallback_font
	for n in ["bg", "brush", "title", "melon", "orange", "apple", "melon_half", "orange_half", "apple_half"]:
		var ext := "jpg" if n == "bg" else "png"
		tex[n] = _load_tex("res://assets/ink_fruit/%s.%s" % [n, ext])
	set_anchors_preset(Control.PRESET_FULL_RECT)
	rng.seed = 20270102
	for i in 260:
		speckles.append(Vector2(rng.randf_range(0, 1280), rng.randf_range(0, 720)))
	if demo:
		_start()

func _start() -> void:
	state = "play"
	score = 0; combo = 0; max_combo = 0; hearts = HEARTS_MAX
	timer_left = ROUND_TIME; cut_count = 0
	fruits.clear(); halves.clear(); splashes.clear(); popups.clear()
	spawn_t = 0.2

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE or event.keycode == KEY_ENTER:
			if state != "play":
				_start()
		elif event.keycode == KEY_ESCAPE:
			if ResourceLoader.exists("res://home.tscn") and not demo:
				get_tree().change_scene_to_file("res://home.tscn")
			else:
				get_tree().quit()
	if event is InputEventMouseButton and event.pressed and state != "play":
		_start()

func _process(delta: float) -> void:
	t += delta
	blade_prev = blade_pos
	if demo:
		_demo_blade(delta)
	else:
		blade_pos = get_global_mouse_position()
	blade_speed = blade_pos.distance_to(blade_prev) / maxf(delta, 0.001)
	trail.append({"pos": blade_pos, "t": t, "speed": blade_speed})
	while trail.size() > 0 and t - trail[0].t > 0.30:
		trail.pop_front()
	if state == "play":
		timer_left -= delta
		if timer_left <= 0.0 or hearts <= 0:
			state = "result"
		spawn_t -= delta
		if spawn_t <= 0.0:
			_spawn_wave()
			spawn_t = rng.randf_range(1.0, 1.5)
		_update_fruits(delta)
	_update_fx(delta)
	queue_redraw()
	if shot_path != "":
		shot_frames += 1
		if shot_frames >= shot_frame:
			var img := get_viewport().get_texture().get_image()
			img.save_png(shot_path)
			get_tree().quit()

func _demo_blade(delta: float) -> void:
	# 自动挥切：弧线大挥砍（轨迹本身弯曲，残影成弧），方向轮换
	demo_prog += delta * 1.55
	if demo_prog >= 1.0:
		demo_sweep += 1
		var best: Dictionary = {}
		var bd := 1e9
		for f in fruits:
			if f.bomb:
				continue
			var d: float = blade_pos.distance_to(f.pos)
			if d < bd:
				bd = d; best = f
		var center := Vector2(640, 400)
		if not best.is_empty():
			center = best.pos + best.vel * 0.22
		var angles := [0.15, 0.85, -0.75, 1.45, 3.0, 2.25, -2.35, -1.5]
		var ang: float = angles[demo_sweep % angles.size()]
		var dir := Vector2(cos(ang), sin(ang))
		demo_perp = Vector2(-dir.y, dir.x)
		demo_start = center - dir * 400.0 - demo_perp * 130.0
		demo_end = center + dir * 400.0 - demo_perp * 130.0
		demo_prog = 0.0
		blade_pos = demo_start
		blade_prev = blade_pos
		trail.clear()
	var eased := demo_prog * demo_prog * (3.0 - 2.0 * demo_prog)
	blade_pos = demo_start.lerp(demo_end, eased) + demo_perp * sin(demo_prog * PI) * 260.0

func _spawn_wave() -> void:
	var n := rng.randi_range(1, 3)
	for i in n:
		var bomb := rng.randf() < 0.10
		fruits.append({
			"pos": Vector2(rng.randf_range(180, 1100), 780.0),
			"vel": Vector2(rng.randf_range(-130, 130), rng.randf_range(-1280, -1100)),
			"kind": rng.randi_range(0, KINDS.size() - 1),
			"rot": rng.randf_range(0, TAU), "vr": rng.randf_range(-2.2, 2.2),
			"bomb": bomb,
		})

func _update_fruits(delta: float) -> void:
	var keep: Array = []
	for f in fruits:
		f.vel.y += GRAVITY * delta
		f.pos += f.vel * delta
		f.rot += f.vr * delta
		var r: float = 40.0 if f.bomb else KINDS[f.kind][2]
		var sliced := false
		if blade_speed > SLICE_SPEED:
			# 刀锋线段与圆相交
			var closest := Geometry2D.get_closest_point_to_segment(f.pos, blade_prev, blade_pos)
			if closest.distance_to(f.pos) < r + 10.0:
				sliced = true
				_slice(f)
		if sliced:
			continue
		if f.pos.y > 800.0 and f.vel.y > 0.0:
			if not f.bomb and state == "play" and not demo:
				hearts -= 1
				combo = 0
				popups.append({"pos": Vector2(f.pos.x, 640), "text": "漏切", "alpha": 1.0, "color": SEAL})
			continue
		keep.append(f)
	fruits = keep

func _slice(f: Dictionary) -> void:
	var dir := (blade_pos - blade_prev).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.RIGHT
	var perp := Vector2(-dir.y, dir.x)
	if f.bomb:
		hearts -= 1
		combo = 0
		_splash(f.pos, INK, 42, 420.0)
		_splash(f.pos, SEAL, 18, 320.0)
		popups.append({"pos": f.pos, "text": "炸弹!", "alpha": 1.0, "color": SEAL})
		return
	combo += 1
	max_combo = maxi(max_combo, combo)
	cut_count += 1
	var pts := 100 + mini(combo - 1, 10) * 50
	score += pts
	for side in [-1.0, 1.0]:
		halves.append({
			"pos": f.pos + perp * side * 8.0,
			"vel": f.vel * 0.55 + perp * side * rng.randf_range(120, 210) + Vector2(0, -60),
			"kind": f.kind, "side": side, "rot": dir.angle() + side * 0.35,
			"vr": side * rng.randf_range(2.5, 4.5), "alpha": 1.0,
			"cut_angle": dir.angle(), "seed": rng.randf_range(0, 100),
		})
	slashes.append({"pos": f.pos, "angle": dir.angle(), "alpha": 1.0, "scale": rng.randf_range(0.9, 1.15), "speed": blade_speed, "dir": dir})
	_splash(f.pos, KINDS[f.kind][1], 44, 520.0)
	_splash(f.pos, INK, 26, 420.0)
	popups.append({"pos": f.pos + Vector2(0, -50), "text": "+%d" % pts, "alpha": 1.0, "color": INK})

func _splash(pos: Vector2, color: Color, n: int, speed: float) -> void:
	for i in n:
		var a := rng.randf_range(0, TAU)
		splashes.append({
			"pos": pos, "vel": Vector2(cos(a), sin(a)) * rng.randf_range(speed * 0.25, speed),
			"r": rng.randf_range(2.0, 7.0), "color": color, "alpha": 1.0,
		})

func _update_fx(delta: float) -> void:
	var kh: Array = []
	for h in halves:
		h.vel.y += GRAVITY * delta
		h.pos += h.vel * delta
		h.rot += h.vr * delta
		if h.pos.y < 860.0:
			kh.append(h)
	halves = kh
	var ks: Array = []
	for s in splashes:
		s.vel.y += GRAVITY * 0.55 * delta
		s.vel *= 0.985
		s.pos += s.vel * delta
		s.alpha -= delta * 1.4
		if s.alpha > 0.0:
			ks.append(s)
	splashes = ks
	var ksl: Array = []
	for sl in slashes:
		sl.alpha -= delta * 1.55
		sl.scale += delta * 1.15
		if sl.alpha > 0.0:
			ksl.append(sl)
	slashes = ksl
	var kp: Array = []
	for p in popups:
		p.pos.y -= 55.0 * delta
		p.alpha -= delta * 0.9
		if p.alpha > 0.0:
			kp.append(p)
	popups = kp

# ---------- 绘制 ----------
func _draw() -> void:
	var size := get_viewport_rect().size
	if tex.get("bg") != null:
		draw_texture_rect(tex.bg, Rect2(Vector2.ZERO, size), false)
	else:
		draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	for h in halves:
		_draw_half(h)
	for f in fruits:
		if f.bomb:
			_draw_bomb(f)
		else:
			_draw_fruit(f.pos, f.kind, f.rot)
	for sl in slashes:
		_draw_slash_arc(sl)
	for s in splashes:
		var c: Color = s.color
		c.a = s.alpha * 0.9
		# 墨滴：圆+拖尾小点
		draw_circle(s.pos, s.r, c)
		draw_circle(s.pos - s.vel * 0.018, s.r * 0.55, c)
	_draw_trail()
	for p in popups:
		var c: Color = p.color
		c.a = clampf(p.alpha, 0.0, 1.0)
		var fs := 52 if p.get("combo", false) else 40
		draw_string(font, p.pos, p.text, HORIZONTAL_ALIGNMENT_CENTER, 360, fs, c)
	_draw_ui(size)

func _draw_brush(center: Vector2, angle: float, width: float, alpha: float, squash := 1.0) -> void:
	if tex.get("brush") == null:
		return
	var h := width * 0.695
	draw_set_transform(center, angle, Vector2(1, squash))
	draw_texture_rect(tex.brush, Rect2(-width / 2, -h / 2, width, h), false, Color(1, 1, 1, alpha))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

func _draw_tex_centered(texture: Texture2D, center: Vector2, height: float, rot: float, alpha := 1.0, flip := false) -> void:
	if texture == null:
		return
	var ts := texture.get_size()
	var w := height * ts.x / ts.y
	draw_set_transform(center, rot, Vector2(-1 if flip else 1, 1))
	draw_texture_rect(texture, Rect2(-w / 2, -height / 2, w, height), false, Color(1, 1, 1, alpha))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

func _draw_fruit(pos: Vector2, kind: int, rot: float) -> void:
	var r: float = KINDS[kind][2]
	_draw_tex_centered(tex[TEX_WHOLE[kind]], pos, r * 2.35, rot * 0.35)

func _draw_half(h: Dictionary) -> void:
	var r: float = KINDS[h.kind][2]
	_draw_tex_centered(tex[TEX_HALF[h.kind]], h.pos, r * 2.2, h.rot * 0.4, 1.0, h.side < 0)

func _draw_bomb(f: Dictionary) -> void:
	draw_circle(f.pos, 46.0, Color(0.13, 0.12, 0.15))
	draw_circle(f.pos + Vector2(-15, -17), 13.0, Color(1, 1, 1, 0.32))
	draw_arc(f.pos + Vector2(0, -50), 13, PI, TAU, 10, Color(0.45, 0.32, 0.16), 5.0)
	var spark: Vector2 = f.pos + Vector2(13, -58)
	for i in 6:
		var a := t * 9.0 + i * TAU / 6.0
		draw_line(spark, spark + Vector2(cos(a), sin(a)) * (9.0 + 6.0 * sin(t * 21.0 + i)), Color(0.98, 0.62, 0.16), 3.5)
	draw_string(font, f.pos + Vector2(-19, 14), "炸", HORIZONTAL_ALIGNMENT_LEFT, 60, 40, Color(0.95, 0.92, 0.85))

func _trail_points(upto: int) -> Array:
	var pts: Array = []
	for i in range(0, mini(upto, trail.size())):
		var pos: Vector2 = trail[i].pos
		if pts.is_empty() or pos.distance_to(pts[pts.size() - 1].pos) > 7.0:
			pts.append(trail[i])
	if trail.size() > 0 and (pts.is_empty() or pts[pts.size() - 1].pos != trail[mini(upto, trail.size()) - 1].pos):
		pts.append(trail[mini(upto, trail.size()) - 1])
	return pts

func _ribbon(pts: Array, width_mul: float, color: Color, offset: float) -> void:
	# 逐段粗线（避免折返时多边形自交），尾尖头宽、逐段渐淡
	if pts.size() < 2:
		return
	for i in range(1, pts.size()):
		var age: float = t - pts[i].t
		var k: float = clampf(1.0 - age / 0.30, 0.0, 1.0)
		var sn: float = clampf(pts[i].get("speed", 0.0) / 1600.0, 0.0, 1.0)
		var a: Vector2 = pts[i - 1].pos
		var b: Vector2 = pts[i].pos
		var dir := (b - a).normalized()
		if dir == Vector2.ZERO:
			continue
		var perp := Vector2(-dir.y, dir.x)
		var frac := float(i) / maxf(1.0, float(pts.size() - 1))  # 尾0头1，强收尖
		var taper := pow(frac, 1.5) * pow(k, 0.5)
		var w: float = maxf(0.6, (3.0 + 19.0 * sn) * taper * width_mul)
		var c := color
		c.a *= pow(frac, 1.3) * pow(k, 0.6)
		var off := perp * offset * (1.0 - k)
		draw_line(a + off, b + off, c, w, true)

func _draw_trail() -> void:
	# 刀光残影：历史鬼影（延迟轨迹副本）+ 多层墨带 + 白亮芯，速度越快越粗越亮
	if trail.size() < 2:
		return
	var sn: float = clampf(blade_speed / 1600.0, 0.0, 1.0)
	if sn < 0.04:
		draw_circle(blade_pos, 5.0, Color(INK, 0.55))
		return
	# 鬼影层：截取更早结束的轨迹，左右错开，逐层渐淡——刀过去的残影
	var n := trail.size()
	for g in range(2, 0, -1):
		var upto := n - g * maxi(2, n / 9)
		if upto < 3:
			continue
		var pts := _trail_points(upto)
		var ga: float = (0.075 - g * 0.02) * (0.3 + sn)
		_ribbon(pts, 1.6, Color(INK, ga), (10.0 if g % 2 == 0 else -10.0) * g * 0.5)
		_ribbon(pts, 0.5, Color(1, 1, 1, ga * 1.2), (10.0 if g % 2 == 0 else -10.0) * g * 0.5)
	var pts := _trail_points(n)
	_ribbon(pts, 1.9, Color(INK, 0.10 + 0.16 * sn), 0.0)          # 墨晕外层
	_ribbon(pts, 1.25, Color(INK, 0.55 + 0.40 * sn), 0.0)         # 墨带
	_ribbon(pts, 0.30, Color(0.98, 0.97, 0.94, 0.35 + 0.40 * sn), 0.0)  # 白亮刀芯（细，不成柱）
	_ribbon(pts, 0.18, Color(1, 1, 1, 0.45 + 0.40 * sn), 0.0)     # 锋刃高光
	# 沿轨迹墨点飞白（不用笔刷贴图，避免压扁拉长成柱子）
	for i in range(1, trail.size(), 2):
		var age: float = t - trail[i].t
		var k: float = clampf(1.0 - age / 0.30, 0.0, 1.0)
		var seg: Vector2 = trail[i].pos - trail[i - 1].pos
		if seg.length() < 8.0:
			continue
		var perp := Vector2(-seg.normalized().y, seg.normalized().x)
		for j in 3:
			var off := perp * sin(float(i * 7 + j * 13)) * (10.0 + 22.0 * sn) * k
			draw_circle(trail[i].pos + off, (1.5 + 3.5 * k) * (0.5 + 0.5 * sn), Color(INK, 0.35 * k))
	# 刀头光晕
	draw_circle(blade_pos, 10.0 + 16.0 * sn, Color(1, 1, 1, 0.12 + 0.22 * sn))
	draw_circle(blade_pos, 5.0 + 7.0 * sn, Color(1, 1, 1, 0.55 + 0.45 * sn))
	draw_circle(blade_pos, 3.5, Color(INK, 0.9))

func _arc_strip(center: Vector2, dir: Vector2, half: float, bow: float, max_w: float, color: Color) -> void:
	# 真正弧形带：沿刀路方向的弯月弧，中间宽两端收尖，绝不拉直成柱
	var perp := Vector2(-dir.y, dir.x)
	var steps := 28
	var prev := Vector2.ZERO
	for i in range(steps + 1):
		var f := -1.0 + 2.0 * float(i) / steps
		var pt: Vector2 = center + dir * half * f + perp * bow * (1.0 - f * f)
		if i > 0:
			var taper := pow(maxf(0.0, 1.0 - absf(f)), 0.55)
			var w := maxf(0.8, max_w * taper)
			var c := color
			c.a *= 0.25 + 0.75 * taper
			draw_line(prev, pt, c, w, true)
		prev = pt

func _draw_slash_arc(sl: Dictionary) -> void:
	# 切中瞬间弧光：弯月形墨弧跟随刀路方向，多层残影向后错开
	var a: float = clampf(sl.alpha, 0.0, 1.0)
	var sn: float = clampf(sl.get("speed", 900.0) / 1600.0, 0.25, 1.0)
	var dir: Vector2 = sl.get("dir", Vector2.RIGHT)
	var perp := Vector2(-dir.y, dir.x)
	var half: float = 330.0 * sl.scale * (0.8 + 0.35 * sn)
	var bow: float = 95.0 * sl.scale  # 弧弯曲量，凸向刀路侧前方
	# 残影弧：沿刀路反方向+侧向错开，逐层渐淡
	for g in range(3, 0, -1):
		var c: Vector2 = sl.pos - perp * 26.0 * g - dir * 14.0 * g
		_arc_strip(c, dir, half * (1.0 - g * 0.05), bow, 34.0 * a, Color(INK, a * (0.22 - g * 0.045)))
	# 主弧：墨晕/墨带/细白芯（白芯同弧弯曲收尖，不再是白色柱子）
	_arc_strip(sl.pos, dir, half, bow, 58.0 * (0.6 + 0.4 * a), Color(INK, a * 0.28))
	_arc_strip(sl.pos, dir, half, bow, 34.0 * (0.6 + 0.4 * a), Color(INK, a * 0.78))
	_arc_strip(sl.pos + perp * 4.0, dir, half * 0.96, bow, 11.0, Color(0.98, 0.97, 0.94, a * 0.75))
	_arc_strip(sl.pos + perp * 7.0, dir, half * 0.9, bow, 4.0, Color(1, 1, 1, a * 0.9))
	# 沿弧墨滴
	for i in 16:
		var f := -0.92 + i * 0.122
		var pt: Vector2 = sl.pos + dir * half * f + perp * (bow * (1.0 - f * f) + sin(f * 9.0) * 16.0)
		draw_circle(pt, (1.5 + 4.5 * (1.0 - absf(f))) * a, Color(INK, a * 0.75))

func _draw_brush_bar(center: Vector2, width: float, alpha: float) -> void:
	if tex.get("brush") == null:
		return
	draw_set_transform(center, 0, Vector2(1, 0.16))
	draw_texture_rect(tex.brush, Rect2(-width / 2, -width * 0.35, width, width * 0.7), false, Color(1, 1, 1, alpha))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

func _seal(rect: Rect2, text: String, text_size: int) -> void:
	draw_rect(rect, SEAL)
	draw_rect(rect.grow(-4), Color(PAPER, 0.9), false, 2.0)
	var lines := text.split("\n")
	for i in lines.size():
		draw_string(font, rect.position + Vector2(0, rect.size.y * (i + 1) / (lines.size() + 1) + text_size * 0.36),
			lines[i], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, text_size, PAPER)

func _draw_ui(size: Vector2) -> void:
	# 左上书法标题 + 分数（参考图式）
	if tex.get("title") != null:
		draw_texture_rect(tex.title, Rect2(28, 14, 300, 140), false)
	draw_string(font, Vector2(52, 196), "分数", HORIZONTAL_ALIGNMENT_LEFT, 120, 30, INK)
	draw_string(font, Vector2(48, 252), "%s" % _fmt(score), HORIZONTAL_ALIGNMENT_LEFT, 320, 58, INK)
	_draw_brush_bar(Vector2(190, 272), 300.0, 0.85)
	# 顶部笔刷进度条 + 时间
	_draw_brush_bar(Vector2(size.x / 2 - 60, 52), 430.0, 0.30)
	var frac := clampf(timer_left / ROUND_TIME, 0.0, 1.0)
	_draw_brush_bar(Vector2(size.x / 2 - 60 - 215.0 * (1.0 - frac), 52), 430.0 * frac, 0.92)
	var secs := maxi(0, int(ceil(timer_left)))
	draw_string(font, Vector2(size.x / 2 + 190, 66), "时间 00:%02d" % secs, HORIZONTAL_ALIGNMENT_LEFT, 220, 32, INK)
	# 右上连击（红字）
	if combo >= 2 and state == "play":
		draw_string(font, Vector2(size.x - 300, 196), "连击!", HORIZONTAL_ALIGNMENT_LEFT, 260, 56, SEAL)
		draw_string(font, Vector2(size.x - 250, 262), "x%d" % combo, HORIZONTAL_ALIGNMENT_LEFT, 200, 58, SEAL)
		_draw_brush_bar(Vector2(size.x - 190, 286), 220.0, 0.8)
	# 右下竖排 + 印章
	var verse := "一笔入魂"
	for i in verse.length():
		draw_string(font, Vector2(size.x - 66, 430 + i * 42), verse[i], HORIZONTAL_ALIGNMENT_LEFT, 50, 34, Color(INK, 0.85))
	_seal(Rect2(size.x - 122, 548, 54, 96), "墨\n斩", 36)
	# 左下生命（水果小图标）
	for i in HEARTS_MAX:
		var c := Vector2(58 + i * 66, size.y - 52)
		draw_arc(c, 27, 0, TAU, 36, Color(INK, 0.65), 3.0)
		if i < hearts:
			_draw_tex_centered(tex[TEX_WHOLE[i % 3]], c, 46.0, 0.0)
	# 底部笔刷横幅
	_draw_brush_bar(Vector2(size.x / 2 + 60, size.y - 46), 780.0, 0.95)
	draw_string(font, Vector2(size.x / 2 - 240, size.y - 32), "快速划切水果 · 避开炸弹",
		HORIZONTAL_ALIGNMENT_CENTER, 600, 32, PAPER)
	if state == "ready":
		_center_panel(size, "切水果", "挥动手臂切开  空格开始")
	elif state == "result":
		_center_panel(size, "得分 %s" % _fmt(score),
			"切中 %d  最高连击 x%d   空格再来一局" % [cut_count, max_combo])

func _fmt(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out

func _center_panel(size: Vector2, big: String, small: String) -> void:
	var rect := Rect2(size.x / 2 - 320, size.y / 2 - 130, 640, 260)
	draw_rect(rect, Color(PAPER, 0.90))
	draw_rect(rect, Color(INK, 0.75), false, 3.0)
	draw_rect(rect.grow(-9), Color(INK, 0.35), false, 1.5)
	draw_string(font, rect.position + Vector2(0, 118), big,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 72, INK)
	draw_string(font, rect.position + Vector2(0, 190), small,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 30, Color(INK, 0.75))
	_seal(Rect2(rect.position.x + rect.size.x - 76, rect.position.y + 18, 56, 56), "印", 36)
