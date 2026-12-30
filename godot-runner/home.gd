extends Control
## 通用首页（v31，C 电视大屏式 + A 顶部数据条）：启动入口
## 账号区读 user://profile.json（缺失写默认值）；游戏卡最佳成绩读现有存档
## （跑酷 user://best.json / 律动 user://rhythm_best.json）。
## 键盘：←→ 选择、↑↓ 在游戏行/底部入口行间切换、回车进入；
## 篮球/太极锁定提示；成就/周报占位页；设置共用 runner 的静态设置状态
## 与 user://settings.json（同一份现有设置，进游戏即生效）。
## 用法: --shot=/path/out.png [--shot-focus=N] [--record-v31]


var font: Font
var profile := {}
var best_runner := 0
var best_rhythm := 0
var row := 0          # 0 游戏卡行 / 1 底部入口行
var focus := 0        # 游戏行 0-3，底部行 0-2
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
	["篮球运球", "左右手运球与变向\n球感和协调训练", Color(0.72, 0.5, 0.38), true, 2, ""],
	["太极八段锦", "慢动作跟练修身养性\n适合全家一起练", Color(0.52, 0.6, 0.52), true, 3, ""],
]
const ENTRIES := ["档案", "成就", "周报", "设置", "验证"]
const PROFILE_DEFAULT := {"name": "Neal", "level": 1, "history": {}, "unlocked": []}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--shot-focus="):
			focus = clampi(int(a.trim_prefix("--shot-focus=")), 0, 3)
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
	font = load("res://assets/fonts/NotoSansSC-Bold-subset.ttf")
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
		perception.action_event.connect(_on_perception_event)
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
	if record_v31:
		_record_tick(delta)

# 录制演示：焦点依次扫过游戏卡 -> 锁定提示 -> 底部设置 -> 成就占位 -> 回首页
func _record_tick(delta: float) -> void:
	rec_t += delta
	var stage := int(rec_t / 1.1)
	if stage == rec_stage:
		return
	rec_stage = stage
	match stage:
		1: focus = 1
		2: focus = 2
		3: _activate()  # 锁定提示
		4: row = 1; focus = 2
		5: _activate()  # 设置页
		6: page = ""; row = 1; focus = 0
		7: _activate()  # 成就占位
		8: page = ""; row = 0; focus = 0
		10: get_tree().quit()
	queue_redraw()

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

func _handle_key(kc: int) -> void:
	if page == "settings":
		match kc:
			KEY_ESCAPE:
				page = ""
			KEY_UP, KEY_W:
				settings_idx = (settings_idx + 13) % 14
			KEY_DOWN, KEY_S:
				settings_idx = (settings_idx + 1) % 14
			KEY_LEFT, KEY_A:
				_settings_adjust(-1)
			KEY_RIGHT, KEY_D:
				_settings_adjust(1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if settings_idx == 13:
					page = ""
				elif settings_idx == 10:
					get_tree().change_scene_to_file("res://latency_calib.tscn")
				elif settings_idx == 11:
					_export_logs()
				else:
					_settings_adjust(1)
		queue_redraw()
		return
	if page == "profiles":
		match kc:
			KEY_ESCAPE:
				page = ""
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
	if page != "":
		if kc == KEY_ESCAPE or kc == KEY_ENTER or kc == KEY_KP_ENTER or kc == KEY_SPACE:
			page = ""
			queue_redraw()
		return
	match kc:
		KEY_LEFT, KEY_A:
			var n := 4
			focus = (focus + n - 1) % n
		KEY_RIGHT, KEY_D:
			var n := 4
			focus = (focus + 1) % n
		KEY_UP, KEY_W, KEY_DOWN, KEY_S:
			row = 1 - row
			focus = mini(focus, ENTRIES.size() - 1) if row == 1 else focus
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_activate()
	queue_redraw()

func _activate() -> void:
	if row == 0:
		var g: Array = GAMES[focus]
		if g[3]:
			toast = "%s · 敬请期待" % g[0]
			toast_t = 1.6
			shake_t = 0.35
		else:
			get_tree().change_scene_to_file(g[5])
	else:
		match focus:
			0: page = "profiles"
			1: page = "achieve"
			2: page = "report"
			3: page = "settings"; settings_idx = 0
			4: get_tree().change_scene_to_file("res://camera_check.tscn")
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

func _txt(t: String, p: Vector2, size: int, c: Color = INK) -> void:
	draw_string(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c)

func _txt_c(t: String, cx: float, y: float, size: int, c: Color = INK) -> void:
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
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

func _game_card(r: Rect2, idx: int) -> void:
	var g: Array = GAMES[idx]
	var locked: bool = g[3]
	var focused := row == 0 and focus == idx
	if focused and shake_t > 0.0:
		r.position.x += sin(shake_t * 60.0) * 5.0 * shake_t / 0.35
	_rect(r, CARD, 18, ACCENT if focused else LINE, 4 if focused else 1)
	var cover := Rect2(r.position + Vector2(14, 14), Vector2(r.size.x - 28, r.size.y * 0.42))
	var cc: Color = g[2]
	if locked:
		cc = cc.lerp(Color(0.75, 0.76, 0.78), 0.55)
	_rect(cover, cc, 12)
	_motif(g[4], cover, locked)
	if locked:
		var tag := Rect2(cover.position + Vector2(10, 10), Vector2(64, 28))
		_rect(tag, Color(0, 0, 0, 0.35), 14)
		_txt_c("锁定", tag.get_center().x, tag.get_center().y + 6, 16, Color.WHITE)
	var x := r.position.x + 20
	var y := cover.end.y + 46
	_txt(g[0], Vector2(x, y), 30, MUTED if locked else INK)
	var lines: PackedStringArray = String(g[1]).split("\n")
	for i in lines.size():
		_txt(lines[i], Vector2(x, y + 32 + i * 25), 17, MUTED)
	var best_txt := "敬请期待"
	if not locked:
		var best := best_runner if idx == 0 else best_rhythm
		best_txt = "最佳成绩 %d" % best if best > 0 else "尚未游玩"
	_txt(best_txt, Vector2(x, r.end.y - 20), 18, MUTED if locked else ACCENT)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	# A 顶部数据条：账号 + 今日数据
	_rect(Rect2(40, 26, 1200, 100), CARD, 18, LINE, 1)
	_avatar(Vector2(102, 76), 33)
	_txt(str(profile.get("name", "Neal")), Vector2(152, 72), 30)
	_txt("等级 Lv.%d" % int(profile.get("level", 1)), Vector2(152, 104), 18, MUTED)
	var td := ProfileStore.today(profile)
	var stats := [["今日运动", "%d 分钟" % int(td["minutes"])],
		["消耗热量", "%d 千卡" % int(td["kcal"])],
		["连续运动", "%d 天" % int(td["streak"])]]
	for i in stats.size():
		var sx := 620.0 + i * 205.0
		_txt(stats[i][0], Vector2(sx, 62), 16, MUTED)
		_txt(stats[i][1], Vector2(sx, 98), 26, INK)
	# C 大标题 + 游戏大卡片横向
	_txt("体感健身", Vector2(44, 182), 40)
	_txt("选择游戏开始运动", Vector2(268, 180), 20, MUTED)
	var cw := 288.0
	for i in 4:
		_game_card(Rect2(40 + i * (cw + 16), 206, cw, 352), i)
	# 底部入口
	for i in ENTRIES.size():
		var r := Rect2(40 + i * 190, 584, 176, 72)
		var focused := row == 1 and focus == i
		_rect(r, CARD, 16, ACCENT if focused else LINE, 4 if focused else 1)
		_txt_c(ENTRIES[i], r.get_center().x, r.get_center().y + 9, 24,
			ACCENT if focused else INK)
	_txt("方向键选择 · 回车进入", Vector2(1000, 632), 18, MUTED)
	if toast_t > 0.0:
		var tw := font.get_string_size(toast, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 56.0
		var tr := Rect2((size.x - tw) / 2.0, 500, tw, 56)
		_rect(tr, Color(0.13, 0.15, 0.17, clampf(toast_t, 0.0, 1.0) * 0.88), 28)
		_txt_c(toast, size.x / 2.0, 537, 24, Color.WHITE)
	if page != "":
		_draw_page()

func _draw_page() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.07, 0.1, 0.45))
	var panel := Rect2(290, 70, 700, 580)
	_rect(panel, CARD, 24, LINE, 1)
	if page == "profiles":
		_draw_profiles(panel)
	elif page == "settings":
		_txt_c("设置", 640, 150, 40)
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
			"导出日志包　回车导出",
			"日志目录　%s" % GameLog.log_dir_path(),
			"关闭",
		]
		for i in rows.size():
			var y := 190.0 + i * 31.0
			if i == settings_idx:
				_rect(Rect2(370, y - 36, 540, 48), Color(0.92, 0.94, 0.96), 12)
			_txt_c(rows[i], 640, y, 20 if i == 12 else 26, ACCENT if i == settings_idx else INK)
		_txt_c(log_msg if log_msg != "" else "↑↓选择 · ←→调整 · Esc返回", 640, 628, 18, MUTED)
	elif page == "achieve":
		_draw_achieve(panel)
	else:
		_draw_report(panel)

func _draw_profiles(panel: Rect2) -> void:
	_txt_c("选择档案", 640, panel.position.y + 64, 40)
	for i in range(profiles.size()):
		var pr: Dictionary = profiles[i]
		var r := Rect2(panel.position.x + 70, panel.position.y + 92 + i * 62, 560, 52)
		var is_active: bool = pr.get("id", "") == profile.get("id", "")
		_rect(r, Color(0.92, 0.95, 0.97) if i == profile_idx else Color(0.97, 0.97, 0.98),
			14, ACCENT if i == profile_idx else LINE, 3 if i == profile_idx else 1)
		var saved := profile
		profile = pr
		_avatar(r.position + Vector2(34, 26), 19)
		profile = saved
		_txt(str(pr.get("name", "")), r.position + Vector2(66, 35), 24, INK)
		_txt("等级 Lv.%d" % int(pr.get("level", 1)), r.position + Vector2(210, 35), 18, MUTED)
		var br := int(pr.get("best_runner", {}).get("score", 0))
		_txt("跑酷最佳 %d" % br if br > 0 else "尚未游玩",
			r.position + Vector2(330, 35), 18, MUTED)
		if is_active:
			_txt("当前", r.position + Vector2(492, 35), 20, ACCENT)
	_txt_c("↑↓选择 · 回车切换 · N 新建档案 · Esc 返回", 640, panel.end.y - 24, 18, MUTED)

func _draw_achieve(panel: Rect2) -> void:
	_txt_c("成就", 640, panel.position.y + 64, 40)
	var list := ProfileStore.achievements(profile)
	for i in list.size():
		var a: Dictionary = list[i]
		var col := i % 2
		var rowi := i / 2
		var r := Rect2(panel.position.x + 36 + col * 324, panel.position.y + 96 + rowi * 92, 308, 80)
		_rect(r, Color(0.94, 0.97, 0.94) if a["unlocked"] else Color(0.96, 0.96, 0.97), 14,
			Color(0.42, 0.62, 0.55) if a["unlocked"] else LINE, 2 if a["unlocked"] else 1)
		_txt(("★ " if a["unlocked"] else "☆ ") + a["name"],
			r.position + Vector2(16, 32), 22, INK if a["unlocked"] else MUTED)
		_txt(a["desc"], r.position + Vector2(16, 58), 16, MUTED)
		_txt("%d / %d" % [mini(int(a["progress"]), int(a["target"])), int(a["target"])],
			r.position + Vector2(232, 32), 16, ACCENT)
	_txt_c("Esc 返回首页", 640, panel.end.y - 24, 18, MUTED)

func _draw_report(panel: Rect2) -> void:
	_txt_c("本周运动周报", 640, panel.position.y + 64, 40)
	var wk := ProfileStore.week(profile)
	var tot_min := 0.0
	var tot_kcal := 0.0
	var tot_sess := 0
	var max_min := 1.0
	for d in wk:
		tot_min += float(d["minutes"]); tot_kcal += float(d["kcal"])
		tot_sess += int(d["sessions"]); max_min = maxf(max_min, float(d["minutes"]))
	_txt_c("本周 %d 分钟 · %d 千卡 · %d 次" % [int(tot_min), int(tot_kcal), tot_sess],
		640, panel.position.y + 108, 24, ACCENT)
	var base_y := panel.position.y + 400.0
	for i in 7:
		var d: Dictionary = wk[i]
		var x := panel.position.x + 70 + i * 84.0
		var h := 220.0 * float(d["minutes"]) / max_min
		_rect(Rect2(x, base_y - h, 52, maxf(h, 4.0)),
			Color(0.42, 0.62, 0.55) if h > 4.0 else LINE, 8)
		_txt_c("%d" % int(d["minutes"]), x + 26, base_y - h - 12, 18, INK)
		_txt_c(d["label"], x + 26, base_y + 32, 18, MUTED)
	_txt_c("单位：分钟 · Esc 返回首页", 640, panel.end.y - 24, 18, MUTED)
