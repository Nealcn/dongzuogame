extends Control
## 切水果（fruit-slice）：霓虹第一视角挥切玩法（v28）。
## 规则：10 颗心 + 120 秒倒计时；切水果加分，切炸弹扣心，漏切水果扣心；
## 心归 0 或时间到 → 结算。目标按所选曲目/难度的拍点生成
## （复用 data/rhythm_songs.json + RhythmData + ChartGenerator）。
## 输入：摄像头左右手腕轨迹（PerceptionClient.last_debug 的 13 点里 5/6 号，镜像到屏幕）。
## 操作：←→ 选歌、↑↓ 难度、回车开始/再来一局、Esc 返回/暂停；鼠标左键=回车、右键=Esc（仅菜单）。
## 截图：--shot=<path> --shot-frame=N --autostart / --shot-state=ready|countin|play|result

const RhythmDataScript := preload("res://data/rhythm_data.gd")
const ChartGeneratorScript := preload("res://logic/chart_generator.gd")

const ROUND_TIME := 120.0
const GRAVITY := 1500.0
const SLICE_SPEED := 300.0  # 手腕挥动最小速度 px/s
const SLICE_GRACE := 12.0   # 判定半径余量 px
const BOMB_CHANCE := 0.12
const COUNTIN_TIME := 3.2
const FRUIT_COLORS := [Palettes.FRUIT["red"], Palettes.FRUIT["orange"],
	Palettes.FRUIT["yellow"], Palettes.FRUIT["green"], Palettes.FRUIT["periwinkle"],
	Palettes.FRUIT["purple"]]

var font: Font
var font_regular: Font
var state := "ready"  # ready / countin / play / result
var state_t := 0.0
var t := 0.0
var paused := false
var song_idx := 0
var diff_idx := 1
var songs: Array = []
var diffs: Array = []
var chart: Dictionary = {}
var beat_times: Array = []
var beat_next := 0
var song_t := 0.0
var score := 0
var combo := 0
var max_combo := 0
var cut_count := 0
var timer_left := ROUND_TIME
var last_bomb_beat := -99
var best_score := 0
var perception: PerceptionClient
var input_router  # InputRouter 实例（约定 API，动态调用兼容同事并行实现）
var _router_session := -1
var cam_status: CameraStatus
var gesture: GestureNav
var bgm: AudioStreamPlayer
var sfx_player: AudioStreamPlayer
var rng := RandomNumberGenerator.new()
var objects: Array = []
var halves: Array = []
var bits: Array = []
var popups: Array = []
var wrist_prev := {}
var trails := {"left": [], "right": []}
var _dbg_last_at := -1.0
var _trails_t := 0.0
var _flash := 0.0
var shot_path := ""
var shot_frame := 240
var shot_frames := 0
var autostart := false
var shot_state := ""

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--shot-frame="):
			shot_frame = int(a.trim_prefix("--shot-frame="))
		elif a == "--autostart":
			autostart = true
		elif a.begins_with("--shot-state="):
			shot_state = a.trim_prefix("--shot-state=")
	font = load(UIStyle.FONT_BOLD_PATH)
	font_regular = load(UIStyle.FONT_REGULAR_PATH)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	songs = RhythmDataScript.songs()
	diffs = RhythmDataScript.difficulties()
	_load_best()
	bgm = AudioStreamPlayer.new()
	add_child(bgm)
	sfx_player = AudioStreamPlayer.new()
	add_child(sfx_player)
	rng.seed = 20261231
	PerceptionSupervisor.ensure(get_tree())
	if not OS.has_feature("web"):
		perception = PerceptionClient.new()
		add_child(perception)
		_bind_input_router()
	cam_status = CameraStatus.new()
	add_child(cam_status)
	cam_status.setup(perception, 1)
	gesture = GestureNav.new()
	add_child(gesture)
	gesture.setup(perception)
	gesture.set_active(perception != null)
	gesture.nav.connect(_on_gesture_nav)
	if shot_state != "":
		_force_shot_state(shot_state)
	elif autostart:
		_begin_round()
		state = "countin"
		state_t = 0.0

# ---------- 数据 ----------

func _load_best() -> void:
	best_score = ProfileStore.best_fruit()

func _build_chart() -> void:
	chart = ChartGeneratorScript.generate(songs[song_idx], diffs[diff_idx])
	beat_times = chart["beat_times"]
	beat_next = 0

func _begin_round() -> void:
	_build_chart()
	score = 0
	combo = 0
	max_combo = 0
	cut_count = 0
	timer_left = ROUND_TIME
	song_t = 0.0
	objects.clear()
	halves.clear()
	bits.clear()
	popups.clear()
	wrist_prev.clear()
	trails["left"].clear()
	trails["right"].clear()
	_dbg_last_at = -1.0
	_flash = 0.0
	last_bomb_beat = -99
	paused = false
	bgm.stream_paused = false
	bgm.stop()

func _start_play() -> void:
	state = "play"
	state_t = 0.0
	song_t = 0.0
	var path := "res://assets/audio/rhythm_%s_%s.ogg" % [
		songs[song_idx]["id"], diffs[diff_idx]["id"]]
	bgm.stream = load(path)
	bgm.volume_db = linear_to_db(clampf(GameSettings.music_volume / 100.0, 0.001, 1.0)) - 2.0
	bgm.play()

func _end_round() -> void:
	if state == "result":
		return
	state = "result"
	state_t = 0.0
	bgm.stop()
	_play_sfx("success" if score > 0 else "fail")
	if score > best_score:
		best_score = score
		ProfileStore.save_best_fruit(score)
	var played := maxf(0.0, ROUND_TIME - timer_left)
	ProfileStore.record_session("fruit", played, played / 60.0 * 5.0)

func _play_sfx(stream_name: String) -> void:
	var s: AudioStream = load("res://assets/audio/%s.ogg" % stream_name)
	if s == null:
		return
	sfx_player.stream = s
	sfx_player.volume_db = linear_to_db(clampf(GameSettings.sfx_volume / 100.0, 0.001, 1.0))
	sfx_player.play()

func _force_shot_state(st: String) -> void:
	state = st
	state_t = 0.0
	match st:
		"play":
			_begin_round()
			state = "play"
			for i in 4:
				_spawn_object(-1)
				var o: Dictionary = objects[objects.size() - 1]
				o["pos"] = Vector2(size.x * (0.25 + 0.16 * i), size.y * 0.45)
				o["vel"] = Vector2(0, 30)
			song_t = 3.0
			timer_left = 96.0
		"countin":
			_begin_round()
			state = "countin"
			state_t = 0.6
		"result":
			score = 1280
			max_combo = 15
			cut_count = 42
			timer_left = 34.0
			state = "result"

# ---------- 主循环 ----------

func _process(delta: float) -> void:
	t += delta
	if shot_path != "":
		shot_frames += 1
		if shot_frames >= shot_frame:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(shot_path)
			print("SHOT saved ", shot_path)
			get_tree().quit()
			return
	if gesture != null:
		gesture.set_active(state in ["ready", "result"] and not paused)
	_sync_router_session()
	if paused:
		queue_redraw()
		return
	state_t += delta
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 2.2)
	_update_effects(delta)
	match state:
		"countin":
			if state_t >= COUNTIN_TIME:
				_start_play()
		"play":
			_update_play(delta)
	queue_redraw()

func _update_play(delta: float) -> void:
	timer_left = maxf(0.0, timer_left - delta)
	song_t += delta
	_spawn_by_beat()
	_update_objects(delta)
	_process_slicing()
	if timer_left <= 0.0:
		_end_round()

func _spawn_by_beat() -> void:
	while beat_next < beat_times.size() and float(beat_times[beat_next]) <= song_t:
		var idx := beat_next
		beat_next += 1
		if idx < 4:
			continue  # 前 4 拍留白
		if String(diffs[diff_idx]["id"]) == "easy" and idx % 2 != 0:
			continue  # 简单：隔拍生成
		if objects.size() >= 24:
			continue
		_spawn_object(idx)

func _spawn_object(beat_idx := -1) -> void:
	var bomb := false
	if beat_idx >= 0 and rng.randf() < BOMB_CHANCE and beat_idx - last_bomb_beat > 4:
		bomb = true
		last_bomb_beat = beat_idx
	var w := size.x
	var h := size.y
	var x := rng.randf_range(w * 0.16, w * 0.84)
	var kind := rng.randi_range(0, 3)  # 0 苹果 / 1 橙子 / 2 柠檬 / 3 西瓜片（独立轮廓）
	if bomb:
		kind = 0
	objects.append({
		"pos": Vector2(x, h + 46.0),
		"vel": Vector2((w * 0.5 - x) * 0.32 + rng.randf_range(-110.0, 110.0),
			-rng.randf_range(1180.0, 1420.0)),
		"r": rng.randf_range(40.0, 52.0),
		"bomb": bomb,
		"kind": kind,
		"color": FRUIT_COLORS[kind],
	})

func _update_objects(delta: float) -> void:
	for i in range(objects.size() - 1, -1, -1):
		var o: Dictionary = objects[i]
		var v: Vector2 = o["vel"]
		v.y += GRAVITY * delta
		o["vel"] = v
		var p: Vector2 = o["pos"]
		p += v * delta
		o["pos"] = p
		if p.y > size.y + 140.0 or p.x < -140.0 or p.x > size.x + 140.0:
			objects.remove_at(i)
			if not o["bomb"]:
				_miss_fruit()

func _miss_fruit() -> void:
	# 无生命机制：漏切只清零连击（分数/时间不变、不结束；OpenSpec fruit-slice）
	combo = 0
	_flash = 0.35
	_push_popup("漏掉了", Vector2(size.x * 0.5, size.y * 0.38), UIStyle.FEEDBACK_MISS)

func _process_slicing() -> void:
	if perception == null:
		return
	var dbg: Dictionary = perception.last_debug.get(0, {})
	var at := float(dbg.get("at", -1.0))
	if dbg.is_empty() or at == _dbg_last_at:
		return
	_dbg_last_at = at
	var pts: PackedVector2Array = dbg.get("points", PackedVector2Array())
	if pts.size() < 7:
		return
	var now := perception.now_game()
	if now - at > 0.35:
		return  # 数据过期：不切
	var dt := 1.0 / 30.0
	var w := size
	var wrists := {
		"left": Vector2((1.0 - pts[5].x) * w.x, pts[5].y * w.y),
		"right": Vector2((1.0 - pts[6].x) * w.x, pts[6].y * w.y),
	}
	for side in ["left", "right"]:
		var cur: Vector2 = wrists[side]
		if wrist_prev.has(side):
			var a: Vector2 = wrist_prev[side]
			var d := a.distance_to(cur)
			if d > 1.0 and d / dt >= SLICE_SPEED:
				_slice_segment(a, cur)
		wrist_prev[side] = cur
		var tr: Array = trails[side]
		tr.append(cur)
		if tr.size() > 14:
			tr.pop_front()

func _slice_segment(a: Vector2, b: Vector2) -> void:
	for i in range(objects.size() - 1, -1, -1):
		var o: Dictionary = objects[i]
		var c: Vector2 = o["pos"]
		var q := Geometry2D.get_closest_point_to_segment(c, a, b)
		if c.distance_to(q) <= float(o["r"]) + SLICE_GRACE:
			objects.remove_at(i)
			_hit_object(o)

func _hit_object(o: Dictionary) -> void:
	var p: Vector2 = o["pos"]
	if o["bomb"]:
		# 无生命机制：炸弹只清零连击（分数/时间不变、不结束）
		combo = 0
		_flash = 0.6
		_play_sfx("fail")
		_push_popup("炸弹！", p, UIStyle.FEEDBACK_MISS)
	else:
		combo += 1
		max_combo = maxi(max_combo, combo)
		var gain := 10 + combo * 2
		score += gain
		cut_count += 1
		_play_sfx("star" if combo % 4 == 0 else "hit")
		_push_popup("+%d" % gain, p, UIStyle.FEEDBACK_PERFECT)
		_spawn_halves(o)
		_spawn_bits(o)

func _spawn_halves(o: Dictionary) -> void:
	for sgn in [-1.0, 1.0]:
		halves.append({
			"pos": o["pos"] + Vector2(0, sgn * 8.0),
			"vel": o["vel"] + Vector2(sgn * 130.0, -70.0),
			"r": o["r"], "color": o["color"], "kind": int(o.get("kind", 0)),
			"ang": 0.0 if sgn < 0 else PI, "life": 0.9,
		})

func _spawn_bits(o: Dictionary) -> void:
	for i in 10:
		var ang := rng.randf_range(0.0, TAU)
		var sp := rng.randf_range(120.0, 360.0)
		bits.append({"pos": o["pos"],
			"vel": Vector2(cos(ang), sin(ang)) * sp - Vector2(0, 120),
			"color": o["color"], "size": rng.randf_range(3.0, 7.0),
			"life": 0.5, "life0": 0.5})

func _push_popup(text: String, pos: Vector2, color: Color) -> void:
	popups.append({"text": text, "pos": pos + Vector2(0, -40), "color": color, "life": UIStyle.FEEDBACK_SMALL_POPUP_DURATION})

func _update_effects(delta: float) -> void:
	for i in range(halves.size() - 1, -1, -1):
		var h: Dictionary = halves[i]
		var hv: Vector2 = h["vel"]
		hv.y += 1400.0 * delta
		h["vel"] = hv
		var hp: Vector2 = h["pos"]
		hp += hv * delta
		h["pos"] = hp
		h["ang"] = float(h["ang"]) + 1.2 * delta
		h["life"] = float(h["life"]) - delta
		if float(h["life"]) <= 0.0:
			halves.remove_at(i)
	for i in range(bits.size() - 1, -1, -1):
		var b: Dictionary = bits[i]
		var bv: Vector2 = b["vel"]
		bv.y += 900.0 * delta
		b["vel"] = bv
		var bp: Vector2 = b["pos"]
		bp += bv * delta
		b["pos"] = bp
		b["life"] = float(b["life"]) - delta
		if float(b["life"]) <= 0.0:
			bits.remove_at(i)
	for i in range(popups.size() - 1, -1, -1):
		var pp: Dictionary = popups[i]
		var ppos: Vector2 = pp["pos"]
		pp["pos"] = ppos - Vector2(0, 46.0 * delta)
		pp["life"] = float(pp["life"]) - delta
		if float(pp["life"]) <= 0.0:
			popups.remove_at(i)


# InputRouter 收口（OpenSpec 3.2/3.3）：动作事件只经路由消费，不再直连感知信号。
# session_active 只表达「正式判定开关」；非 play 时路由仍转发手势导航/PAUSE 等
# 控制事件，本场景原有状态守卫不变，故菜单手势与暂停恢复行为与改前等价。
# min_confidence=0 为默认不过滤（置信度过滤可配置，暂不启用以免改变判定）。
func _bind_input_router() -> void:
	input_router = InputRouter.new()
	input_router.min_confidence = 0.0
	input_router.bind(perception)
	input_router.action_event.connect(_on_perception_event)
	_router_session = -1
	_sync_router_session()

func _sync_router_session() -> void:
	if input_router == null:
		return
	var on := 1 if state == "play" and not paused else 0
	if on != _router_session:
		_router_session = on
		input_router.set_session_active(on == 1)

func _on_perception_event(action_name: String, _amplitude: float, _t_event: float, pid: int) -> void:
	if gesture != null and gesture.active:
		gesture.feed_event(action_name, pid)

func _on_gesture_nav(action: String) -> void:
	match action:
		"left": _send_key(KEY_LEFT)
		"right": _send_key(KEY_RIGHT)
		"confirm": _send_key(KEY_ENTER)
		"back": _send_key(KEY_ESCAPE)

func _send_key(kc: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = kc
	ev.physical_keycode = kc
	ev.pressed = true
	_unhandled_input(ev)

# ---------- 输入 ----------

func _neon_entry_rect() -> Rect2:
	# 准备页「霓虹版」入口按钮命中区（与 _draw_ready 中绘制一致）
	return Rect2(size.x * 0.5 - 250, 486, 500, 44)


func _mouse_to_key(event: InputEventMouseButton) -> bool:
	# 鼠标只用于菜单：左键 = 回车、右键 = Esc；游戏进行中（未暂停）忽略
	var mk := 0
	if event.button_index == MOUSE_BUTTON_LEFT:
		mk = KEY_ENTER
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		mk = KEY_ESCAPE
	if mk == 0:
		return false
	if state == "play" and not paused:
		return true
	_send_key(mk)
	return true

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		# 准备页点击「霓虹版」入口 → 独立场景（线上 WarmingFUN 双刀版式；主玩法不变）
		if event.button_index == MOUSE_BUTTON_LEFT and state == "ready" \
				and _neon_entry_rect().has_point(event.position):
			get_tree().change_scene_to_file("res://neon_fruit_demo.tscn")
			return
		if not _mouse_to_key(event):
			return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var kc: int = event.keycode
	if paused:
		if kc == KEY_ESCAPE or kc == KEY_ENTER or kc == KEY_KP_ENTER:
			paused = false
			bgm.stream_paused = false
		elif kc == KEY_B:
			paused = false
			bgm.stream_paused = false
			bgm.stop()
			state = "ready"
		return
	match state:
		"ready":
			if kc in [KEY_LEFT, KEY_A]:
				song_idx = (song_idx + songs.size() - 1) % songs.size()
			elif kc in [KEY_RIGHT, KEY_D]:
				song_idx = (song_idx + 1) % songs.size()
			elif kc in [KEY_UP, KEY_W]:
				diff_idx = (diff_idx + diffs.size() - 1) % diffs.size()
			elif kc in [KEY_DOWN, KEY_S]:
				diff_idx = (diff_idx + 1) % diffs.size()
			elif kc in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_begin_round()
				state = "countin"
				state_t = 0.0
			elif kc == KEY_N:
				# 切水果 → 霓虹版入口（线上 WarmingFUN 双刀版式，独立场景）
				get_tree().change_scene_to_file("res://neon_fruit_demo.tscn")
			elif kc == KEY_ESCAPE:
				get_tree().change_scene_to_file("res://home.tscn")
		"play":
			if kc == KEY_ESCAPE:
				paused = true
				bgm.stream_paused = true
		"result":
			if kc in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_begin_round()
				state = "countin"
				state_t = 0.0
			elif kc == KEY_ESCAPE:
				state = "ready"
	queue_redraw()

# ---------- 绘制 ----------

func _rect(r: Rect2, c: Color, rad: int = 16, border: Color = Color.TRANSPARENT,
		bw: int = 0) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(rad)
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	draw_style_box(s, r)

func _txt(t2: String, p: Vector2, sz: int, c: Color = Color.WHITE) -> void:
	draw_string(font, p, t2, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, c)

func _txt_c(t2: String, cx: float, y: float, sz: int, c: Color = Color.WHITE) -> void:
	var w := font.get_string_size(t2, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	_txt(t2, Vector2(cx - w / 2.0, y), sz, c)

func _draw() -> void:
	_draw_background()
	for h in halves:
		_draw_half(h)
	for o in objects:
		_draw_object(o)
	for b in bits:
		var a := clampf(float(b["life"]) / float(b["life0"]), 0.0, 1.0)
		var bc: Color = b["color"]
		draw_circle(b["pos"], float(b["size"]) * a, Color(bc.r, bc.g, bc.b, a))
	_draw_cursors()
	for pp in popups:
		var pcol: Color = pp["color"]
		var fade := clampf(float(pp["life"]) / UIStyle.FEEDBACK_SMALL_POPUP_DURATION, 0.0, 1.0)
		_txt_c(pp["text"], float(pp["pos"].x), float(pp["pos"].y), UIStyle.SIZE_BODY,
			Color(pcol.r, pcol.g, pcol.b, fade))
	if _flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size),
			Color(Palettes.FRUIT["red"], 0.22 * clampf(_flash, 0.0, 1.0)))
	if state == "play" or state == "countin":
		_draw_hud()
	match state:
		"ready":
			_draw_ready()
		"countin":
			_draw_countin()
		"result":
			_draw_result()
	if paused:
		_draw_pause()

func _draw_background() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Palettes.FRUIT["bg"])
	var c := Vector2(w * 0.5, h * 0.42)
	for i in 10:
		var rr := 120.0 + i * 62.0
		var k := float(i) / 9.0
		var col := Palettes.FRUIT["cyan"].lerp(Palettes.FRUIT["magenta"], k)
		draw_arc(c, rr, 0, TAU, 64, Color(col.r, col.g, col.b, 0.20 * (1.0 - k * 0.55)),
			3.0 + 2.0 * (1.0 - k))
	draw_line(Vector2(0, h * 0.92), Vector2(w * 0.5 - 30, h * 0.42),
		Color(Palettes.FRUIT["cyan"], 0.35), 3.0)
	draw_line(Vector2(w, h * 0.92), Vector2(w * 0.5 + 30, h * 0.42),
		Color(Palettes.FRUIT["magenta"], 0.35), 3.0)

func _draw_object(o: Dictionary) -> void:
	var p: Vector2 = o["pos"]
	var r := float(o["r"])
	if o["bomb"]:
		# 炸弹：黑铁球体 + 高光 + 红环 + 引线火花
		draw_circle(p, r, Palettes.FRUIT["slate"])
		draw_circle(p + Vector2(-r * 0.3, -r * 0.32), r * 0.3, Color(Palettes.FRUIT["pale"], 0.35))
		draw_arc(p, r, 0, TAU, 40, Palettes.FRUIT["red"], 6.0)
		draw_arc(p, r * 0.58, 0, TAU, 32, Color(Palettes.FRUIT["red"], 0.75), 3.0)
		draw_line(p + Vector2(0, -r), p + Vector2(r * 0.35, -r * 1.35), Palettes.FRUIT["pale"], 4.0)
		draw_circle(p + Vector2(r * 0.38, -r * 1.4), maxf(3.0, r * 0.12), Palettes.FRUIT["yellow"])
		_txt_c("!", p.x, p.y + r * 0.34, int(r * 1.3), Palettes.FRUIT["red"])
	else:
		_draw_fruit(p, r, int(o.get("kind", 0)), o["color"])

func _semi_pts(p: Vector2, r: float, ang := 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 15:
		var a := ang + PI * float(i) / 14.0
		pts.append(p + Vector2(cos(a), sin(a)) * r)
	pts.append(p)
	return pts

func _draw_fruit(p: Vector2, r: float, kind: int, col: Color) -> void:
	var flesh := Color(col.r, col.g, col.b, 0.95)
	var leaf := Palettes.FRUIT["green_soft"]
	match kind:
		0:  # 苹果：双圆 + 顶部凹口 + 叶
			draw_circle(p + Vector2(-r * 0.28, 0), r * 0.82, flesh)
			draw_circle(p + Vector2(r * 0.28, 0), r * 0.82, flesh)
			draw_circle(p, r * 0.86, flesh)
			draw_circle(p + Vector2(-r * 0.34, -r * 0.38), r * 0.16, Color(1, 1, 1, 0.55))
			draw_line(p + Vector2(0, -r * 0.75), p + Vector2(r * 0.10, -r * 1.22), leaf, 5.0)
			draw_colored_polygon(PackedVector2Array([p + Vector2(r * 0.10, -r * 1.18),
				p + Vector2(r * 0.52, -r * 1.34), p + Vector2(r * 0.32, -r * 0.94)]),
				Color(leaf, 0.9))
		1:  # 橙子：圆 + 瓣纹 + 叶
			draw_circle(p, r, flesh)
			draw_arc(p, r, 0, TAU, 40, Color(1, 1, 1, 0.5), 3.0)
			for i in 5:
				var a := -PI * 0.5 + (i - 2) * 0.42
				draw_line(p + Vector2(cos(a), sin(a)) * r * 0.22,
					p + Vector2(cos(a), sin(a)) * r * 0.86,
					Color(Palettes.FRUIT["yellow"], 0.5), 2.5)
			draw_circle(p + Vector2(-r * 0.32, -r * 0.34), r * 0.16, Color(1, 1, 1, 0.55))
			draw_line(p + Vector2(0, -r), p + Vector2(r * 0.14, -r * 1.3), leaf, 5.0)
			draw_colored_polygon(PackedVector2Array([p + Vector2(r * 0.14, -r * 1.27),
				p + Vector2(r * 0.52, -r * 1.4), p + Vector2(r * 0.34, -r * 1.0)]),
				Color(leaf, 0.9))
		2:  # 柠檬：椭圆 + 两端小凸 + 叶
			draw_set_transform(p, 0.0, Vector2(1.2, 0.78))
			draw_circle(Vector2.ZERO, r * 0.82, flesh)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			draw_circle(p + Vector2(-r * 1.02, 0), r * 0.15, flesh)
			draw_circle(p + Vector2(r * 1.02, 0), r * 0.15, flesh)
			draw_circle(p + Vector2(-r * 0.35, -r * 0.26), r * 0.14, Color(1, 1, 1, 0.55))
			draw_line(p + Vector2(0, -r * 0.62), p + Vector2(r * 0.14, -r * 1.04), leaf, 4.0)
		_:  # 西瓜片：绿皮半圆 + 红瓤 + 籽
			draw_colored_polygon(_semi_pts(p, r), Palettes.FRUIT["green"])
			draw_colored_polygon(_semi_pts(p, r * 0.82), Palettes.FRUIT["red"])
			for k in 4:
				draw_circle(p + Vector2(-r * 0.42 + k * r * 0.28, -r * 0.34 - (k % 2) * r * 0.16),
					maxf(2.0, r * 0.055), Palettes.FRUIT["bg"])

func _draw_half(h: Dictionary) -> void:
	var pts := PackedVector2Array()
	var ang := float(h["ang"])
	var r := float(h["r"])
	var p: Vector2 = h["pos"]
	for i in 13:
		var a := ang + PI * float(i) / 12.0
		pts.append(p + Vector2(cos(a), sin(a)) * r)
	pts.append(p)
	var col: Color = h["color"]
	var fade := clampf(float(h["life"]) / 0.9, 0.0, 1.0)
	var kind := int(h.get("kind", 0))
	draw_colored_polygon(pts, Color(col.r, col.g, col.b, fade * 0.95))
	# 切面：果肉 + 籽 + 高光边（西瓜切面红瓤）
	if kind == 3:
		var inner := PackedVector2Array()
		for i in 13:
			var a2 := ang + PI * float(i) / 12.0
			inner.append(p + Vector2(cos(a2), sin(a2)) * r * 0.78)
		inner.append(p)
		draw_colored_polygon(inner, Color(Palettes.FRUIT["red"], fade))
	for k in 3:
		var a3 := ang + PI * (0.3 + 0.2 * k)
		draw_circle(p + Vector2(cos(a3), sin(a3)) * r * 0.52, maxf(2.0, r * 0.06),
			Color(Palettes.FRUIT["bg"], fade * 0.9))
	draw_arc(p, r * 0.92, ang + 0.08, ang + PI - 0.08, 16, Color(1, 1, 1, fade * 0.35), 4.0)

func _draw_cursors() -> void:
	for side in ["left", "right"]:
		var tr: Array = trails[side]
		if tr.is_empty():
			continue
		var col := Palettes.FRUIT["cyan"] if side == "left" else Palettes.FRUIT["magenta"]
		for i in range(1, tr.size()):
			var a := float(i) / float(tr.size())
			# 刀光：冰青外辉光 + 冰白内刃
			draw_line(tr[i - 1], tr[i], Color(col.r, col.g, col.b, 0.30 * a), 12.0 * a + 3.0)
			draw_line(tr[i - 1], tr[i], Color(Palettes.FRUIT["ice"], 0.78 * a), 3.0 * a + 1.0)
		var p: Vector2 = tr[tr.size() - 1]
		draw_circle(p, 13.0, Color(col.r, col.g, col.b, 0.5))
		draw_circle(p, 7.0, Color(Palettes.FRUIT["ice"], 0.9))
		draw_arc(p, 22.0, 0, TAU, 32, Color(1, 1, 1, 0.5), 2.0)

func _draw_hud() -> void:
	var w := size.x
	var safe := UIStyle.safe_rect(size)
	_txt("★ %d" % score, Vector2(safe.position.x + 16, 126), UIStyle.SIZE_DISPLAY, Palettes.FRUIT["gold"])
	_txt("连击 x%d" % combo, Vector2(safe.position.x + 16, 164), UIStyle.SIZE_BODY, Palettes.FRUIT["ice"])
	var sec := int(ceil(timer_left))
	_txt_c("%d:%02d" % [sec / 60, sec % 60], w * 0.5, 82, UIStyle.SIZE_DISPLAY,
		Palettes.FRUIT["red"] if sec <= 10 else Color.WHITE)
	_txt_c("剩余时间", w * 0.5, 108, UIStyle.SIZE_CAPTION, Palettes.FRUIT["pale"])

func _draw_ready() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(Palettes.FRUIT["bg"], 0.55))
	var cx := size.x * 0.5
	var panel := Rect2(cx - 330, 96, 660, 520)
	_rect(panel, Color(Palettes.FRUIT["bg"], 0.92), 26, Color(Palettes.FRUIT["blue"], 0.5), 2)
	_txt_c("切水果", cx, panel.position.y + 76, UIStyle.SIZE_DISPLAY, Palettes.FRUIT["gold"])
	var y := panel.position.y + 128
	for i in songs.size():
		var mark := "▶ " if i == song_idx else "　 "
		_txt_c("%s%s · %s" % [mark, songs[i]["title"], songs[i]["style"]], cx, y,
			UIStyle.SIZE_BODY, Color(1, 1, 1) if i == song_idx else Palettes.FRUIT["pale"])
		y += 38
	y += 14
	var diff: Dictionary = diffs[diff_idx]
	var diff_line := ""
	for i in range(diffs.size()):
		diff_line += ("【%s】" % diffs[i]["label"]) if i == diff_idx else (" %s " % diffs[i]["label"])
	_txt_c("难度 %s · %d BPM" % [diff_line, int(diff["bpm"])], cx, y,
		UIStyle.SIZE_BODY, Palettes.FRUIT["ice"])
	y += 34
	_txt_c(String(diff["desc"]), cx, y, UIStyle.SIZE_SECONDARY, Palettes.FRUIT["pale"])
	y += 40
	_txt_c("规则：2 分钟 · 挥动手臂切水果 · 别切到炸弹（只断连击）", cx, y,
		UIStyle.SIZE_SECONDARY, Palettes.FRUIT["gold"])
	y += 34
	_txt_c("最佳成绩 ★ %d" % best_score, cx, y, UIStyle.SIZE_BODY, Palettes.FRUIT["gold"])
	# 霓虹版入口（独立场景：线上 WarmingFUN 双刀版式；主玩法不变）
	var er := _neon_entry_rect()
	_rect(er, Color(Palettes.FRUIT["cyan"], 0.16), 22, Color(Palettes.FRUIT["cyan"], 0.6), 2)
	_txt_c("N 霓虹版（线上 WarmingFUN 双刀版式）", cx, er.position.y + 29,
		UIStyle.SIZE_SECONDARY, Palettes.FRUIT["ice"])
	_txt_c("←→ 选歌 · ↑↓ 难度 · 回车开始 · N 霓虹版 · Esc 返回", cx, panel.end.y - 34,
		UIStyle.SIZE_SECONDARY, Palettes.FRUIT["pale"])

func _draw_countin() -> void:
	var n := 3 - int(state_t)
	var txt := str(n) if n > 0 else "开始"
	_txt_c(txt, size.x * 0.5, size.y * 0.5 + 40, 160, Palettes.FRUIT["gold"])

func _draw_result() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(Palettes.FRUIT["bg"], 0.5))
	var cx := size.x * 0.5
	var panel := Rect2(cx - 280, 140, 560, 440)
	_rect(panel, Color(Palettes.FRUIT["bg"], 0.94), 26, Color(Palettes.FRUIT["blue"], 0.5), 2)
	_txt_c("结算", cx, panel.position.y + 76, UIStyle.SIZE_DISPLAY, Palettes.FRUIT["gold"])
	_txt_c("分数 ★ %d" % score, cx, panel.position.y + 150, UIStyle.SIZE_TITLE, Color.WHITE)
	_txt_c("切中 %d 个 · 最高连击 x%d" % [cut_count, max_combo], cx,
		panel.position.y + 200, UIStyle.SIZE_BODY, Palettes.FRUIT["ice"])
	_txt_c("最佳成绩 ★ %d" % best_score, cx, panel.position.y + 300,
		UIStyle.SIZE_TITLE, Palettes.FRUIT["gold"])
	_txt_c("回车再来一局 · Esc 回准备页", cx, panel.end.y - 36,
		UIStyle.SIZE_SECONDARY, Palettes.FRUIT["pale"])

func _draw_pause() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(Palettes.FRUIT["bg"], 0.6))
	_txt_c(UIStyle.PAUSE_TITLE, size.x * 0.5, size.y * 0.5 - 10, UIStyle.SIZE_DISPLAY, Color.WHITE)
	_txt_c("Esc 继续 · B 回准备页", size.x * 0.5, size.y * 0.5 + 40,
		UIStyle.SIZE_BODY, Palettes.FRUIT["ice"])
