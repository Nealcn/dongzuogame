extends Control
## 篮球运球（骨骼人影版，v30）：用摄像头验证页那套 13 点骨骼画「人影」+ 发光篮球 + 计数。
## 计数：摄像头手腕图像 y 的「下压→回弹」= 一次拍球（logic/bounce_detector.gd），左右独立。
## 状态：热身(0-9) → 达标(10-19) → 进阶(20-29) → 大师(30+)，每到整 10 个弹横幅 + 音效。
## 画面：不传视频帧——骨骼点（last_debug.points）直接画发光人影（躯干多边形 + 粗四肢 + 头
## + 骨架线），篮球用 detect_ball 的 x/y/r 画发光圈；两者同一套镜像映射，实时且零画面流。
## 操作：回车开始/再来一局、Esc 暂停/返回、鼠标左键=回车、右键=Esc（仅菜单）。
## 截图：--shot= --shot-frame= --autostart / --shot-state=ready|countin|play|result

const BounceDetectorScript := preload("res://logic/bounce_detector.gd")
const BallBounceScript := preload("res://logic/ball_bounce_detector.gd")

const COUNTIN_TIME := 3.0
const GOAL_STEP := 10
const STAT_NAMES := ["热身", "达标", "进阶", "大师"]

var font: Font
var font_regular: Font
var state := "ready"  # ready / countin / play / result
var state_t := 0.0
var t := 0.0
var paused := false
var count_total := 0
var count_left := 0
var count_right := 0
var best_score := 0
var round_time := 0.0
var status_idx := 0
var banner := ""
var banner_t := 0.0
var flash := 0.0
var perception: PerceptionClient
var input_router  # InputRouter 实例（约定 API，动态调用兼容同事并行实现）
var _router_session := -1
var cam_status: CameraStatus
var gesture: GestureNav
var sfx_player: AudioStreamPlayer
var detectors := {}
var ball_det  # BallBounceDetector：球落地 = 一次拍球（主计数判据）
var _dbg_last_at := -1.0
var _hand_flash := {"left": 0.0, "right": 0.0}
var _ball_squash := 0.0  # 拍球瞬间弹性（压扁/拉伸）
# 摄像头帧区（按 aspect fit 到屏幕，骨骼/球共用同一映射）
var _frame_dst := Rect2(0, 0, 1280, 720)
# 截图/调试参数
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
	best_score = ProfileStore.best_basketball()
	sfx_player = AudioStreamPlayer.new()
	add_child(sfx_player)
	detectors = {"left": BounceDetectorScript.new(), "right": BounceDetectorScript.new()}
	ball_det = BallBounceScript.new()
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
		_begin()
		state = "countin"
		state_t = 0.0

# ---------- 状态 ----------

func _status_color(i: int) -> Color:
	match i:
		1: return Palettes.BASKETBALL["gold"]
		2: return Palettes.BASKETBALL["orange"]
		3: return Palettes.BASKETBALL["purple"]
	return Palettes.BASKETBALL["pale"]

func _status_index() -> int:
	return mini(count_total / GOAL_STEP, STAT_NAMES.size() - 1)

func _begin() -> void:
	count_total = 0
	count_left = 0
	count_right = 0
	status_idx = 0
	banner = ""
	banner_t = 0.0
	flash = 0.0
	round_time = 0.0
	_dbg_last_at = -1.0
	paused = false
	for side in ["left", "right"]:
		detectors[side].reset()
		_hand_flash[side] = 0.0
	ball_det.reset()

func _end_round() -> void:
	if state == "result":
		return
	state = "result"
	state_t = 0.0
	if count_total > best_score:
		best_score = count_total
		ProfileStore.save_best_basketball(count_total)
	ProfileStore.record_session("basketball", round_time, round_time / 60.0 * 6.0)
	_play_sfx("success" if count_total > 0 else "star")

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
		"countin":
			_begin()
			state = "countin"
			state_t = 1.2
		"play":
			_begin()
			state = "play"
			count_total = 7
			count_left = 5
			count_right = 2
			round_time = 30.0
		"result":
			state = "result"
			count_total = 34
			count_left = 18
			count_right = 16
			status_idx = _status_index()
			best_score = maxi(best_score, 34)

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
		gesture.set_active(state == "ready" and not paused)
	_sync_router_session()
	if paused:
		queue_redraw()
		return
	state_t += delta
	if banner_t > 0.0:
		banner_t -= delta
	if flash > 0.0:
		flash = maxf(0.0, flash - delta * 1.5)
	for side in ["left", "right"]:
		_hand_flash[side] = maxf(0.0, float(_hand_flash[side]) - delta * 2.5)
	_ball_squash = maxf(0.0, _ball_squash - delta * 3.0)
	match state:
		"countin":
			if state_t >= COUNTIN_TIME:
				state = "play"
				state_t = 0.0
				round_time = 0.0
		"play":
			round_time += delta
			_update_detection()
	queue_redraw()

func _update_detection() -> void:
	if perception == null:
		return
	# --- 球弹跳计数（主判据）：球落地 = 一次拍球 ---
	var ball: Dictionary = perception.last_ball
	var ball_fresh := not ball.is_empty() \
		and perception.now_game() - perception.last_ball_at <= 0.35
	if ball_fresh:
		var by := float(ball.get("y", 0.5))
		var amp := clampf(0.06 * clampf(float(ball.get("r", 0.05)) * 2.0, 0.05, 0.12),
			0.03, 0.09)
		ball_det.configure(amp)
		if ball_det.feed(by, perception.last_ball_at):
			var side := _which_hand()
			if side == "left":
				count_left += 1
			else:
				count_right += 1
			_hand_flash[side] = 1.0
			_on_bounce(side)
	# --- 手腕下压（辅助信号）：只用于高亮提示，不计数 ---
	var dbg: Dictionary = perception.last_debug.get(0, {})
	if dbg.is_empty():
		return
	var at := float(dbg.get("at", -1.0))
	if at == _dbg_last_at:
		return
	_dbg_last_at = at
	var pts: PackedVector2Array = dbg.get("points", PackedVector2Array())
	if pts.size() < 13:
		return
	if perception.now_game() - at > 0.4:
		return
	var sh := (pts[1].y + pts[2].y) * 0.5
	var an := (pts[11].y + pts[12].y) * 0.5
	var body_h := clampf(an - sh, 0.25, 1.0)
	var wamp := clampf(0.09 * body_h, 0.045, 0.09)
	for side in ["left", "right"]:
		var d = detectors[side]
		d.configure(wamp)
		var idx := 5 if side == "left" else 6
		# 手腕相对肩（正值 = 手比肩低）
		if d.feed(pts[idx].y - sh, at):
			_hand_flash[side] = maxf(float(_hand_flash[side]), 0.8)


## 球靠近哪只手 → 这次拍球算左手还是右手
func _which_hand() -> String:
	if perception == null:
		return "right"
	var dbg: Dictionary = perception.last_debug.get(0, {})
	var pts: PackedVector2Array = dbg.get("points", PackedVector2Array())
	if pts.size() < 13:
		return "right"
	var ball: Dictionary = perception.last_ball
	if ball.is_empty():
		return "right"
	var bx := float(ball.get("x", 0.5))
	# 图像 x 是「画面左边为 0」，而骨骼 x 同样如此；距离近的一只手
	var dl := absf(pts[5].x - bx)
	var dr := absf(pts[6].x - bx)
	return "left" if dl < dr else "right"

func _on_bounce(_side: String) -> void:
	_ball_squash = 1.0  # 落地球体压扁回弹（squash & stretch）
	count_total = count_left + count_right
	_play_sfx("hit")
	if count_total > 0 and count_total % GOAL_STEP == 0:
		status_idx = _status_index()
		banner = "%s %d 个！" % [STAT_NAMES[status_idx], count_total]
		banner_t = 2.0
		flash = 1.0
		_play_sfx("success")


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

func _mouse_to_key(event: InputEventMouseButton) -> bool:
	var mk := 0
	if event.button_index == MOUSE_BUTTON_LEFT:
		mk = KEY_ENTER
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		mk = KEY_ESCAPE
	if mk == 0:
		return false
	if state == "play" and not paused:
		return true  # 游戏进行中鼠标不参与
	_send_key(mk)
	return true

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if not _mouse_to_key(event):
			return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var kc: int = event.keycode
	if paused:
		if kc == KEY_ESCAPE or kc == KEY_ENTER or kc == KEY_KP_ENTER:
			paused = false
		elif kc == KEY_B:
			paused = false
			_end_round()
		return
	match state:
		"ready":
			if kc in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_begin()
				state = "countin"
				state_t = 0.0
			elif kc == KEY_ESCAPE:
				get_tree().change_scene_to_file("res://home.tscn")
		"play":
			if kc == KEY_ESCAPE:
				paused = true
		"result":
			if kc in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_begin()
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

func _side_color(side: String) -> Color:
	# 美术方向：篮球模式左手青 / 右手橙
	return Palettes.BASKETBALL["cyan"] if side == "left" else Palettes.BASKETBALL["orange"]

func _to_screen(nx: float, ny: float) -> Vector2:
	return _frame_dst.position + Vector2((1.0 - nx) * _frame_dst.size.x,
		ny * _frame_dst.size.y)

func _cam_rect() -> Rect2:
	# 摄像头画面（宽高比来自 debug.aspect）等比 fit 到屏幕；骨骼/球同一映射
	var aspect := 4.0 / 3.0
	if perception != null:
		var dbg: Dictionary = perception.last_debug.get(0, {})
		if not dbg.is_empty():
			aspect = clampf(float(dbg.get("aspect", aspect)), 0.5, 2.5)
	var w := size.y * aspect
	var h := size.y
	if w > size.x:
		w = size.x
		h = w / aspect
	return Rect2((size.x - w) * 0.5, (size.y - h) * 0.5, w, h)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palettes.BASKETBALL["bg"])
	_frame_dst = _cam_rect()
	_draw_background()
	_draw_body()
	if state == "play" or state == "countin":
		_draw_glow()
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
	# 街头卡通训练场（美术方向）：球场蓝看台 + 木地板橙球场 + 奶油白球场线 + 篮架
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Palettes.BASKETBALL["navy"])
	for i in 7:
		var bx := w * 0.06 + i * w * 0.14
		draw_rect(Rect2(bx, h * 0.04, w * 0.09, h * 0.16), Color(Palettes.BASKETBALL["blue"], 0.18))
	var floor_y := h * 0.60
	draw_rect(Rect2(0, floor_y, w, h - floor_y), Palettes.BASKETBALL["orange"])
	for i in 16:
		var xx := w * i / 16.0
		draw_line(Vector2(xx, floor_y), Vector2(xx, h), Color(Palettes.BASKETBALL["gold"], 0.16), 2.0)
	var cream := Palettes.BASKETBALL["ice"]
	var court := Rect2(w * 0.06, floor_y + (h - floor_y) * 0.10, w * 0.88, (h - floor_y) * 0.86)
	draw_rect(court, Color(cream, 0.85), false, 5.0)
	draw_line(Vector2(w * 0.5, floor_y), Vector2(w * 0.5, h), Color(cream, 0.75), 4.0)
	draw_arc(Vector2(w * 0.5, floor_y + (h - floor_y) * 0.52), minf(w, h) * 0.13,
		0, TAU, 48, Color(cream, 0.8), 5.0)
	# 篮架：篮板 + 橙色篮圈 + 网
	var bb := Rect2(w * 0.5 - 86, h * 0.14, 172, 104)
	draw_rect(bb, Color(cream, 0.92))
	draw_rect(bb, Color(Palettes.BASKETBALL["blue"], 0.9), false, 6.0)
	draw_rect(Rect2(bb.position.x + 52, bb.position.y + 44, 68, 40),
		Color(Palettes.BASKETBALL["blue"], 0.9), false, 4.0)
	draw_line(Vector2(w * 0.5, bb.end.y + 6), Vector2(w * 0.5, floor_y),
		Color(Palettes.BASKETBALL["steel"], 0.8), 8.0)
	draw_arc(Vector2(w * 0.5, bb.end.y + 4), 40, 0, TAU, 32, Palettes.BASKETBALL["orange"], 7.0)
	for i in 5:
		var nx := w * 0.5 - 30 + i * 15
		draw_line(Vector2(nx, bb.end.y + 6), Vector2(w * 0.5 - 14 + i * 7, bb.end.y + 56),
			Color(cream, 0.55), 2.5)
	# 地面柔光（保留一点舞台感）
	for i in 4:
		draw_arc(Vector2(w * 0.5, h * 0.42), 120.0 + i * 62.0, 0, TAU, 64,
			Color(Palettes.BASKETBALL["cyan"], 0.06 * (1.0 - i / 5.0)), 3.0 + 2.0 * (1.0 - i / 4.0))

func _draw_body() -> void:
	# 像摄像头验证页那样画 13 点骨骼，再蒙一层发光人影（躯干 + 粗四肢 + 头）
	if perception == null:
		return
	var dbg: Dictionary = perception.last_debug.get(0, {})
	if dbg.is_empty():
		return
	if perception.now_game() - float(dbg.get("at", -99.0)) > 0.6:
		return
	var pts: PackedVector2Array = dbg.get("points", PackedVector2Array())
	if pts.size() < 13:
		return
	var p: Array = []
	for i in 13:
		p.append(_to_screen(pts[i].x, pts[i].y))
	var bh: float = _frame_dst.size.y
	var sil := Palettes.BASKETBALL["pale_cyan"]
	# 发光打底（宽、淡）+ 人影实体
	var parts: Array = [[1, 3, 0.040], [3, 5, 0.034], [2, 4, 0.040], [4, 6, 0.034],
		[7, 9, 0.050], [9, 11, 0.042], [8, 10, 0.050], [10, 12, 0.042]]
	for part in parts:
		var a: Vector2 = p[int(part[0])]
		var b: Vector2 = p[int(part[1])]
		var lw := bh * float(part[2])
		draw_line(a, b, Color(sil.r, sil.g, sil.b, 0.10), lw * 2.1, true)
		draw_line(a, b, Color(sil.r, sil.g, sil.b, 0.42), lw, true)
	# 躯干
	draw_colored_polygon(PackedVector2Array([p[1], p[2], p[8], p[7]]),
		Color(sil.r, sil.g, sil.b, 0.32))
	# 头
	draw_circle(p[0], bh * 0.050, Color(sil.r, sil.g, sil.b, 0.42))
	# 骨架线（盖在人影上；左青、右粉、中白）
	var links: Array = [[0, 1, 0], [0, 2, 0], [1, 2, 0], [1, 3, 1], [3, 5, 1],
		[2, 4, 2], [4, 6, 2], [1, 7, 1], [2, 8, 2], [7, 8, 0],
		[7, 9, 1], [9, 11, 1], [8, 10, 2], [10, 12, 2]]
	for link in links:
		var a2: Vector2 = p[int(link[0])]
		var b2: Vector2 = p[int(link[1])]
		var side := int(link[2])
		var col := Color(Palettes.BASKETBALL["pale_cyan"], 0.55) if side == 1 else \
			(Color(Palettes.BASKETBALL["orange"], 0.62) if side == 2 else Color(1, 1, 1, 0.35))
		draw_line(a2, b2, col, 2.5, true)
	# 关节
	for i in 13:
		draw_circle(p[i], 4.5, Color(Palettes.BASKETBALL["ice"], 0.75))

func _draw_glow() -> void:
	# 球发光（检测到才画）
	var ball_fresh := perception != null and not perception.last_ball.is_empty() \
		and float(perception.last_ball.get("conf", 0.0)) >= 0.3 \
		and perception.now_game() - perception.last_ball_at <= 0.35
	if ball_fresh:
		var b: Dictionary = perception.last_ball
		var p := _to_screen(float(b["x"]), float(b["y"]))
		var rr := maxf(18.0, float(b["r"]) * _frame_dst.size.x)
		_draw_ball(p, rr)
		_txt_c("球 %.2f" % float(b["conf"]), p.x, p.y + rr * 1.6 + 30,
			UIStyle.SIZE_CAPTION, Palettes.BASKETBALL["yellow"])
	# 手腕即时高亮（来自 pose 骨骼，不依赖画面流，反馈最快）
	if state == "play" and perception != null:
		var dbg: Dictionary = perception.last_debug.get(0, {})
		if not dbg.is_empty() and perception.now_game() - float(dbg.get("at", -99.0)) <= 0.4:
			var pts: PackedVector2Array = dbg.get("points", PackedVector2Array())
			if pts.size() >= 7:
				for side in ["left", "right"]:
					var idx := 5 if side == "left" else 6
					var sp := _to_screen(pts[idx].x, pts[idx].y)
					var col := _side_color(side)
					var fx := float(_hand_flash[side])
					draw_circle(sp, 10.0 + 8.0 * fx, Color(col.r, col.g, col.b, 0.5 + 0.4 * fx))
					if fx > 0.0:
						draw_arc(sp, 20.0 + 22.0 * (1.0 - fx), 0.0, TAU, 32,
							Color(col.r, col.g, col.b, fx), 4.0)

func _draw_ball(p: Vector2, r: float) -> void:
	# 卡通篮球：橙皮 + 球缝（竖/横/左右弧）+ 高光；拍球瞬间 squash & stretch
	var k := sin(clampf(_ball_squash, 0.0, 1.0) * PI)
	var sx := 1.0 + 0.22 * k
	var sy := 1.0 - 0.18 * k
	draw_circle(p, r * sx * 1.62, Color(Palettes.BASKETBALL["orange"], 0.08))
	draw_circle(p, r * sx * 1.3, Color(Palettes.BASKETBALL["orange"], 0.13))
	draw_arc(p, r * sx * 1.45, 0.0, TAU, 44, Color(Palettes.BASKETBALL["yellow"], 0.9), 4.0)
	draw_circle(p, r * sx, Palettes.BASKETBALL["orange"])
	draw_arc(p, r * sx, 0, TAU, 40, Color(Palettes.BASKETBALL["gold"], 0.9), maxf(2.0, r * 0.08))
	var seam := Color(Palettes.BASKETBALL["navy"], 0.85)
	var sw := maxf(1.5, r * 0.065)
	draw_line(p + Vector2(0, -r * sy), p + Vector2(0, r * sy), seam, sw)
	draw_line(p + Vector2(-r * sx, 0), p + Vector2(r * sx, 0), seam, sw)
	draw_arc(p + Vector2(-r * sx * 0.6, 0), r * 0.86 * sy, -1.05, 1.05, 20, seam, sw)
	draw_arc(p + Vector2(r * sx * 0.6, 0), r * 0.86 * sy, PI - 1.05, PI + 1.05, 20, seam, sw)
	draw_circle(p + Vector2(-r * sx * 0.38, -r * sy * 0.42), r * 0.2,
		Color(Palettes.BASKETBALL["ice"], 0.55))


func _hint_text() -> String:
	var no_ball := perception == null or perception.last_ball.is_empty() \
		or perception.now_game() - perception.last_ball_at > 0.5
	if no_ball:
		return "没看到篮球 · 把橙色篮球举到画面里"
	if count_total == 0:
		return "拍球落地一次算一个"
	if count_total % GOAL_STEP == 0:
		return "达标！继续拍下一个 %d" % GOAL_STEP
	return "继续拍 · 再拍 %d 个到下一档" % (GOAL_STEP - count_total % GOAL_STEP)

func _draw_hud() -> void:
	var w := size.x
	var h := size.y
	var safe := UIStyle.safe_rect(size)
	# 左上：计数主面板（按安全区锚定：基准 1280x720 时 safe 左上=(24,24)）
	_rect(Rect2(safe.position.x + 6, safe.position.y + 60, 440, 330),
		Color(Palettes.BASKETBALL["bg"], 0.78), 22,
		Color(Palettes.BASKETBALL["steel"], 0.5), 2)
	_txt("拍到", Vector2(safe.position.x + 34, safe.position.y + 104), UIStyle.SIZE_BODY, Palettes.BASKETBALL["pale"])
	var num_s := str(count_total)
	_txt(num_s, Vector2(safe.position.x + 34, safe.position.y + 216), 112, Palettes.BASKETBALL["gold"])
	var nw := font.get_string_size(num_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 112).x
	_txt("个", Vector2(safe.position.x + 34 + nw + 14, safe.position.y + 208), UIStyle.SIZE_TITLE, Palettes.BASKETBALL["pale"])
	draw_circle(Vector2(safe.position.x + 50, safe.position.y + 268), 10, Palettes.BASKETBALL["cyan"])
	_txt("左手  %d" % count_left, Vector2(safe.position.x + 72, safe.position.y + 278), UIStyle.SIZE_BODY, Palettes.BASKETBALL["cyan_soft"])
	draw_circle(Vector2(safe.position.x + 228, safe.position.y + 268), 10, Palettes.BASKETBALL["orange"])
	_txt("右手  %d" % count_right, Vector2(safe.position.x + 250, safe.position.y + 278), UIStyle.SIZE_BODY, Palettes.BASKETBALL["orange"])
	# 10 段进度
	var filled := count_total % GOAL_STEP
	if filled == 0 and count_total > 0:
		filled = GOAL_STEP
	for i in GOAL_STEP:
		var x := safe.position.x + 34.0 + i * 40.0
		draw_rect(Rect2(x, safe.position.y + 306, 30, 16),
			Palettes.BASKETBALL["yellow"] if i < filled else Palettes.BASKETBALL["navy"])
	_txt("第 %d 轮 · 每 %d 个达标" % [count_total / GOAL_STEP + 1, GOAL_STEP],
		Vector2(safe.position.x + 34, safe.position.y + 362), UIStyle.SIZE_CAPTION, Palettes.BASKETBALL["slate_blue"])
	# 右上：状态徽章
	var st_col := _status_color(status_idx)
	_rect(Rect2(safe.end.x - 276, safe.position.y + 76, 270, 84), Color(Palettes.BASKETBALL["bg"], 0.82), 18, st_col, 3)
	_txt("状态", Vector2(safe.end.x - 256, safe.position.y + 108), UIStyle.SIZE_CAPTION, Palettes.BASKETBALL["pale"])
	_txt(STAT_NAMES[status_idx], Vector2(safe.end.x - 256, safe.position.y + 144), UIStyle.SIZE_TITLE, st_col)
	# 底部提示
	var hint := _hint_text()
	var fs := UIStyle.SIZE_BODY
	var tw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_rect(Rect2(w * 0.5 - tw * 0.5 - 28, safe.end.y - 68, tw + 56, 46), Color(Palettes.BASKETBALL["bg"], 0.78), 23,
		Color(Palettes.BASKETBALL["steel"], 0.45), 2)
	_txt(hint, Vector2(w * 0.5 - tw * 0.5, safe.end.y - 36), fs, Palettes.BASKETBALL["ice"])
	# 骨骼状态（小字，右下）
	var small := ""
	if perception == null:
		small = "无感知"
	else:
		var dbg2: Dictionary = perception.last_debug.get(0, {})
		if dbg2.is_empty() or perception.now_game() - float(dbg2.get("at", -99.0)) > 0.6:
			small = "等待骨骼数据…"
	if small != "":
		_txt(small, Vector2(safe.end.x - 276, safe.end.y + 2), UIStyle.SIZE_CAPTION, Palettes.BASKETBALL["slate_blue"])
	# 达标横幅
	if banner_t > 0.0 and banner != "":
		var a := clampf(banner_t / 0.4, 0.0, 1.0)
		var bw := font.get_string_size(banner, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x
		_rect(Rect2(w * 0.5 - bw * 0.5 - 40, safe.position.y + 126, bw + 80, 104),
			Color(Palettes.BASKETBALL["navy"], 0.95 * a), 24, Color(UIStyle.FEEDBACK_PERFECT, a), 3)
		_txt_c(banner, w * 0.5, safe.position.y + 192, 64, Color(UIStyle.FEEDBACK_PERFECT, a))
	# 金边闪光
	if flash > 0.0:
		draw_rect(Rect2(0, 0, w, h), Color(UIStyle.FEEDBACK_PERFECT, 0.5 * clampf(flash, 0.0, 1.0)),
			false, 10.0)

func _draw_ready() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(Palettes.BASKETBALL["bg"], 0.62))
	var cx := size.x * 0.5
	var panel := Rect2(cx - 330, 90, 660, 520)
	_rect(panel, Color(Palettes.BASKETBALL["bg"], 0.92), 26, Color(Palettes.BASKETBALL["blue"], 0.5), 2)
	_txt_c("篮球运球", cx, panel.position.y + 78, UIStyle.SIZE_DISPLAY, Palettes.BASKETBALL["gold"])
	var y := panel.position.y + 136
	_txt_c("骨骼人影 · 发光篮球 · 球落地计数", cx, y, UIStyle.SIZE_BODY, Palettes.BASKETBALL["ice"])
	y += 46
	_txt_c("把橙色篮球放进画面，镜头会看到它", cx, y, UIStyle.SIZE_SECONDARY, Palettes.BASKETBALL["gold"])
	y += 34
	_txt_c("球落地一次算一个拍球（不用追着手看）", cx, y, UIStyle.SIZE_SECONDARY, Palettes.BASKETBALL["pale"])
	y += 34
	_txt_c("每拍 %d 个升一档：热身 → 达标 → 进阶 → 大师" % GOAL_STEP, cx, y,
		UIStyle.SIZE_SECONDARY, Palettes.BASKETBALL["gold"])
	y += 40
	_txt_c("最佳成绩 ★ %d 个" % best_score, cx, y, UIStyle.SIZE_BODY, Palettes.BASKETBALL["gold"])
	_txt_c("回车开始 · Esc 返回", cx, panel.end.y - 34, UIStyle.SIZE_SECONDARY, Palettes.BASKETBALL["pale"])

func _draw_countin() -> void:
	var n := int(ceil(COUNTIN_TIME - state_t))
	var txt := str(n) if n > 0 else "开始"
	_txt_c(txt, size.x * 0.5, size.y * 0.5 + 40, 160, Palettes.BASKETBALL["gold"])

func _draw_result() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(Palettes.BASKETBALL["bg"], 0.55))
	var cx := size.x * 0.5
	var panel := Rect2(cx - 280, 130, 560, 460)
	_rect(panel, Color(Palettes.BASKETBALL["bg"], 0.94), 26, Color(Palettes.BASKETBALL["blue"], 0.5), 2)
	_txt_c("结算", cx, panel.position.y + 76, UIStyle.SIZE_DISPLAY, Palettes.BASKETBALL["gold"])
	_txt_c("本局拍了 %d 个" % count_total, cx, panel.position.y + 152,
		UIStyle.SIZE_TITLE, Color.WHITE)
	_txt_c("左手 %d · 右手 %d" % [count_left, count_right], cx, panel.position.y + 206,
		UIStyle.SIZE_BODY, Palettes.BASKETBALL["ice"])
	_txt_c("最高状态 %s" % STAT_NAMES[status_idx], cx, panel.position.y + 252,
		UIStyle.SIZE_BODY, _status_color(status_idx))
	_txt_c("最佳成绩 ★ %d 个" % best_score, cx, panel.position.y + 320,
		UIStyle.SIZE_TITLE, Palettes.BASKETBALL["gold"])
	_txt_c("回车再来一局 · Esc 回准备页", cx, panel.end.y - 36,
		UIStyle.SIZE_SECONDARY, Palettes.BASKETBALL["pale"])

func _draw_pause() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(Palettes.BASKETBALL["bg"], 0.6))
	_txt_c(UIStyle.PAUSE_TITLE, size.x * 0.5, size.y * 0.5 - 20, UIStyle.SIZE_DISPLAY, Color.WHITE)
	_txt_c("Esc 继续 · B 结束并结算", size.x * 0.5, size.y * 0.5 + 34,
		UIStyle.SIZE_BODY, Palettes.BASKETBALL["ice"])
