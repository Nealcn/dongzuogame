extends Control
## 通用首页（v31，C 电视大屏式 + A 顶部数据条）：启动入口
## 账号区读 user://profile.json（缺失写默认值）；游戏卡最佳成绩读现有存档
## （跑酷 user://best.json / 律动 user://rhythm_best.json）。
## 键盘：←→ 选择、↑↓ 在游戏行/底部入口行间切换、回车进入；
## 篮球/太极锁定提示；成就/周报占位页；设置共用 runner 的静态设置状态
## 与 user://settings.json（同一份现有设置，进游戏即生效）。
## 用法: --shot=/path/out.png [--shot-focus=N] [--record-v31]


const HomePagesScript := preload("res://view/home_pages.gd")
var pages = HomePagesScript.new()  # 首页页面绘制层（view/home_pages.gd）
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

const BG := Palettes.UI["bg"]
const CARD := Color.WHITE
const INK := Palettes.UI["ink"]
const MUTED := Palettes.UI["muted"]
const LINE := Palettes.UI["line"]
const ACCENT := Palettes.UI["accent"]

# name, desc, cover color, locked, motif id, scene
const GAMES := [
	["体感跑酷", "全身动作躲避障碍\n跳跃下蹲左右摘星", Palettes.UI["cover_runner"], false, 0, "res://runner3d.tscn"],
	["音乐律动跟练", "踩点踏步跟拍节奏\n四方位手部触碰", Palettes.UI["cover_rhythm"], false, 1, "res://rhythm.tscn"],
	["篮球运球", "左右手运球与变向\n球感和协调训练", Palettes.UI["cover_basketball"], false, 2, "res://basketball.tscn"],
	["太极八段锦", "慢动作跟练修身养性\n适合全家一起练", Palettes.UI["cover_taichi"], true, 3, ""],
	["切水果", "挥动手臂切开飞起的目标\n别切到炸弹", Palettes.UI["cover_fruit"], false, 4, "res://fruit_slice.tscn"],
]
# 首页滚轮：条目顺序（-1 = 「更多」卡；其余指向 GAMES 下标）
const WHEEL := [0, 1, 4, -1, 2, 3]
const WHEEL_SIZE := 6
const ENTRIES := ["档案", "成就", "周报", "设置"]
const SETTINGS_ROWS := 16  # 设置页行数（含末尾「关闭」）
const PROFILE_DEFAULT := {"name": "Neal", "level": 1, "history": {}, "unlocked": []}

func _ready() -> void:
	pages.host = self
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
				elif settings_idx == 11:
					get_tree().change_scene_to_file("res://latency_calib.tscn")
				elif settings_idx == 12:
					get_tree().change_scene_to_file("res://camera_check.tscn")
				elif settings_idx == 13:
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
		10:
			GameSettings.skeleton_feedback = not GameSettings.skeleton_feedback
	_save_settings()

# ---------- 绘制（沿用 home_demo C 版语言） ----------


func _draw() -> void:
	pages.draw_all()
