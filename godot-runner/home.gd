extends Control
## 通用首页（v31，C 电视大屏式 + A 顶部数据条）：启动入口
## 账号区读 user://profile.json（缺失写默认值）；游戏卡最佳成绩读现有存档
## （跑酷 user://best.json / 律动 user://rhythm_best.json）。
## 键盘：←→ 选择、↑↓ 在游戏行/底部入口行间切换、回车进入；
## 篮球/太极锁定提示；成就/周报占位页；设置共用 runner 的静态设置状态
## 与 user://settings.json（同一份现有设置，进游戏即生效）。
## 用法: --shot=/path/out.png [--shot-focus=N] [--record-v31]


var font: Font
var font_regular: Font
var profile := {}
var best_runner := 0
var best_rhythm := 0
var best_fruit := 0
var best_basketball := 0
var focus := 0        # 首页焦点：0 体感跑酷 / 1 音乐律动 / 2 更多
var more_idx := 0     # 「更多」页焦点：0 档案 / 1 成就 / 2 周报 / 3 设置
var _cam_key := ""    # 摄像头状态缓存（变化时才重绘）
var _hits: Array = []  # 鼠标命中区：{rect, kind, id}，_draw 时登记
var _hover := Vector2(-99, -99)  # 鼠标位置（悬停高亮用）
var page := ""        # "" 首页 / "achieve" / "report" / "settings"
var settings_idx := 0
var toast := ""
var toast_t := 0.0
var log_msg := ""  # 设置页日志导出结果提示
var shake_t := 0.0
var shot_path := ""
var record_v31 := false
var demo_profile := false
var profiles: Array = []
var profile_idx := 0
const PROFILE_NAMES := ["家人", "孩子", "爸爸", "妈妈", "爷爷", "奶奶"]
var perception: PerceptionClient
var input_router  # InputRouter 实例（约定 API，动态调用兼容同事并行实现）
var _router_session := -1
var gesture: GestureNav
var demo_gesture := ""
var rec_t := 0.0
var rec_stage := 0

const BG := Color(0.949, 0.953, 0.961)
const CARD := Color.WHITE
const INK := Color(0.133, 0.149, 0.169)
const MUTED := Color(0.478, 0.51, 0.557)
const LINE := Color(0.878, 0.89, 0.902)
const ACCENT := Color(0.357, 0.486, 0.6)

# name, desc, cover color, locked, motif id, scene
const GAMES := [
	["体感跑酷", "全身动作躲避障碍\n跳跃下蹲左右摘星", Color(0.42, 0.62, 0.55), false, 0, "res://runner3d.tscn"],
	["音乐律动跟练", "踩点踏步跟拍节奏\n四方位手部触碰", Color(0.45, 0.47, 0.65), false, 1, "res://rhythm.tscn"],
	["篮球运球", "左右手运球与变向\n球感和协调训练", Color(0.72, 0.5, 0.38), false, 2, "res://basketball.tscn"],
	["太极八段锦", "慢动作跟练修身养性\n适合全家一起练", Color(0.52, 0.6, 0.52), true, 3, ""],
	["切水果", "挥动手臂切开飞起的目标\n别切到炸弹", Color(0.72, 0.32, 0.36), false, 4, "res://fruit_slice.tscn"],
]
# 首页滚轮：条目顺序（-1 = 「更多」卡；其余指向 GAMES 下标）
const WHEEL := [0, 1, 4, -1, 2, 3]
const WHEEL_SIZE := 6
const ENTRIES := ["档案", "成就", "周报", "设置"]
const SETTINGS_ROWS := 15  # 设置页行数（含末尾「关闭」）
const PROFILE_DEFAULT := {"name": "Neal", "level": 1, "history": {}, "unlocked": []}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--shot-focus="):
			focus = clampi(int(a.trim_prefix("--shot-focus=")), 0, WHEEL_SIZE - 1)
		elif a == "--record-v31":
			record_v31 = true
		elif a == "--record-latest":
			# 全流程录制驱动挂 root，跨场景存活（tools/dev/record_latest.gd）
			var driver: Node = load("res://tools/dev/record_latest.gd").new()
			get_tree().root.add_child.call_deferred(driver)
		elif a.begins_with("--shot-page="):
			page = a.trim_prefix("--shot-page=")
		elif a == "--demo-profile":
			demo_profile = true
		elif a.begins_with("--demo-gesture="):
			demo_gesture = a.trim_prefix("--demo-gesture=")
		elif a == "--demo-profiles":
			demo_profile = true
			page = "profiles"
		elif a == "--ink-fruit":
			# 隐藏入口：水墨切水果 Demo（独立场景，不影响现版本）
			get_tree().change_scene_to_file.call_deferred("res://ink_fruit_demo.tscn")
			return
		elif a == "--neon-fruit":
			# 隐藏入口：霓虹切水果 Demo（独立场景，不影响现版本）
			get_tree().change_scene_to_file.call_deferred("res://neon_fruit_demo.tscn")
			return
	font = load(UIStyle.FONT_BOLD_PATH)
	font_regular = load(UIStyle.FONT_REGULAR_PATH)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_load_profile()
	_load_bests()
	_load_settings()
	GameLog.ensure(get_tree())  # 日志单例：启动头 + 帧率异常监测
	PerceptionSupervisor.ensure(get_tree())  # 首页即拉起感知，进游戏已就绪
	# 手势导航：举左/右手移动、双手上举确认、交叉双臂返回（键盘并存）
	if not OS.has_feature("web"):
		perception = PerceptionClient.new()
		add_child(perception)
		_bind_input_router()
	gesture = GestureNav.new()
	add_child(gesture)
	gesture.setup(perception)
	gesture.set_active(perception != null)  # Web 无 UDP 不显示手势条
	gesture.nav.connect(_on_gesture_nav)
	if demo_gesture != "":
		gesture.demo_candidate(demo_gesture, 0.65)
	if shot_path != "":
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot_path)
		get_tree().quit()

func _load_profile() -> void:
	profile = ProfileStore.load_profile()
	profiles = ProfileStore.list_profiles()
	for i in range(profiles.size()):
		if profiles[i]["id"] == profile.get("id", ""):
			profile_idx = i
	if demo_profile:
		# 截图演示数据（不写盘）：本周五天有记录
		var hist := {}
		var mins := [18, 25, 0, 32, 22, 15, 26]
		var now := Time.get_datetime_dict_from_system()
		var monday := -((int(now["weekday"]) + 6) % 7)
		for i in 7:
			if mins[i] > 0:
				hist[ProfileStore.date_key(monday + i)] = {"seconds": mins[i] * 60.0,
					"kcal": mins[i] * 7.0, "sessions": 2, "runner": 1, "rhythm": 1}
		profile = {"id": "p1", "name": "Neal", "level": 3, "history": hist,
			"unlocked": [], "best_runner": {"score": 2548, "dist": 320},
			"best_rhythm": {"neon": {"normal": {"score": 2714, "stars": 3}}}}
		profiles = [profile,
			{"id": "p2", "name": "孩子", "level": 2, "history": {},
				"unlocked": ["first"], "best_runner": {"score": 860, "dist": 140},
				"best_rhythm": {}},
			{"id": "p3", "name": "妈妈", "level": 1, "history": {},
				"unlocked": [], "best_runner": {"score": 0, "dist": 0},
				"best_rhythm": {}}]
		profile_idx = 0

func _load_bests() -> void:
	best_runner = int(profile.get("best_runner", {}).get("score", 0))
	var d: Dictionary = profile.get("best_rhythm", {})
	if d.has("score"):
		best_rhythm = int(d.get("score", 0))
	else:
		for sid in d:
			var by_diff = d[sid]
			if by_diff is Dictionary:
				for did in by_diff:
					var e = by_diff[did]
					if e is Dictionary:
						best_rhythm = maxi(best_rhythm, int(e.get("score", 0)))
	best_fruit = int(profile.get("best_fruit", {}).get("score", 0))
	best_basketball = int(profile.get("best_basketball", {}).get("score", 0))

# 设置与游戏共用 GameSettings 服务（阶段4），避免两份数据漂移
func _load_settings() -> void:
	GameSettings.load_all()

func _save_settings() -> void:
	GameSettings.save_all()

func _process(delta: float) -> void:
	if toast_t > 0.0:
		toast_t -= delta
		queue_redraw()
	if shake_t > 0.0:
		shake_t -= delta
		queue_redraw()
	if perception != null:
		# 摄像头状态变化（含校准进度）时重绘，首页常驻展示「能不能被看见」
		var state := perception.conn_state()
		var key := state
		if state == "calibrating":
			key += "|" + str(int(perception.calib_progress(0) * 10.0))
		if key != _cam_key:
			_cam_key = key
			queue_redraw()
	if record_v31:
		_record_tick(delta)

# 录制演示：焦点依次扫过 跑酷 -> 律动 -> 更多页 -> 设置页 -> 回首页
func _record_tick(delta: float) -> void:
	rec_t += delta
	var stage := int(rec_t / 1.1)
	if stage == rec_stage:
		return
	rec_stage = stage
	match stage:
		1: focus = 1
		2: focus = 2
		3: _activate()  # 打开「更多」页
		4: more_idx = 3  # 设置
		5: _activate()  # 设置页
		6: page = "more"
		7: page = ""
		8: focus = 0
		10: get_tree().quit()
	queue_redraw()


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
	var on := 0  # 首页无正式判定会话，全部事件为手势导航转发
	if on != _router_session:
		_router_session = on
		input_router.set_session_active(on == 1)

func _on_perception_event(action_name: String, _amp: float, _t: float, pid: int) -> void:
	gesture.feed_event(action_name, pid)

func _on_gesture_nav(action: String) -> void:
	# 手势映射到同一键盘入口：首页/档案/设置/成就页行为一致
	match action:
		"left": _handle_key(KEY_LEFT)
		"right": _handle_key(KEY_RIGHT)
		"confirm": _handle_key(KEY_ENTER)
		"back": _handle_key(KEY_ESCAPE)

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	_handle_key(event.keycode)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_hover = event.position
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_mouse_click(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_handle_key(KEY_ESCAPE)
		queue_redraw()

func _mouse_click(pos: Vector2) -> void:
	for i in range(_hits.size() - 1, -1, -1):
		var h: Dictionary = _hits[i]
		var hr: Rect2 = h["rect"]
		if hr.has_point(pos):
			match String(h["kind"]):
				"wheel":
					var id: int = int(h["id"])
					if id == focus:
						_activate()
					else:
						focus = id
				"dot":
					focus = int(h["id"])
				"more":
					more_idx = int(h["id"])
					_handle_key(KEY_ENTER)
				"set":
					settings_idx = int(h["id"])
					_handle_key(KEY_ENTER)
				"profile":
					profile_idx = int(h["id"])
					_handle_key(KEY_ENTER)
				"back":
					_handle_key(KEY_ESCAPE)
			queue_redraw()
			return
	# 点在页面遮罩空白处 = 返回
	if page != "":
		_handle_key(KEY_ESCAPE)
		queue_redraw()

func _handle_key(kc: int) -> void:
	if page == "settings":
		match kc:
			KEY_ESCAPE:
				page = "more"
			KEY_UP, KEY_W:
				settings_idx = (settings_idx + SETTINGS_ROWS - 1) % SETTINGS_ROWS
			KEY_DOWN, KEY_S:
				settings_idx = (settings_idx + 1) % SETTINGS_ROWS
			KEY_LEFT, KEY_A:
				_settings_adjust(-1)
			KEY_RIGHT, KEY_D:
				_settings_adjust(1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if settings_idx == SETTINGS_ROWS - 1:
					page = "more"
				elif settings_idx == 10:
					get_tree().change_scene_to_file("res://latency_calib.tscn")
				elif settings_idx == 11:
					get_tree().change_scene_to_file("res://camera_check.tscn")
				elif settings_idx == 12:
					_export_logs()
				else:
					_settings_adjust(1)
		queue_redraw()
		return
	if page == "profiles":
		match kc:
			KEY_ESCAPE:
				page = "more"
			KEY_UP, KEY_W:
				profile_idx = (profile_idx + profiles.size() - 1) % maxi(profiles.size(), 1)
			KEY_DOWN, KEY_S:
				profile_idx = (profile_idx + 1) % maxi(profiles.size(), 1)
			KEY_N:
				_create_profile()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_switch_profile()
		queue_redraw()
		return
	if page == "more":
		match kc:
			KEY_ESCAPE:
				page = ""
			KEY_LEFT, KEY_A:
				more_idx = (more_idx + ENTRIES.size() - 1) % ENTRIES.size()
			KEY_RIGHT, KEY_D:
				more_idx = (more_idx + 1) % ENTRIES.size()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_enter_entry(more_idx)
		queue_redraw()
		return
	if page != "":
		if kc == KEY_ESCAPE or kc == KEY_ENTER or kc == KEY_KP_ENTER or kc == KEY_SPACE:
			page = "more"
			queue_redraw()
		return
	# 首页滚轮：5 个条目循环切换，中间放大的就是当前选择
	match kc:
		KEY_LEFT, KEY_A:
			focus = (focus + WHEEL_SIZE - 1) % WHEEL_SIZE
		KEY_RIGHT, KEY_D:
			focus = (focus + 1) % WHEEL_SIZE
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_activate()
	queue_redraw()

func _activate() -> void:
	if page == "more":
		_enter_entry(more_idx)
		return
	var slot: int = WHEEL[focus]
	if slot < 0:
		page = "more"
		more_idx = 0
	else:
		var g: Array = GAMES[slot]
		if g[3]:
			toast = "%s · 敬请期待" % g[0]
			toast_t = 1.6
			shake_t = 0.35
		else:
			get_tree().change_scene_to_file(g[5])
	queue_redraw()

func _enter_entry(idx: int) -> void:
	match idx:
		0: page = "profiles"
		1: page = "achieve"
		2: page = "report"
		3: page = "settings"; settings_idx = 0
	queue_redraw()

func _switch_profile() -> void:
	if profiles.is_empty() or demo_profile:
		page = ""
		return
	var target: Dictionary = profiles[profile_idx]
	if ProfileStore.switch_profile(str(target["id"])):
		_load_profile()
		_load_bests()
		toast = "已切换到 %s" % str(profile.get("name", ""))
		toast_t = 1.6
	page = ""

func _create_profile() -> void:
	if demo_profile:
		return
	if profiles.size() >= ProfileStore.MAX_PROFILES:
		toast = "档案已满"
		toast_t = 1.6
		return
	var used := {}
	for pr in profiles:
		used[str(pr["name"])] = true
	var name := "家人"
	for cand in PROFILE_NAMES:
		if not used.has(cand):
			name = cand
			break
	var created := ProfileStore.create_profile(name)
	if not created.is_empty():
		_load_profile()
		_load_bests()
		toast = "已新建并切换到 %s" % str(profile.get("name", ""))
		toast_t = 1.6

func _export_logs() -> void:
	var out := GameLog.export_bundle()
	log_msg = ("日志包已导出：" + ProjectSettings.globalize_path(out)) if out != "" else "日志导出失败，见日志目录"
	GameLog.info("log", "首页触发日志导出: " + log_msg)

func _settings_adjust(dir: int) -> void:
	match settings_idx:
		0:
			GameSettings.music_volume = clampi(GameSettings.music_volume + dir * 10, 0, 100)
		1:
			GameSettings.sfx_volume = clampi(GameSettings.sfx_volume + dir * 10, 0, 100)
		2:
			GameSettings.quality = clampi(GameSettings.quality + dir, 0, 2)
		3:
			GameSettings.auto_quality = not GameSettings.auto_quality
		4:
			GameSettings.theme_choice = "pastoral" if GameSettings.theme_choice == "future" else "future"
		5:
			GameSettings.dev_slow = not GameSettings.dev_slow
		6:
			GameSettings.mirror_upper = clampi(GameSettings.mirror_upper + dir * 10, 0, 100)
		7:
			GameSettings.mirror_lower = clampi(GameSettings.mirror_lower + dir * 10, 0, 100)
		8:
			PerceptionSupervisor.ensure(get_tree()).set_enabled(not GameSettings.perception_autostart)
		9:
			GameSettings.gesture_nav = not GameSettings.gesture_nav
			gesture.queue_redraw()
	_save_settings()

# ---------- 绘制（沿用 home_demo C 版语言） ----------

func _sb(c: Color, r: int = 16, border: Color = Color.TRANSPARENT, bw: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	s.shadow_color = Color(0, 0, 0, 0.06)
	s.shadow_size = 6
	s.shadow_offset = Vector2(0, 2)
	return s

func _rect(r: Rect2, c: Color, rad: int = 16, border: Color = Color.TRANSPARENT, bw: int = 0) -> void:
	draw_style_box(_sb(c, rad, border, bw), r)

func _font_for(size: int) -> Font:
	# 字号标尺（core/ui_style.gd）：只有 TITLE/DISPLAY 用 Bold，
	# BODY/SECONDARY/CAPTION 一律 Regular，避免全站都是粗体。
	return font if size >= UIStyle.SIZE_TITLE else font_regular

func _txt(t: String, p: Vector2, size: int, c: Color = INK) -> void:
	draw_string(_font_for(size), p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c)

func _txt_c(t: String, cx: float, y: float, size: int, c: Color = INK) -> void:
	var w := _font_for(size).get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_txt(t, Vector2(cx - w / 2.0, y), size, c)

func _avatar(center: Vector2, r: float) -> void:
	draw_circle(center, r, ACCENT)
	var initial := str(profile.get("name", "N")).substr(0, 1).to_upper()
	_txt_c(initial, center.x, center.y + r * 0.38, int(r * 1.05), Color.WHITE)

func _motif(id: int, r: Rect2, locked: bool) -> void:
	var a := 0.35 if locked else 0.85
	var w := Color(1, 1, 1, a)
	var c := r.get_center()
	match id:
		0:
			for i in 3:
				var x := c.x - 44.0 + i * 44.0
				var pts := PackedVector2Array([Vector2(x - 14, c.y - 26), Vector2(x + 16, c.y), Vector2(x - 14, c.y + 26), Vector2(x - 2, c.y)])
				draw_colored_polygon(pts, Color(1, 1, 1, a - i * 0.18))
		1:
			var hs := [34.0, 58.0, 44.0, 66.0, 38.0]
			for i in 5:
				var x := c.x - 56.0 + i * 28.0
				draw_rect(Rect2(x - 7, c.y - hs[i] / 2.0, 14, hs[i]), w)
		2:
			draw_arc(c, 34, 0, TAU, 48, w, 4.0)
			draw_line(c + Vector2(-34, 0), c + Vector2(34, 0), w, 3.0)
			draw_line(c + Vector2(0, -34), c + Vector2(0, 34), w, 3.0)
			draw_arc(c + Vector2(-52, 0), 40, -0.9, 0.9, 24, w, 3.0)
			draw_arc(c + Vector2(52, 0), 40, PI - 0.9, PI + 0.9, 24, w, 3.0)
		3:
			draw_arc(c, 34, 0, TAU, 48, w, 4.0)
			draw_circle(c + Vector2(0, -17), 17, w)
			draw_circle(c + Vector2(0, 17), 17, Color(1, 1, 1, a * 0.35))
			draw_circle(c + Vector2(0, -17), 5, Color(0.52, 0.6, 0.52, a))
			draw_circle(c + Vector2(0, 17), 5, w)
		4:
			# 切水果：圆果 + 高光 + 叶片 + 斜切一刀
			draw_circle(c, 30, Color(1, 1, 1, a))

			draw_circle(c + Vector2(-10, -10), 6, Color(1, 1, 1, a * 0.55))
			draw_line(c + Vector2(0, -30), c + Vector2(6, -46), Color(1, 1, 1, a), 3.0)
			draw_colored_polygon(PackedVector2Array([c + Vector2(4, -44),
				c + Vector2(30, -52), c + Vector2(22, -30)]), Color(1, 1, 1, a * 0.75))
			draw_line(c + Vector2(-30, 22), c + Vector2(30, -22), Color(0.72, 0.32, 0.36, a), 5.0)

func _game_card(r: Rect2, idx: int) -> void:
	# 滚轮中间那一张：最大 + 高亮边框 + 操作提示
	var g: Array = GAMES[idx]
	if shake_t > 0.0:
		r.position.x += sin(shake_t * 60.0) * 5.0 * shake_t / 0.35
	_rect(r, CARD, 22, ACCENT, 6)
	var cover := Rect2(r.position + Vector2(16, 16), Vector2(r.size.x - 32, r.size.y * 0.42))
	var cc: Color = g[2]
	if g[3]:
		cc = cc.lerp(Color(0.75, 0.76, 0.78), 0.55)
	_rect(cover, cc, 14)
	_motif(g[4], cover, g[3])
	if g[3]:
		var tag := Rect2(cover.position + Vector2(12, 12), Vector2(152, 34))
		_rect(tag, Color(0, 0, 0, 0.35), 17)
		_txt_c("锁定 · 敬请期待", tag.get_center().x, tag.get_center().y + 7,
			UIStyle.SIZE_CAPTION, Color.WHITE)
	var x := r.position.x + 24
	var y := cover.end.y + 40
	_txt(g[0], Vector2(x, y), UIStyle.SIZE_TITLE, INK)
	var lines: PackedStringArray = String(g[1]).split("\n")
	_txt(lines[0], Vector2(x, y + 30), UIStyle.SIZE_SECONDARY, MUTED)
	var best := 0
	match idx:
		0: best = best_runner
		1: best = best_rhythm
		2: best = best_basketball
		4: best = best_fruit
	var best_txt := "最佳成绩 %d" % best if best > 0 else "尚未游玩"
	var bw := _font_for(UIStyle.SIZE_SECONDARY).get_string_size(
		best_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, UIStyle.SIZE_SECONDARY).x
	_txt(best_txt, Vector2(r.end.x - 24 - bw, y + 30), UIStyle.SIZE_SECONDARY, ACCENT)
	# 大号操作提示：中间卡底部「双手上举 · 开始」
	var bar := Rect2(r.position.x + 18, r.end.y - 54, r.size.x - 36, 36)
	_rect(bar, ACCENT, 18)
	_txt_c("敬请期待 · 开发中" if g[3] else "双手上举 · 开始",
		bar.get_center().x, bar.get_center().y + 8, UIStyle.SIZE_BODY, Color.WHITE)

func _more_card(r: Rect2) -> void:
	_rect(r, CARD, 22, ACCENT, 6)
	var cover := Rect2(r.position + Vector2(16, 16), Vector2(r.size.x - 32, r.size.y * 0.42))
	_rect(cover, Color(0.55, 0.58, 0.66), 14)
	for i in 4:
		var col := i % 2
		var rowi := i / 2
		var cr := Rect2(cover.position + Vector2(40 + col * 150, 16 + rowi * 52),
			Vector2(140, 44))
		_rect(cr, Color(1, 1, 1, 0.16), 10)
		_txt_c(ENTRIES[i], cr.get_center().x, cr.get_center().y + 8,
			UIStyle.SIZE_BODY, Color(1, 1, 1, 0.92))
	var x := r.position.x + 24
	var y := cover.end.y + 40
	_txt("更多", Vector2(x, y), UIStyle.SIZE_TITLE, INK)
	_txt("档案 · 成就 · 周报 · 设置", Vector2(x, y + 30), UIStyle.SIZE_SECONDARY, MUTED)
	var bar := Rect2(r.position.x + 18, r.end.y - 54, r.size.x - 36, 36)
	_rect(bar, ACCENT, 18)
	_txt_c("双手上举 · 打开", bar.get_center().x, bar.get_center().y + 8,
		UIStyle.SIZE_BODY, Color.WHITE)

func _side_card(r: Rect2, i: int) -> void:
	# 滚轮左右邻项：缩小、变淡，只露封面和名字
	var slot: int = WHEEL[i]
	var nm := "更多"
	var cc := Color(0.55, 0.58, 0.66)
	var locked := true
	var motif := -1
	if slot >= 0:
		var g: Array = GAMES[slot]
		nm = g[0]; cc = g[2]; locked = g[3]; motif = g[4]
		if locked:
			cc = cc.lerp(Color(0.75, 0.76, 0.78), 0.55)
	_rect(r, CARD, 20, LINE, 1)
	var cover := Rect2(r.position + Vector2(14, 14), Vector2(r.size.x - 28, r.size.y * 0.52))
	_rect(cover, cc.lerp(BG, 0.42), 14)
	if motif >= 0:
		_motif(motif, cover, true)
	else:
		_txt_c("…", cover.get_center().x, cover.get_center().y + 12, 44, Color(1, 1, 1, 0.8))
	_txt_c(nm, r.get_center().x, r.end.y - 26, UIStyle.SIZE_BODY, MUTED)

func _draw() -> void:
	_hits.clear()  # 鼠标命中区每次重绘重建
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	# A 顶部数据条：账号 + 今日数据
	_rect(Rect2(40, 26, 1200, 100), CARD, 18, LINE, 1)
	_avatar(Vector2(102, 76), 33)
	_txt(str(profile.get("name", "Neal")), Vector2(152, 72), UIStyle.SIZE_TITLE)
	_txt("等级 Lv.%d" % int(profile.get("level", 1)), Vector2(152, 104),
		UIStyle.SIZE_SECONDARY, MUTED)
	var td := ProfileStore.today(profile)
	var stats := [["今日运动", "%d 分钟" % int(td["minutes"])],
		["消耗热量", "%d 千卡" % int(td["kcal"])],
		["连续运动", "%d 天" % int(td["streak"])]]
	for i in stats.size():
		var sx := 620.0 + i * 205.0
		_txt(stats[i][0], Vector2(sx, 62), UIStyle.SIZE_CAPTION, MUTED)
		_txt(stats[i][1], Vector2(sx, 98), UIStyle.SIZE_BODY, INK)
	# B 大标题 + 摄像头状态（体感友好：看不清人时页面上直接告诉你）
	_txt("体感健身", Vector2(44, 186), UIStyle.SIZE_DISPLAY)
	_draw_cam_status(Rect2(700, 138, 540, 62))
	# C 滚轮：中间放大的就是当前选择，左右邻项缩小排开（循环）
	# 有页面遮罩（更多/设置/档案…）时，滚轮与圆点不再登记鼠标命中——
	# 否则悬停/点击会命中遮罩下面的大卡片（之前「更多」页那个大蓝框就是这个）。
	var ui_live := page == ""
	for d in [-1, 1]:
		var i: int = (focus + d + WHEEL_SIZE) % WHEEL_SIZE
		var sr := Rect2(640.0 + d * 470.0 - 200.0, 248.0, 400.0, 300.0)
		_side_card(sr, i)
		if ui_live:
			_hits.append({"rect": sr, "kind": "wheel", "id": i})
	var rc := Rect2(640.0 - 260.0, 214.0, 520.0, 372.0)
	if int(WHEEL[focus]) < 0:
		_more_card(rc)
	else:
		_game_card(rc, int(WHEEL[focus]))
	if ui_live:
		_hits.append({"rect": rc, "kind": "wheel", "id": focus})
	# 页码圆点（WHEEL_SIZE 项滚轮当前位置）
	for i in WHEEL_SIZE:
		var dx := 640.0 + (i - WHEEL_SIZE / 2.0) * 26.0
		draw_circle(Vector2(dx, 612.0), 7.0 if i == focus else 4.0,
			ACCENT if i == focus else Color(0, 0, 0, 0.16))
		if ui_live:
			_hits.append({"rect": Rect2(dx - 14, 598, 28, 28), "kind": "dot", "id": i})
	if toast_t > 0.0:
		var tw := _font_for(UIStyle.SIZE_BODY).get_string_size(
			toast, HORIZONTAL_ALIGNMENT_LEFT, -1, UIStyle.SIZE_BODY).x + 56.0
		var tr := Rect2((size.x - tw) / 2.0, 500, tw, 56)
		_rect(tr, Color(0.13, 0.15, 0.17, clampf(toast_t, 0.0, 1.0) * 0.88), 28)
		_txt_c(toast, size.x / 2.0, 537, UIStyle.SIZE_BODY, Color.WHITE)
	if page != "":
		_draw_page()
	# 鼠标悬停：给命中的元素描一圈淡色（取最上层命中：后登记的优先）
	if _hover.x >= 0.0:
		for i in range(_hits.size() - 1, -1, -1):
			var hr: Rect2 = _hits[i]["rect"]
			if hr.has_point(_hover):
				draw_rect(hr, Color(ACCENT, 0.55), false, 2.0)
				break

func _draw_cam_status(r: Rect2) -> void:
	# 首页常驻摄像头状态胶囊：能不能被看见、在不在校准，一眼就知道
	if perception == null:
		return
	var state := perception.conn_state()
	var text: String = CameraStatus.TEXTS.get(state, state)
	var col: Color = CameraStatus.COLORS.get(state, Color.GRAY)
	if state == "calibrating":
		text = "%s %d%%" % [text, int(perception.calib_progress(0) * 100)]
	var override := PerceptionSupervisor.status_override()
	if override != "" and state == "disconnected":
		text = override
	var fs := UIStyle.SIZE_BODY
	var tw := _font_for(fs).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pw := tw + 70.0
	var pr := Rect2(r.end.x - pw, r.position.y + 8, pw, 46)
	_rect(pr, CARD, 23, LINE, 1)
	draw_circle(Vector2(pr.position.x + 26, pr.get_center().y), 9, col)
	_txt(text, Vector2(pr.position.x + 44, pr.get_center().y + 8), fs, INK)

func _draw_page() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.07, 0.1, 0.45))
	var panel := Rect2(290, 70, 700, 580)
	_rect(panel, CARD, 24, LINE, 1)
	if page == "profiles":
		_draw_profiles(panel)
	elif page == "settings":
		_txt_c("设置", 640, 150, UIStyle.SIZE_DISPLAY)
		var rows := [
			"音乐音量　◀ %d ▶" % GameSettings.music_volume,
			"音效音量　◀ %d ▶" % GameSettings.sfx_volume,
			"画质档位　◀ %s ▶" % ["低", "中", "高"][GameSettings.quality],
			"自适应画质　◀ %s ▶" % ("开" if GameSettings.auto_quality else "关"),
			"关卡主题　◀ %s ▶" % ("未来赛道" if GameSettings.theme_choice == "future" else "田园"),
			"开发半速　◀ %s ▶" % ("开" if GameSettings.dev_slow else "关"),
			"镜像上身　◀ %d%% ▶" % GameSettings.mirror_upper,
			"镜像下身　◀ %d%% ▶" % GameSettings.mirror_lower,
			"摄像头自动启动　◀ %s ▶" % ("开" if GameSettings.perception_autostart else "关"),
			"手势导航　◀ %s ▶" % ("开" if GameSettings.gesture_nav else "关"),
			"延迟校准　回车进入（当前 %d ms）" % GameSettings.latency_offset_ms,
			"摄像头验证　回车进入",
			"导出日志包　回车导出",
			"日志目录　%s" % GameLog.log_dir_path(),
			"关闭",
		]
		for i in rows.size():
			var y := 186.0 + i * 29.0
			_hits.append({"rect": Rect2(370, y - 34, 540, 46), "kind": "set", "id": i})
			if i == settings_idx:
				_rect(Rect2(370, y - 34, 540, 46), Color(0.92, 0.94, 0.96), 12)
			_txt_c(rows[i], 640, y, UIStyle.SIZE_CAPTION if i == 13 else UIStyle.SIZE_BODY,
				ACCENT if i == settings_idx else INK)
		_txt_c(log_msg if log_msg != "" else "↑↓选择 · ←→调整 · Esc返回",
			640, 628, UIStyle.SIZE_SECONDARY, MUTED)
	elif page == "achieve":
		_draw_achieve(panel)
	elif page == "more":
		_draw_more(panel)
	else:
		_draw_report(panel)
	# 页面底部返回带（鼠标点这里 = Esc）
	_hits.append({"rect": Rect2(panel.position.x, panel.end.y - 52, panel.size.x, 52),
		"kind": "back", "id": 0})

func _draw_more(panel: Rect2) -> void:
	# 「更多」页：四入口大卡一字排开，手势左右即可选，双手上举进入
	_txt_c("更多", 640, panel.position.y + 64, UIStyle.SIZE_DISPLAY)
	_txt_c("举左手/右手 切换 · 双手上举 进入 · 交叉双臂 返回", 640,
		panel.position.y + 104, UIStyle.SIZE_SECONDARY, MUTED)
	for i in 4:
		var r := Rect2(panel.position.x + 49 + i * 154, panel.position.y + 150, 140, 220)
		var foc := i == more_idx
		_hits.append({"rect": r, "kind": "more", "id": i})
		_rect(r, Color(0.92, 0.95, 0.97) if foc else Color(0.97, 0.97, 0.98), 16,
			ACCENT if foc else LINE, 4 if foc else 1)
		_txt_c(ENTRIES[i], r.get_center().x, r.position.y + 104, UIStyle.SIZE_TITLE,
			ACCENT if foc else INK)
		if foc:
			_txt_c("双手上举", r.get_center().x, r.position.y + 176,
				UIStyle.SIZE_CAPTION, ACCENT)
	_txt_c("Esc 返回首页", 640, panel.end.y - 24, UIStyle.SIZE_SECONDARY, MUTED)

func _draw_profiles(panel: Rect2) -> void:
	_txt_c("选择档案", 640, panel.position.y + 64, UIStyle.SIZE_DISPLAY)
	for i in range(profiles.size()):
		var pr: Dictionary = profiles[i]
		var r := Rect2(panel.position.x + 70, panel.position.y + 92 + i * 62, 560, 52)
		_hits.append({"rect": r, "kind": "profile", "id": i})
		var is_active: bool = pr.get("id", "") == profile.get("id", "")
		_rect(r, Color(0.92, 0.95, 0.97) if i == profile_idx else Color(0.97, 0.97, 0.98),
			14, ACCENT if i == profile_idx else LINE, 3 if i == profile_idx else 1)
		var saved := profile
		profile = pr
		_avatar(r.position + Vector2(34, 26), 19)
		profile = saved
		_txt(str(pr.get("name", "")), r.position + Vector2(66, 35), UIStyle.SIZE_BODY, INK)
		_txt("等级 Lv.%d" % int(pr.get("level", 1)), r.position + Vector2(210, 35),
			UIStyle.SIZE_SECONDARY, MUTED)
		var br := int(pr.get("best_runner", {}).get("score", 0))
		_txt("跑酷最佳 %d" % br if br > 0 else "尚未游玩",
			r.position + Vector2(330, 35), UIStyle.SIZE_SECONDARY, MUTED)
		if is_active:
			_txt("当前", r.position + Vector2(492, 35), UIStyle.SIZE_SECONDARY, ACCENT)
	_txt_c("↑↓选择 · 回车切换 · N 新建档案 · Esc 返回", 640, panel.end.y - 24,
		UIStyle.SIZE_SECONDARY, MUTED)

func _draw_achieve(panel: Rect2) -> void:
	_txt_c("成就", 640, panel.position.y + 64, UIStyle.SIZE_DISPLAY)
	var list := ProfileStore.achievements(profile)
	for i in list.size():
		var a: Dictionary = list[i]
		var col := i % 2
		var rowi := i / 2
		var r := Rect2(panel.position.x + 36 + col * 324, panel.position.y + 96 + rowi * 92, 308, 80)
		_rect(r, Color(0.94, 0.97, 0.94) if a["unlocked"] else Color(0.96, 0.96, 0.97), 14,
			Color(0.42, 0.62, 0.55) if a["unlocked"] else LINE, 2 if a["unlocked"] else 1)
		_txt(("★ " if a["unlocked"] else "☆ ") + a["name"],
			r.position + Vector2(16, 32), UIStyle.SIZE_BODY, INK if a["unlocked"] else MUTED)
		_txt(a["desc"], r.position + Vector2(16, 58), UIStyle.SIZE_CAPTION, MUTED)
		_txt("%d / %d" % [mini(int(a["progress"]), int(a["target"])), int(a["target"])],
			r.position + Vector2(232, 32), UIStyle.SIZE_CAPTION, ACCENT)
	_txt_c("Esc 返回首页", 640, panel.end.y - 24, UIStyle.SIZE_SECONDARY, MUTED)

func _draw_report(panel: Rect2) -> void:
	_txt_c("本周运动周报", 640, panel.position.y + 64, UIStyle.SIZE_DISPLAY)
	var wk := ProfileStore.week(profile)
	var tot_min := 0.0
	var tot_kcal := 0.0
	var tot_sess := 0
	var max_min := 1.0
	for d in wk:
		tot_min += float(d["minutes"]); tot_kcal += float(d["kcal"])
		tot_sess += int(d["sessions"]); max_min = maxf(max_min, float(d["minutes"]))
	_txt_c("本周 %d 分钟 · %d 千卡 · %d 次" % [int(tot_min), int(tot_kcal), tot_sess],
		640, panel.position.y + 108, UIStyle.SIZE_BODY, ACCENT)
	var base_y := panel.position.y + 400.0
	for i in 7:
		var d: Dictionary = wk[i]
		var x := panel.position.x + 70 + i * 84.0
		var h := 220.0 * float(d["minutes"]) / max_min
		_rect(Rect2(x, base_y - h, 52, maxf(h, 4.0)),
			Color(0.42, 0.62, 0.55) if h > 4.0 else LINE, 8)
		_txt_c("%d" % int(d["minutes"]), x + 26, base_y - h - 12, UIStyle.SIZE_SECONDARY, INK)
		_txt_c(d["label"], x + 26, base_y + 32, UIStyle.SIZE_SECONDARY, MUTED)
	_txt_c("单位：分钟 · Esc 返回首页", 640, panel.end.y - 24, UIStyle.SIZE_SECONDARY, MUTED)
