extends Node3D
## 3D 跑酷小样：Avatar 背影 + 单跑道 + 六种障碍 + 自动演示
## 规则层（架构阶段2）：判定/计分/连击/生命/道具在 logic/run_session.gd
## 与 logic/judgement_system.gd 纯逻辑，本脚本只做表现并监听 session 信号。
const RunSessionScript := preload("res://logic/run_session.gd")
const JudgementSystemScript := preload("res://logic/judgement_system.gd")
var session := RunSessionScript.new()
var t := 0.0
var movers: Array = []
var obstacles: Array = []
var avatar: Avatar
var perception: PerceptionClient
var cam: Camera3D
var sun: DirectionalLight3D
# 以下状态委托给 session（双人每实例一份），保持既有读写点不变
var score: int:
	get: return session.score
	set(v): session.score = v
var combo: int:
	get: return session.combo
	set(v): session.combo = v
var dist: float:
	get: return session.dist
	set(v): session.dist = v
var action_name := ""
var action_t := 0.0
var shake := 0.0
var flash := 0.0
var hud_score: Label
var hud_lives: Label
var hud_sub: Label
var hud_next: Label
var hud_popup: Label
var popup_t := 0.0
var flash_rect: ColorRect
var resolved: int:
	get: return session.resolved
	set(v): session.resolved = v
var sfx_pool: Array = []
var sfx_idx := 0
var milestone_m: int:
	get: return session.milestone_m
	set(v): session.milestone_m = v
var state := "lobby"  # lobby/select/countdown/play/result
var state_t := 0.0
var lives: int:
	get: return session.lives
	set(v): session.lives = v
var max_combo: int:
	get: return session.max_combo
	set(v): session.max_combo = v
var best := {"score": 0, "dist": 0}
var demo := false
var ui_layer: CanvasLayer
var ui_panel: PanelContainer
var ui_title: Label
var ui_body: Label
var ui_hint: Label
var ui_count: Label
var sel_idx := 0
# 角色组（2026-12-29 v21）：KayKit 为默认主角组（与低多边形背景同风格），
# Quaternius 现代装补充，VRM/机器人/雪人保留可选
const MODELS := ["游侠", "骑士", "休闲女孩", "休闲男孩", "活力少女", "Fumiriya", "机器人", "雪人", "Q版少女"]
const MODEL_PATHS := ["res://assets/characters/KayKit_Rogue.glb",
	"res://assets/characters/KayKit_Knight.glb",
	"res://assets/characters/Casual_Female.gltf",
	"res://assets/characters/Casual_Male.gltf",
	"res://assets/AvatarSample_A.vrm", "res://assets/Fumiriya.vrm",
	"res://assets/Robot.glb", "res://assets/Yeti.gltf", "res://assets/AvatarSample_A.vrm"]
const MODEL_NOTES := ["CC0 · KayKit", "CC0 · KayKit", "CC0 · Quaternius", "CC0 · Quaternius",
	"", "CC0 · VRoid Project", "CC0 · Quaternius", "CC0 · Quaternius", "比例演示"]
# 模型原生身高不一（KayKit/Quaternius 约3.3m/机器人约3m/雪人约2.1m），缩放至约1.6m占屏
const MODEL_SCALES := [Vector3.ONE * 0.62, Vector3.ONE * 0.62,
	Vector3.ONE * 0.505, Vector3.ONE * 0.487,
	Vector3.ONE, Vector3.ONE, Vector3.ONE * 0.42,
	Vector3.ONE * 0.68, Vector3(1.15, 0.95, 1.15)]
# 非 VRM 描边宽度（本地单位；机器人网格厘米级）
const MODEL_OUTLINE := [0.018, 0.018, 0.022, 0.022, 0.0, 0.0, 0.00012, 0.012, 0.0]
const MODEL_HIPS_SCALE := [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.01, 1.0, 1.0]
# 非 VRM 骨骼与动捕片段约定不同，改用模型自带动画 + 程序叠加
const MODEL_NATIVE := [true, true, true, true, false, false, true, true, false]
# native 模型脚底偏移（缩放后米）：KayKit 原点在脚下约0.16m
const MODEL_Y_OFFSET := [0.16, 0.16, 0.01, 0.01, 0.0, 0.0, 0.0, 0.0, 0.0]
const Q_IDX := 8  # Q版少女下标
# native 动作映射：跑/跳/出拳/摘星用自带 clip，蹲无 clip 的程序叠加（squat=""）
const MODEL_ANIMS := [
	{"idle": "Idle", "run": "Running_A", "jump": "Jump_Full_Short",
		"punch": "Unarmed_Melee_Attack_Punch_A", "star": "Cheer", "squat": ""},
	{"idle": "Idle", "run": "Running_A", "jump": "Jump_Full_Short",
		"punch": "Unarmed_Melee_Attack_Punch_A", "star": "Cheer", "squat": ""},
	{"idle": "Idle", "run": "Run", "jump": "Jump", "punch": "Punch",
		"star": "Victory", "squat": ""},
	{"idle": "Idle", "run": "Run", "jump": "Jump", "punch": "Punch",
		"star": "Victory", "squat": ""},
	{}, {},
	{"idle": "Idle", "run": "Running", "jump": "Jump", "punch": "Punch",
		"star": "Wave", "squat": ""},
	{"idle": "Idle", "run": "Run", "jump": "Jump", "punch": "Punch",
		"star": "Wave", "squat": "Duck"},
	{}]
var sel2_idx := -1  # 双人 P2 角色，-1=自动取下一人物
const SFX := {"success": "res://assets/audio/success.ogg",
	"fail": "res://assets/audio/fail.ogg", "hit": "res://assets/audio/hit.ogg",
	"punch": "res://assets/audio/punch.ogg", "coin": "res://assets/audio/coin.ogg",
	"jump": "res://assets/audio/jump.ogg", "squat": "res://assets/audio/squat.ogg",
	"star": "res://assets/audio/star.ogg", "combo": "res://assets/audio/combo.ogg",
	"milestone": "res://assets/audio/milestone.ogg"}
var freeze_pose := ""
var freeze_frames := 0
var debug_arm := 999.0
var debug_elbow := 999.0
var debug_axis := 0
var debug_side := false
var debug_vec := Vector3(999,0,0)
const SPEED := 8.5
const KINDS := ["mudpit", "bar", "star_left", "brick", "beam", "puddle", "star_right", "mudpit"]
const LABELS := {"mudpit": "跳过泥坑！", "bar": "下蹲！",
	"star_left": "左手摘星！", "star_right": "右手摘星！",
	"brick": "出拳！", "beam": "单脚平衡！", "puddle": "高抬腿过水洼！"}
# 单字徽章（v29 引入，v30 起仅教学模式显示）：正式跑酷去掉跳/蹲/拳等
# 徽章与文字标签提示，靠地面动作色垫 + 障碍形状/颜色区分；教学保留提示
const BADGES := {"mudpit": "跳", "bar": "蹲", "star_left": "左",
	"star_right": "右", "brick": "拳", "beam": "衡", "puddle": "抬"}
# 判定事件名（与 perception 协议对齐）
const EVENTS := {"mudpit": "JUMP", "bar": "SQUAT", "star_left": "RAISE_LEFT",
	"star_right": "RAISE_RIGHT", "brick": "PUNCH", "beam": "BALANCE",
	"puddle": "HIGH_KNEE"}
# 感知事件 -> 判定 kind。感知端斜上伸手只发 HAND_LEFT_UP/HAND_RIGHT_UP
# （不再同时发 RAISE_*，避免律动双触发），跑酷里等同 RAISE_LEFT/RIGHT 抓星。
const EVENT_TO_KIND := {"JUMP": "mudpit", "SQUAT": "bar",
	"RAISE_LEFT": "star_left", "HAND_LEFT_UP": "star_left",
	"RAISE_RIGHT": "star_right", "HAND_RIGHT_UP": "star_right",
	"PUNCH": "brick", "BALANCE": "beam", "HIGH_KNEE": "puddle"}
# 障碍颜色编码（标签/HUD 同色）：跳=橙 蹲=红 拳=紫 星=金 单脚=青 高抬腿=蓝
# v28 六技调色：拳由橙改紫，与跳的橙拉开（RULES §3/§11 同步）；
# 泥坑必须与浅水洼拉开（RULES §3 硬规则）：田园=暖棕，未来=品红能量坑（见 _kind_color）
const KIND_COLORS := {"mudpit": Color(0.95, 0.55, 0.18), "bar": Color(0.96, 0.30, 0.32),
	"star_left": Color(1.0, 0.78, 0.16), "star_right": Color(1.0, 0.78, 0.16),
	"brick": Color(0.62, 0.36, 0.96), "beam": Color(0.16, 0.85, 0.80),
	"puddle": Color(0.22, 0.62, 1.0)}
# 全局色板（16 色内，v28）：场景/障碍/UI 取色以此为准，新增颜色先入板再用
const PALETTE := {
	"sky": Color(0.30, 0.60, 0.92), "horizon": Color(0.78, 0.92, 0.98),
	"grass": Color(0.25, 0.59, 0.32), "grass_dark": Color(0.20, 0.53, 0.30),
	"dirt": Color(0.79, 0.61, 0.42), "dirt_dark": Color(0.71, 0.53, 0.36),
	"cream": Color(0.98, 0.94, 0.84), "wood": Color(0.62, 0.44, 0.30),
	"jump_orange": Color(0.95, 0.55, 0.18), "squat_red": Color(0.96, 0.30, 0.32),
	"punch_purple": Color(0.62, 0.36, 0.96), "star_gold": Color(1.0, 0.78, 0.16),
	"balance_teal": Color(0.16, 0.85, 0.80), "knee_blue": Color(0.22, 0.62, 1.0),
	"slate": Color(0.27, 0.32, 0.44), "neon": Color(0.16, 0.72, 1.0)}
# 程序化表面（tools/make_surface_textures.py 生成）：噪点 albedo + 法线 + 粗糙度
const SURFACES := {
	"grass": {"uv": Vector2(26, 34), "normal": 0.55, "spec": 0.06},
	"dirt": {"uv": Vector2(1.7, 2.2), "normal": 0.8, "spec": 0.10},
	"mud": {"uv": Vector2(2.2, 2.2), "normal": 0.9, "spec": 0.45},
	"water": {"uv": Vector2(2.4, 2.4), "normal": 0.65, "spec": 1.0},
	"slate": {"uv": Vector2(1.7, 2.2), "normal": 0.85, "spec": 0.5},
	"brick": {"uv": Vector2(2.2, 1.7), "normal": 0.7, "spec": 0.22}}
# Kenney 青绿 -> 奶油色系（按材质名校正）
const KENNEY_RECOLOR := {"leafsGreen": Color(0.35, 0.63, 0.33),
	"leafsDark": Color(0.25, 0.5, 0.31), "grass": Color(0.41, 0.65, 0.37),
	"woodBark": Color(0.64, 0.46, 0.32), "woodBarkDark": Color(0.54, 0.4, 0.3),
	"dirt": Color(0.74, 0.6, 0.46)}
const TOON := preload("res://assets/shaders/toon.gdshader")
const TOON_ALPHA := preload("res://assets/shaders/toon_transparent.gdshader")
const TOON_CULLOFF := preload("res://assets/shaders/toon_culloff.gdshader")
const OUTLINE := preload("res://assets/shaders/outline.gdshader")
# 远景裁剪距离：雾终点 105m + 余量，超出后在雾里不可见
const VIEW_RANGE := 110.0
static var _mat_cache := {}
var record := false
var demo_countdown := false
# 粒子与 UI 动效
var dust: CPUParticles3D
var hud_panel: PanelContainer
var hud_next_panel: PanelContainer
var last_next_kind := ""
var last_count_text := ""
var fxshot := false
var fx_frames := 0
var _prev_action := ""
var _result_tween: Tween
# 开发观测（阶段 0 基线工具）：--shot=<png> 第 N 帧截图退出；--perf 每 30 帧打印 draw call/帧时间
var shot_path := ""
var shot_frame := 24
var shot_frames := 0
var shot_taken := false
var perf_log := false
var perf_frames := 0
var perf_accum := 0.0
# 双人分屏：主实例做协调器，左右 SubViewport 各嵌一个 embedded 实例（独立 World3D）
var embedded := false
var player_id := 0
var peer: Node = null
var mode_2p := false
var record2p := false
var two_p_layer: CanvasLayer = null
var _hidden_children: Array = []  # 双人开始时被隐藏的主实例节点，退出时按原状恢复
var two_p_players: Array = []
var two_p_done := false
var two_p_t := 0.0
var two_p_result_t := 0.0
var two_p_timer_label: Label
var two_p_result_panel: PanelContainer
var two_p_result_body: Label
# 道具系统
const ITEM_NAMES := {"glide": "滑行路", "attack": "加砖墙", "shield": "护盾", "double": "双倍分"}
var item: String:
	get: return session.item
	set(v): session.item = v
var shield: bool:
	get: return session.shield
	set(v): session.shield = v
var double_t: float:
	get: return session.double_t
	set(v): session.double_t = v
var glide_t: float:
	get: return session.glide_t
	set(v): session.glide_t = v
var success_count: int:
	get: return session.success_count
	set(v): session.success_count = v
var item_use_t := -1.0
var demo_item_queue: Array = []
var glide_board: MeshInstance3D
# 人物扎实感（v17）：接触阴影/双脚 AO/触地校正
var blob_shadow: MeshInstance3D
var player_ring: MeshInstance3D  # 玩家色脚下光环（v29）
var cam_panel: PanelContainer  # 右上摄像头状态小窗占位（v29）
var cam_status: Label
var cam_dot: PanelContainer
var foot_blobs: Array = []
var ground_offset := 0.0
var ground_clamp := 0.12
var shadow_alpha_scale := 1.0  # 接触阴影强度系数（未来夜景 0.35）
var _strike_phase := 0
# 关卡主题：pastoral 田园 / future 未来赛道（科幻霓虹）。static 跨场景重载保留，
# 大厅按 T 切换后 reload_current_scene 重建；双人 embedded 实例共用同一选择。
static var theme_choice := "pastoral"
var theme := "pastoral"
# 开发慢速开关：默认关；大厅 F9 或命令行 --slow 开启，static 跨主题重载保留。
# 用 Engine.time_scale 统一缩放 delta，障碍/动画/粒子/UI 同步 0.5x，不改判定数值。
static var dev_slow := false
# 画质档（毛边修复）：高=MSAA4+FXAA+1.25x超采样 / 中=MSAA2+FXAA / 低=关AA+0.85x
# 默认中档（N100 核显 1080p 建议中档）；F10 切换，static 跨主题重载保留
static var quality := 1
const QUALITY_NAMES := ["低", "中", "高"]
# 设置/暂停/新手引导（v20）：设置跨主题重载与双人实例共享，存 user://settings.json
static var music_volume := 80  # 0-100
static var sfx_volume := 90
static var tutorial_done := false
static var settings_loaded := false
static var settings_reopen := false  # 主题切换重载后自动重开设置
var bgm_player: AudioStreamPlayer
var settings_open := false
var settings_idx := 0
var settings_panel: CanvasLayer
var settings_body: Label
var settings_return := "lobby"  # lobby / pause
var paused_game := false
var pause_idx := 0
var pause_panel: CanvasLayer
var pause_body: Label
const TUTORIAL_KINDS := ["mudpit", "bar", "star_left", "star_right", "brick", "beam", "puddle"]
const TUTORIAL_KEYS := {"mudpit": "W", "bar": "S", "star_left": "Q", "star_right": "E",
	"brick": "F", "beam": "R", "puddle": "T"}
const TUTORIAL_TIPS := {"mudpit": "跳起来，越过泥坑", "bar": "蹲下，躲过横杆",
	"star_left": "举起左手，摘下金星", "star_right": "举起右手，摘下金星",
	"brick": "向前出拳，打碎砖墙", "beam": "单脚站稳，保持平衡",
	"puddle": "快速高抬腿，踏过水洼"}
var tutorial_idx := 0
var tutorial_wait := 0.0
var tutorial_msg := ""
var tutorial_panel: PanelContainer
var tutorial_body: Label
var record_v20 := false
var v20_stage := 0
# 游戏选择（v22）：大厅 G 切换跑酷/律动跟练，static 跨场景保留选择
static var game_choice := "runner"  # runner / rhythm
var record_v22 := false
var v22_stage := 0
var v20_t := 0.0
var v20_last_ms := 0

func _apply_quality() -> void:
	if embedded:
		return
	var vp := get_viewport()
	match quality:
		2:
			vp.msaa_3d = Viewport.MSAA_4X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.scaling_3d_scale = 1.25
		1:
			vp.msaa_3d = Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.scaling_3d_scale = 1.0
		0:
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			vp.scaling_3d_scale = 0.85
	_apply_shadow_quality()

func _apply_shadow_quality() -> void:
	# 阴影档位：高=4 级联/60m、中=2 级联/45m、低=2 级联/35m
	if sun == null:
		return
	match quality:
		2:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_max_distance = 60.0
		1:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_max_distance = 45.0
		0:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_max_distance = 35.0
	RenderingServer.directional_shadow_atlas_set_size(4096 if quality >= 2 else 2048, false)
	# 六技柔和阴影：blur 随档位，法线偏移加大防法线贴图地面痤疮
	sun.shadow_blur = [0.8, 1.3, 1.8][quality]
	sun.shadow_bias = 0.18
	sun.shadow_normal_bias = 0.9

func _is_future() -> bool:
	return theme == "future"

func _kind_color(kind: String) -> Color:
	# 未来主题的泥坑是品红能量坑：与蓝色水洼/蓝色能量墙拉开，语义仍是「跳」
	if _is_future() and kind == "mudpit":
		return Color(0.86, 0.42, 0.86)
	return KIND_COLORS[kind]

func _load_settings() -> void:
	if settings_loaded:
		return
	settings_loaded = true
	if FileAccess.file_exists("user://settings.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("user://settings.json"))
		if d is Dictionary:
			music_volume = clampi(int(d.get("music_volume", music_volume)), 0, 100)
			sfx_volume = clampi(int(d.get("sfx_volume", sfx_volume)), 0, 100)
			quality = clampi(int(d.get("quality", quality)), 0, 2)
			theme_choice = str(d.get("theme", theme_choice))
			dev_slow = bool(d.get("dev_slow", dev_slow))
			tutorial_done = bool(d.get("tutorial_done", false))

func _save_settings() -> void:
	var f := FileAccess.open("user://settings.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({
			"music_volume": music_volume, "sfx_volume": sfx_volume,
			"quality": quality, "theme": theme_choice,
			"dev_slow": dev_slow, "tutorial_done": tutorial_done}))

func _vol_db(pct: int) -> float:
	return -80.0 if pct <= 0 else linear_to_db(float(pct) / 100.0)

func _apply_audio_settings() -> void:
	if bgm_player != null:
		bgm_player.volume_db = -18.0 + _vol_db(music_volume)

func _settings_rows() -> Array:
	return [
		"音乐音量　◀ %d ▶" % music_volume,
		"音效音量　◀ %d ▶" % sfx_volume,
		"画质档位　◀ %s ▶" % QUALITY_NAMES[quality],
		"关卡主题　◀ %s ▶" % ("未来赛道" if theme_choice == "future" else "田园"),
		"开发半速　◀ %s ▶" % ("开" if dev_slow else "关"),
		"键位查看　回车查看",
		"新手引导　回车进入",
		"返回",
	]

func _refresh_settings() -> void:
	if settings_body == null:
		return
	var rows := _settings_rows()
	var lines: Array = []
	for i in range(rows.size()):
		lines.append(("▶ " if i == settings_idx else "　") + rows[i])
	settings_body.text = "\n".join(lines)

func _open_settings(from: String) -> void:
	settings_return = from
	settings_open = true
	settings_idx = 0
	if settings_panel != null:
		settings_panel.visible = true
	_refresh_settings()

func _close_settings() -> void:
	settings_open = false
	if settings_panel != null:
		settings_panel.visible = false
	_save_settings()
	if settings_return == "lobby" and state == "lobby":
		_refresh_lobby_text()
	elif settings_return == "pause":
		_refresh_pause()

func _settings_adjust(dir: int) -> void:
	match settings_idx:
		0:
			music_volume = clampi(music_volume + dir * 10, 0, 100)
			_apply_audio_settings()
		1:
			sfx_volume = clampi(sfx_volume + dir * 10, 0, 100)
			play_sfx("coin", 1.0, -10.0)
		2:
			quality = clampi(quality + dir, 0, 2)
			_apply_quality()
		3:
			theme_choice = "pastoral" if theme_choice == "future" else "future"
			_save_settings()
			_refresh_settings()
			if settings_return == "lobby":
				settings_reopen = true
				get_tree().reload_current_scene()
			return  # 暂停中改主题：回大厅后生效，不打断本局
		4:
			dev_slow = not dev_slow
			if not paused_game:
				_apply_dev_slow()
	_save_settings()
	_refresh_settings()

func _settings_activate() -> void:
	match settings_idx:
		5:
			settings_body.text = "单人/P1：W跳 S蹲 Q左手 E右手\nF出拳 R单脚 T高抬腿 空格道具\n双人P2：↑跳 ↓蹲 1左手 2右手\n3出拳 4单脚 5高抬腿 回车道具\nEsc暂停 · F9半速 · F10画质\n摄像头版：做对应动作即可\n\n按任意方向键返回设置"
			settings_idx = 5
		6:
			_close_settings()
			if paused_game:
				_resume_game()
			if two_p_layer != null:
				_exit_two_player()
			_enter_state("tutorial")
		7:
			_close_settings()
		_:
			_settings_adjust(1)

func _build_overlay_panel(title: String, w: float, h: float) -> Array:
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.06, 0.12, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -w * 0.5; panel.offset_right = w * 0.5
	panel.offset_top = -h * 0.5; panel.offset_bottom = h * 0.5
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 1.0, 1.0, 0.98)
	sb.set_corner_radius_all(28)
	sb.set_content_margin_all(34)
	sb.border_width_bottom = 6
	sb.border_color = Color(0.35, 0.62, 0.95)
	panel.add_theme_stylebox_override("panel", sb)
	layer.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	panel.add_child(vb)
	var t := Label.new()
	t.text = title
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_override("font", _ui_font())
	t.add_theme_font_size_override("font_size", 52)
	t.add_theme_color_override("font_color", Color(0.16, 0.36, 0.42))
	vb.add_child(t)
	var body := Label.new()
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_theme_font_override("font", _ui_font())
	body.add_theme_font_size_override("font_size", 34)
	body.add_theme_color_override("font_color", Color(0.22, 0.2, 0.16))
	vb.add_child(body)
	var hint := Label.new()
	hint.text = "↑↓选择 · ←→调整 · 回车确认 · Esc返回"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_override("font", _ui_font())
	hint.add_theme_font_size_override("font_size", 26)
	hint.add_theme_color_override("font_color", Color(0.45, 0.55, 0.5))
	vb.add_child(hint)
	layer.visible = false
	return [layer, body]

func _build_settings_pause_ui() -> void:
	if embedded:
		return
	var s := _build_overlay_panel("设置", 700, 680)
	settings_panel = s[0]
	settings_body = s[1]
	settings_body.add_theme_font_size_override("font_size", 31)
	var p := _build_overlay_panel("已暂停", 560, 520)
	pause_panel = p[0]
	pause_body = p[1]

func _refresh_pause() -> void:
	if pause_body == null:
		return
	var rows := ["继续游戏", "重新开始", "设置", "回大厅"]
	var lines: Array = []
	for i in range(rows.size()):
		lines.append(("▶ " if i == pause_idx else "　") + rows[i])
	pause_body.text = "\n".join(lines)

func _pause_game() -> void:
	if paused_game or settings_open:
		return
	paused_game = true
	pause_idx = 0
	Engine.time_scale = 0.0  # 全局冻结：障碍/动画/粒子/UI/双人同步停
	if bgm_player != null:
		bgm_player.stream_paused = true
	if pause_panel != null:
		pause_panel.visible = true
	_refresh_pause()

func _resume_game() -> void:
	paused_game = false
	if pause_panel != null:
		pause_panel.visible = false
	_apply_dev_slow()
	if bgm_player != null:
		bgm_player.stream_paused = false

func _pause_activate() -> void:
	match pause_idx:
		0:
			_resume_game()
		1:
			_resume_game()
			if two_p_layer != null:
				_start_two_player()
			else:
				_enter_state("countdown")
		2:
			if pause_panel != null:
				pause_panel.visible = false
			_open_settings("pause")
		3:
			_resume_game()
			if two_p_layer != null:
				_exit_two_player()
			else:
				_enter_state("lobby")
			if theme_choice != theme:
				get_tree().reload_current_scene()  # 暂停中改的主题回大厅生效

func _shadow_tint_for(c: Color) -> Color:
	# 阴影色随材质类别走：绿叶偏青蓝、暖色物体暖阴影、冷色/灰保持蓝紫
	if c.g > c.r and c.g >= c.b:
		return Color(0.46, 0.60, 0.74)
	if c.r > c.b + 0.08:
		return Color(0.72, 0.58, 0.64)
	return Color(0.58, 0.64, 0.98)

func mat(c: Color, outline := 0.0, emission := Color(0, 0, 0), tex: Texture2D = null, alpha_cutoff := 0.0, surface := "") -> ShaderMaterial:
	# toon 色阶材质（带缓存，路段/道具共用）；outline>0 时加反转外壳描边
	# alpha_cutoff>0 为叶卡 alpha 镂空（双面渲染，不描边否则变实心团）
	# 缓存跨实例共享（双人两个 embedded 实例省一半材质/shader variant），
	# key 带 embedded 标志：分屏实例不建描边 next_pass，不能共用主实例的材质
	var key := "%s|%.3f|%s|%s|%.2f|%s|%s" % [c, outline, emission,
		tex.resource_path if tex else "", alpha_cutoff, "e" if embedded else "m", surface]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := ShaderMaterial.new()
	m.shader = TOON_CULLOFF if alpha_cutoff > 0.01 else (TOON_ALPHA if c.a < 0.999 else TOON)
	if alpha_cutoff > 0.01:
		m.set_shader_parameter("alpha_cutoff", alpha_cutoff)
	m.set_shader_parameter("albedo_color", c)
	m.set_shader_parameter("shadow_tint", _shadow_tint_for(c))
	if tex != null:
		m.set_shader_parameter("albedo_texture", tex)
		m.set_shader_parameter("use_texture", 1.0)
	if surface != "" and SURFACES.has(surface):
		# 六技表面：噪点 albedo 调制（不改色相）+ 法线立体 + 粗糙度高光
		var cfg: Dictionary = SURFACES[surface]
		var base := "mud" if surface == "water" else surface
		if c.a >= 0.999:
			m.set_shader_parameter("albedo_texture",
				load("res://assets/textures/%s_albedo.png" % base))
			m.set_shader_parameter("use_texture", 1.0)
		m.set_shader_parameter("normal_texture",
			load("res://assets/textures/%s_normal.png" % base))
		m.set_shader_parameter("roughness_texture",
			load("res://assets/textures/%s_rough.png" % base))
		m.set_shader_parameter("use_surface", 1.0)
		m.set_shader_parameter("uv_scale", cfg["uv"])
		m.set_shader_parameter("normal_strength", cfg["normal"])
		m.set_shader_parameter("specular_strength", cfg["spec"])
	if emission != Color(0, 0, 0):
		m.set_shader_parameter("emission_color", emission)
		m.set_shader_parameter("emission_energy", 1.4)
	if outline > 0.0 and not embedded:
		# 分屏关描边 next_pass：双视口 draw call 翻倍，N100 性能优先（toon 色阶仍在）
		var om := ShaderMaterial.new()
		om.shader = OUTLINE
		om.set_shader_parameter("outline_width", outline)
		m.next_pass = om
	_mat_cache[key] = m
	return m

func _set_view_range(node: Node, r: float = VIEW_RANGE) -> void:
	# 远景裁剪：超过雾终点的物体不再提交绘制（阴影通道由 shadow max_distance 自行剔除）
	if node is MeshInstance3D:
		(node as MeshInstance3D).visibility_range_end = r
	for c in node.get_children():
		_set_view_range(c, r)

func _stylize(node: Node, outline := 0.012) -> void:
	# Kenney 模型批量换 toon 材质：保留贴图，纯色按材质名校正到奶油色系
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for i in range(mi.mesh.get_surface_count()):
			var src: Material = mi.get_surface_override_material(i)
			if src == null:
				src = mi.mesh.surface_get_material(i)
			if src is StandardMaterial3D:
				var sm := src as StandardMaterial3D
				var c: Color = KENNEY_RECOLOR.get(sm.resource_name, sm.albedo_color)
				if sm.albedo_texture != null:
					c = Color(1.0, 0.97, 0.92)  # colormap/树皮/叶贴图暖色校正
				var nm := sm.resource_name
				var is_leaf: bool = nm.begins_with("Leaves") or nm.begins_with("Flowers") or nm == "Grass"
				var tex: Texture2D = sm.albedo_texture
				if nm == "Leaves_TwistedTree":
					tex = preload("res://assets/quaternius/leaves_green.png")  # 原贴图是红秋叶
				mi.set_surface_override_material(i, mat(c,
					0.0 if is_leaf else outline, Color(0, 0, 0), tex,
					0.42 if is_leaf else 0.0))
		mi.visibility_range_end = VIEW_RANGE
	for ch in node.get_children():
		_stylize(ch, outline)

static var _outline_mat_cache: ShaderMaterial = null

func _outline_mat() -> ShaderMaterial:
	if _outline_mat_cache == null:
		_outline_mat_cache = ShaderMaterial.new()
		_outline_mat_cache.shader = OUTLINE
		_outline_mat_cache.set_shader_parameter("outline_width", 0.0)  # 几何已在网格里外扩好了
	return _outline_mat_cache

func _outline_shell(prim: PrimitiveMesh, width: float) -> MeshInstance3D:
	# 硬边模型（Box/Cylinder）描边外扩：原 next_pass 用面片法线外扩，矩形棱边处各面各走各的 →
	# 描边在转角裂成一截截。这里按顶点位置焊接求平均法线，沿平滑法线外扩，棱角处连续。
	var arrays: Array = prim.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var acc := {}
	for i in range(verts.size()):
		var key := Vector3i(roundi(verts[i].x * 1000.0), roundi(verts[i].y * 1000.0), roundi(verts[i].z * 1000.0))
		acc[key] = (acc.get(key, Vector3.ZERO) as Vector3) + norms[i]
	var out_v := PackedVector3Array()
	out_v.resize(verts.size())
	var out_n := PackedVector3Array()
	out_n.resize(verts.size())
	for i in range(verts.size()):
		var key := Vector3i(roundi(verts[i].x * 1000.0), roundi(verts[i].y * 1000.0), roundi(verts[i].z * 1000.0))
		var sn: Vector3 = (acc[key] as Vector3).normalized()
		out_n[i] = sn
		out_v[i] = verts[i] + sn * width
	var na := []
	na.resize(Mesh.ARRAY_MAX)
	na[Mesh.ARRAY_VERTEX] = out_v
	na[Mesh.ARRAY_NORMAL] = out_n
	if arrays[Mesh.ARRAY_INDEX] != null and (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0:
		na[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, na)
	var omi := MeshInstance3D.new()
	omi.mesh = am
	omi.material_override = _outline_mat()
	omi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return omi

func box(parent: Node3D, size: Vector3, pos: Vector3, c: Color, outline := 0.0, surface := "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	if size.x > 3.0 and size.y < 0.2:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if outline > 0.0 and not embedded:
		mi.material_override = mat(c, 0.0, Color(0, 0, 0), null, 0.0, surface)
		mi.add_child(_outline_shell(b, outline))
	else:
		mi.material_override = mat(c, outline, Color(0, 0, 0), null, 0.0, surface)
	mi.position = pos
	parent.add_child(mi)
	return mi

func ball(parent: Node3D, r: float, pos: Vector3, c: Color, outline := 0.0, emission := Color(0, 0, 0)) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2
	s.radial_segments = 16
	s.rings = 8
	mi.mesh = s
	mi.material_override = mat(c, outline, emission)
	mi.position = pos
	parent.add_child(mi)
	return mi

func cone(parent: Node3D, r: float, h: float, pos: Vector3, c: Color, outline := 0.0, emission := Color(0, 0, 0)) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := CylinderMesh.new()
	s.top_radius = 0.0
	s.bottom_radius = r
	s.height = h
	s.radial_segments = 12
	mi.mesh = s
	if outline > 0.0 and not embedded:
		mi.material_override = mat(c, 0.0, emission)
		mi.add_child(_outline_shell(s, outline))
	else:
		mi.material_override = mat(c, outline, emission)
	mi.position = pos
	parent.add_child(mi)
	return mi

func cyl(parent: Node3D, r: float, h: float, pos: Vector3, c: Color, outline := 0.0, surface := "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := CylinderMesh.new()
	s.top_radius = r
	s.bottom_radius = r
	s.height = h
	s.radial_segments = 14
	mi.mesh = s
	if outline > 0.0 and not embedded:
		mi.material_override = mat(c, 0.0, Color(0, 0, 0), null, 0.0, surface)
		mi.add_child(_outline_shell(s, outline))
	else:
		mi.material_override = mat(c, outline, Color(0, 0, 0), null, 0.0, surface)
	mi.position = pos
	parent.add_child(mi)
	return mi

func _apply_dev_slow() -> void:
	Engine.time_scale = 0.5 if dev_slow else 1.0

func _toggle_dev_slow() -> void:
	dev_slow = not dev_slow
	_apply_dev_slow()
	if state == "lobby":
		_refresh_lobby_text()

func _apply_idle_pose(delta: float) -> void:
	# 待机真因：UAL idle 片段本身是重心偏一侧的休闲站姿，骨盆扭转 +
	# 右小腿大角度扭转，腿呈交叉。保留上半身呼吸/轻摆，下半身与骨盆
	# 旋转归零到模型 rest 站姿，双腿平行微分、脚尖向前。
	var pose: Dictionary = avatar.clip_pose("idle", t)
	var bones: Dictionary = pose["bones"]
	for std_name in ["hips", "leftUpperLeg", "rightUpperLeg",
			"leftLowerLeg", "rightLowerLeg", "leftFoot", "rightFoot",
			"leftToes", "rightToes"]:
		if bones.has(std_name):
			bones[std_name] = Quaternion.IDENTITY
	pose["bones"] = bones
	avatar.apply_clip_pose(pose)
	# 大腿略外分、小腿回收，脚距约一拳宽，不并脚僵立也不交叉
	avatar.set_bone_direction("leftUpperLeg", Vector3(0.10, -1.0, 0.0), "leftLowerLeg")
	avatar.set_bone_direction("rightUpperLeg", Vector3(-0.10, -1.0, 0.0), "rightLowerLeg")
	avatar.set_bone_direction("leftLowerLeg", Vector3(-0.035, -1.0, 0.0), "leftFoot")
	avatar.set_bone_direction("rightLowerLeg", Vector3(0.035, -1.0, 0.0), "rightFoot")
	# 手臂同步改自然下垂（idle 片段原手臂前伸偏僵），只留呼吸微摆
	var sway := sin(t * 1.4) * 0.03
	avatar.set_arm_directions(
		Vector3(0.20, -1.0, 0.03 + sway), Vector3(0.16, -0.88, 0.30),
		Vector3(-0.20, -1.0, 0.03 - sway), Vector3(-0.16, -0.88, 0.30))
	avatar.apply_proportions()
	_ground_avatar(delta)

func _ready() -> void:
	# 规则层信号 -> 表现反馈（飘字/粒子/音效/震屏），规则不反向依赖表现
	session.milestone_reached.connect(_on_milestone_reached)
	session.obstacle_resolved.connect(_on_obstacle_resolved)
	session.item_granted.connect(_on_item_granted)
	session.item_used.connect(_on_item_used)
	_load_settings()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pose="):
			freeze_pose = arg.trim_prefix("--pose=")
		elif arg.begins_with("--arm="):
			debug_arm = float(arg.trim_prefix("--arm="))
		elif arg.begins_with("--elbow="):
			debug_elbow = float(arg.trim_prefix("--elbow="))
		elif arg.begins_with("--axis="):
			debug_axis = int(arg.trim_prefix("--axis="))
		elif arg.begins_with("--vec="):
			var parts = arg.trim_prefix("--vec=").split(",")
			debug_vec = Vector3(float(parts[0]), float(parts[1]), float(parts[2]))
		elif arg == "--sidecam":
			debug_side = true
		elif arg.begins_with("--model="):
			if not embedded:  # 分屏实例角色由协调器指定，勿被命令行覆盖
				sel_idx = clamp(int(arg.trim_prefix("--model=")), 0, MODELS.size() - 1)
		elif arg.begins_with("--model2="):
			if not embedded:
				sel2_idx = clamp(int(arg.trim_prefix("--model2=")), 0, MODELS.size() - 1)
		elif arg == "--demo":
			demo = true
		elif arg == "--record":
			demo = true
			record = true
		elif arg == "--fxshot":
			demo = true
			fxshot = true
		elif arg.begins_with("--theme="):
			theme_choice = arg.trim_prefix("--theme=")
		elif arg == "--demo2p":
			demo = true
			mode_2p = true
		elif arg == "--record2p":
			demo = true
			mode_2p = true
			record2p = true
		elif arg.begins_with("--quality="):
			quality = clamp(int(arg.trim_prefix("--quality=")), 0, 2)
		elif arg == "--slow":
			dev_slow = true
		elif arg == "--demo-countdown":
			demo = true
			demo_countdown = true
		elif arg == "--record-v20":
			demo = true
			record_v20 = true
		elif arg == "--rhythm" and not embedded:
			game_choice = "rhythm"
			get_tree().change_scene_to_file.call_deferred("res://rhythm.tscn")
			return
		elif arg in ["--record-v22", "--record-v23", "--record-v24", "--record-v25", "--record-v26", "--record-v27"] and not embedded:
			demo = true  # 绕过首次引导；流程由 _v22_tick 驱动
			record_v22 = true
		elif arg.begins_with("--shot="):
			shot_path = arg.trim_prefix("--shot=")
		elif arg.begins_with("--shot-frame="):
			shot_frame = int(arg.trim_prefix("--shot-frame="))
		elif arg == "--perf":
			perf_log = true
	_apply_dev_slow()
	_apply_quality()
	theme = theme_choice
	var future := _is_future()
	# --- 环境与光照（修过曝：低环境光 + 线性色调 + 深色天空） ---
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	if future:  # 深蓝夜空
		sm.sky_top_color = Color(0.015, 0.05, 0.16)
		sm.sky_horizon_color = Color(0.08, 0.2, 0.42)
		sm.ground_bottom_color = Color(0.02, 0.05, 0.12)
		sm.ground_horizon_color = Color(0.08, 0.2, 0.42)
	else:
		sm.sky_top_color = PALETTE["sky"]
		sm.sky_horizon_color = PALETTE["horizon"]
		sm.ground_bottom_color = Color(0.34, 0.52, 0.34)
		sm.ground_horizon_color = PALETTE["horizon"]
	sm.sun_angle_max = 30.0
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.58, 1.0) if future else Color(0.72, 0.82, 1.0)
	# 六技调色（v28）：饱和度 >=1.0 治偏灰、亮度回 1.0、环境光抬升；
	# 人物色阶靠 toon/MToon 自身分档，ambient 0.24 不再冲淡（旧 0.12 画面发脏）
	env.ambient_light_energy = 0.26 if future else 0.24
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.adjustment_enabled = true
	env.adjustment_brightness = 0.98
	env.adjustment_saturation = 1.12 if future else 1.07
	env.adjustment_contrast = 1.05
	# 远景雾：深度层次，颜色与地平线一致
	# 必须显式 fog_mode=DEPTH：默认 EXPONENTIAL 只看 fog_density(0)，深度区间被忽略，
	# 雾会被静默关闭（此前正是如此）。
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.06, 0.16, 0.38) if future else PALETTE["horizon"]
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.15
	env.fog_density = 0.0
	env.fog_depth_begin = 42.0
	env.fog_depth_end = 105.0
	env.fog_depth_curve = 1.0
	env.fog_aerial_perspective = 0.35
	env.fog_sky_affect = 0.35
	# 受限版辉光：阈值压高，只有金星等自发光物体发光
	env.glow_enabled = not embedded  # 分屏关辉光多遍模糊，性能档
	env.glow_intensity = 0.28
	env.glow_strength = 1.1
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 0.85 if future else 1.05  # 未来赛道辉光更强：能量墙/霓虹线发光
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -32, 0)
	sun.shadow_enabled = not record2p  # 录制软件渲染关阴影贴图，实机开
	sun.light_energy = 0.72 if future else 0.90
	sun.light_color = Color(0.75, 0.85, 1.0) if future else Color(1.0, 0.96, 0.89)
	sun.shadow_opacity = 0.70  # 柔和阴影：不压死黑，保留地面纹理
	sun.shadow_bias = 0.3
	sun.shadow_normal_bias = 0.6
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 45.0 if embedded else 60.0
	sun.directional_shadow_split_1 = 0.08
	sun.directional_shadow_split_2 = 0.2
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	_apply_shadow_quality()
	cam = Camera3D.new()
	cam.position = _cam_play_pos()
	cam.rotation_degrees = Vector3(-14, 0, 0)
	cam.fov = 62 if embedded else 58
	# 近裁剪从默认 0.05 提到 0.2（相机离最近物体 2.7m 以上），24 位深度精度提升 4 倍；
	# 远裁剪收到 260m：场景最远道具 ~165m，深度精度再提一档，远处路缘/虚线不再 z-fighting
	cam.near = 0.2
	cam.far = 260.0
	add_child(cam)
	# --- 草地与土路分段 ---
	box(self, Vector3(140, 0.1, 180), Vector3(0, -0.08, -70),
		Color(0.05, 0.1, 0.22) if future else PALETTE["grass"], 0.0,
		"slate" if future else "grass")
	for i in range(30 if embedded else 42):
		var seg := Node3D.new()
		seg.position.z = 6.0 - i * 4.0
		add_child(seg)
		if future:  # 深板岩赛道 + 黄边线 + 蓝色发光导引线（原灰白路面在辉光阈值下整条过曝）
			box(seg, Vector3(3.4, 0.09, 4.0), Vector3(0, 0, 0),
				PALETTE["slate"] if i % 2 == 0 else Color(0.22, 0.27, 0.38),
				0.0, "slate")
			box(seg, Vector3(0.16, 0.1, 4.0), Vector3(-1.62, 0, 0), Color(0.98, 0.78, 0.12))
			box(seg, Vector3(0.16, 0.1, 4.0), Vector3(1.62, 0, 0), Color(0.98, 0.78, 0.12))
			var gl := box(seg, Vector3(0.07, 0.11, 4.0), Vector3(-1.86, 0, 0),
				Color(0.15, 0.6, 1.0))
			gl.material_override = mat(Color(0.15, 0.6, 1.0), 0.0, Color(0.1, 0.55, 1.0))
			var gr := box(seg, Vector3(0.07, 0.11, 4.0), Vector3(1.86, 0, 0),
				Color(0.15, 0.6, 1.0))
			gr.material_override = gl.material_override
			if i % 2 == 0:
				box(seg, Vector3(0.14, 0.1, 1.6), Vector3(0, 0.01, 0), Color(0.62, 0.68, 0.78))
		else:
			box(seg, Vector3(3.4, 0.09, 4.0), Vector3(0, 0, 0),
				PALETTE["dirt"] if i % 2 == 0 else PALETTE["dirt_dark"], 0.0, "dirt")
			box(seg, Vector3(0.18, 0.1, 4.0), Vector3(-1.78, 0, 0), PALETTE["cream"], 0.0, "dirt")
			box(seg, Vector3(0.18, 0.1, 4.0), Vector3(1.78, 0, 0), PALETTE["cream"], 0.0, "dirt")
			if i % 2 == 0:
				box(seg, Vector3(0.16, 0.1, 1.6), Vector3(0, 0.01, 0), Color(0.9, 0.88, 0.82))
		_set_view_range(seg)
		movers.append(seg)
	if embedded:
		_build_median()
	elif future:
		_build_guardrails()
	if future:
		_build_future_props()
	# --- 路边 Kenney 低多边形模型（CC0）轮换 ---
	var prop_scenes := {}
	for n in ["building-type-a", "building-type-b", "building-type-c", "fence"]:
		prop_scenes[n] = load("res://assets/kenney/%s.glb" % n)
	# Quaternius Stylized Nature MegaKit（CC0）：树 3.2k-6.3k 面，Kenney 旧树仅 50-196 面
	for n in ["tree1", "tree2", "tree3", "tree4", "pine1", "pine2",
			"bush", "bush_flower", "rock1", "rock2", "grass", "flower", "mushroom"]:
		prop_scenes[n] = load("res://assets/quaternius/%s.glb" % n)
	for i in range(0 if future else (18 if embedded else 30)):
		for side in [-1, 1]:
			var tr := Node3D.new()
			var kind := (i + (0 if side < 0 else 2)) % 5
			var x: float = side * randf_range(3.1, 5.2)
			if kind == 3:
				x = side * randf_range(7.5, 10.5)
			tr.position = Vector3(x, 0, 4.0 - i * 5.6 - randf_range(0, 2.5))
			add_child(tr)
			var put := func(name: String, sc: float, off := Vector3.ZERO, ry := 0.0) -> void:
				var inst: Node3D = prop_scenes[name].instantiate()
				inst.scale = Vector3.ONE * sc
				inst.position = off
				inst.rotation_degrees.y = ry
				_stylize(inst)
				tr.add_child(inst)
			match kind:
				0:  # 阔叶树：原生高 7-9.4m，缩放至约 3.6-4.4m
					put.call(["tree1", "tree2", "tree3", "tree4"][i % 4],
						randf_range(0.44, 0.54), Vector3.ZERO, randf_range(0, 360))
					put.call("grass", 0.55, Vector3(-side * 1.1, 0, 0.8))
				1:  # 松树
					put.call("pine1" if i % 2 == 0 else "pine2",
						randf_range(0.46, 0.56), Vector3.ZERO, randf_range(0, 360))
					put.call("mushroom", 1.7, Vector3(0.8, 0, 0.5))
				2:  # 灌木花丛
					put.call("bush", 1.15)
					put.call("flower", 0.32, Vector3(0.9, 0, 0.4))
					put.call("grass", 0.6, Vector3(-0.8, 0, -0.4))
					put.call("mushroom", 1.5, Vector3(0.3, 0, -0.8))
				3:  # 房子 + 程序细节（烟囱/窗框/门/屋檐）
					var bname: String = ["building-type-a", "building-type-b", "building-type-c"][i % 3]
					var brot := 90.0 if side < 0 else -90.0
					put.call(bname, 3.0, Vector3.ZERO, brot)
					_house_detail(tr, bname, brot)
					for f in range(3):
						put.call("fence", 3.0, Vector3(-side * 2.6, 0, -1.5 + f * 1.5), 90.0)
					put.call("bush", 0.95, Vector3(-side * 2.2, 0, 1.9))
				4:  # 岩石组
					put.call("rock1" if i % 2 == 0 else "rock2",
						randf_range(0.62, 0.85), Vector3.ZERO, randf_range(0, 360))
					put.call("bush", 1.0, Vector3(1.1, 0, 0.5))
					put.call("grass", 0.55, Vector3(-0.9, 0, 0.7))
			movers.append(tr)
	# --- 远山与云 / 未来：城市剪影 + 星空 ---
	if future:
		_build_city_skyline()
	if not future:
		_build_hills_clouds()  # v29：三层剪影山 + 扁底云（替圆锥山/球云）
	# --- 障碍 ---
	for i in range(8):
		_spawn_obstacle(KINDS[i % KINDS.size()], -26.0 - i * 19.0)
	# --- Avatar 背影 ---
	avatar = Avatar.new()
	avatar.position = Vector3(0, 0, 2.4)
	avatar.rotation_degrees.y = 180.0
	add_child(avatar)
	_load_avatar_model()
	# 人物专用补光（只照 layer2）：从镜头侧打亮背影，明暗建模靠它
	# 注：Compatibility 下 DirectionalLight 的 cull_mask 不生效（会照亮全场），
	# 改用近距离 OmniLight 只补人物附近
	var fill := OmniLight3D.new()
	# 补光：原位置 (-2.3,2.7,4.2)/range4.5 让胸口感光量落在衰减最外圈，头亮脚暗；
	# 拉近到 (-1.1,2.0,3.9)、放宽 range 与衰减，全身照度均匀
	fill.position = Vector3(-1.1, 2.0, 3.9)
	fill.light_energy = 0.15  # 放宽 range/衰减后能量大幅上升，压回接近原来的贡献
	fill.light_color = Color(0.8, 0.9, 1.0) if future else Color(1.0, 0.94, 0.86)  # 人物 rim/补光适配夜景
	fill.omni_range = 6.0
	fill.omni_attenuation = 1.15
	fill.shadow_enabled = false
	add_child(fill)
	shadow_alpha_scale = 0.35 if future else 1.0  # 夜景里贴片别黑成一块
	# 脚下接触阴影：径向渐变圆片，人物钉在地面上不飘
	var blob := MeshInstance3D.new()
	blob_shadow = blob
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.15, 1.3)
	blob.mesh = pm
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	var grad := Gradient.new()
	grad.set_color(0, Color(0.05, 0.04, 0.1, 1.0))  # alpha 走材质 albedo_color，避免每帧改渐变纹理重传
	grad.set_color(1, Color(0.08, 0.06, 0.12, 0.0))
	gt.gradient = grad
	gt.width = 128
	gt.height = 128
	var bm := StandardMaterial3D.new()
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.albedo_texture = gt
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.no_depth_test = false
	blob.material_override = bm
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blob.position = Vector3(0, 0.06, 2.4)
	add_child(blob)
	# 玩家色脚下光环（v29）：P1 蓝 / P2 橙，与 HUD 强调色同色
	player_ring = MeshInstance3D.new()
	var rtm := TorusMesh.new()
	rtm.inner_radius = 0.52
	rtm.outer_radius = 0.64
	rtm.rings = 36
	rtm.ring_segments = 8
	player_ring.mesh = rtm
	player_ring.material_override = mat(_player_accent(), 0.0, _player_accent() * 0.55)
	player_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	player_ring.position = Vector3(0, 0.07, 2.4)
	add_child(player_ring)
	# 双脚 AO 暗斑：跟随脚掌投影，脚越低越实——扎地感主要来源
	for fi in range(2):
		var fb := MeshInstance3D.new()
		var fpm := PlaneMesh.new()
		fpm.size = Vector2(0.42, 0.55)
		fb.mesh = fpm
		fb.material_override = bm.duplicate()
		fb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fb.position = Vector3(-0.18 + fi * 0.36, 0.065, 2.4)
		add_child(fb)
		foot_blobs.append(fb)
	glide_board = box(self, Vector3(0.85, 0.08, 1.75), Vector3(0, 0.1, 2.4),
		Color(0.3, 0.85, 0.95), 0.02)
	glide_board.visible = false
	_build_dust()
	_build_ambient_particles()
	_build_hud()
	_init_audio()
	_load_best()
	_build_flow_ui()
	_build_settings_pause_ui()
	# 感知事件路由：摄像头事件与键盘走同一判定入口；Web 无 UDP 不绑，
	# 双人 embedded 实例不绑（主实例统一收，路由给 P1，避免多实例抢端口）
	if not embedded and not OS.has_feature("web"):
		perception = PerceptionClient.new()
		add_child(perception)
		perception.attach(avatar)  # 阶段0：骨骼流镜像（此前只收事件不驱动 Avatar）
		perception.action_event.connect(_on_perception_event)
	if embedded:
		_enter_state("countdown")
		state_t = 2.65  # 分屏倒计时缩短：约 1 秒
		return
	_enter_state("lobby")
	if settings_reopen:
		settings_reopen = false
		_open_settings("lobby")
	elif record_v20:
		demo = false  # 演示由 _v20_tick 驱动，避免 demo 自动流程抢状态
		v20_last_ms = Time.get_ticks_msec()
		_open_settings("lobby")
	elif not tutorial_done and not demo:
		_enter_state("tutorial")  # 首次进入先教学，练完进选人
	if record2p:
		_start_two_player()
	elif demo_countdown:
		_enter_state("countdown")
		state_t = 0.0
		t = 0.0
	elif record:
		_enter_state("countdown")
		state_t = 3.55
		t = 0.0
	if fxshot:
		_enter_state("countdown")
		_enter_state("play")
		t = 0.0

func _cam_play_pos() -> Vector3:
	# 分屏半宽画面：镜头拉远 + FOV 加大，保证障碍与人物完整入画
	return Vector3(0, 2.55, 5.6) if embedded else Vector3(0, 2.45, 5.15)

func _player_accent() -> Color:
	# P1 柔和蓝 / P2 柔和橙，与奶油色场景协调
	return Color(0.35, 0.62, 0.95) if player_id == 0 else Color(0.98, 0.58, 0.28)

func _build_median() -> void:
	# 双人分隔做进世界：内侧中央隔离带（奶油路缘 + 绿化带 + 彩旗杆），
	# P1 在右缘、P2 在左缘，拼起来正好是画面正中的隔离带，不再用屏幕竖线
	var inner := 1.0 if player_id == 0 else -1.0
	var accent := _player_accent()
	if _is_future():
		_build_energy_wall(inner * 2.42)
		_build_guardrail_side(-inner)
		return
	# 连续路缘 + 木栏（静态长条，运动感由绿化带色段和彩旗提供）
	box(self, Vector3(0.3, 0.13, 140), Vector3(inner * 2.06, 0.02, -62),
		Color(0.92, 0.88, 0.78))
	box(self, Vector3(0.09, 0.09, 140), Vector3(inner * 2.42, 0.72, -62),
		Color(0.72, 0.55, 0.38))
	box(self, Vector3(0.09, 0.09, 140), Vector3(inner * 2.42, 0.46, -62),
		Color(0.78, 0.62, 0.44))
	for i in range(33):
		var seg := Node3D.new()
		seg.position.z = 4.0 - i * 4.0
		seg.set_meta("wrap", 132.0)
		add_child(seg)
		var hedge := box(seg, Vector3(0.62, 0.52, 3.92), Vector3(inner * 2.42, 0.27, 0),
			Color(0.32, 0.58, 0.34) if i % 2 == 0 else Color(0.38, 0.64, 0.36))
		hedge.visibility_range_end = 85.0
		var top := box(seg, Vector3(0.5, 0.14, 3.92), Vector3(inner * 2.42, 0.58, 0),
			Color(0.45, 0.7, 0.4) if i % 2 == 0 else Color(0.5, 0.74, 0.42))
		top.visibility_range_end = 85.0
		if i % 4 == 0:
			# 彩旗杆：玩家区分色与奶油色交替
			box(seg, Vector3(0.07, 1.05, 0.07), Vector3(inner * 2.42, 0.85, 0),
				Color(0.94, 0.9, 0.8))
			var flag := box(seg, Vector3(0.44, 0.27, 0.04),
				Vector3(inner * 2.42 - inner * 0.25, 1.22, 0),
				accent if (i / 4) % 2 == 0 else Color(0.98, 0.94, 0.84))
			flag.visibility_range_end = 85.0
		movers.append(seg)
	# 外侧路缘与木栏：双人时外缘此前是空草地，跑道只有内侧有边界（RULES §11 两侧护栏）
	var outer := -inner
	box(self, Vector3(0.3, 0.13, 140), Vector3(outer * 2.06, 0.02, -62),
		Color(0.92, 0.88, 0.78))
	box(self, Vector3(0.09, 0.09, 140), Vector3(outer * 2.42, 0.72, -62),
		Color(0.72, 0.55, 0.38))
	box(self, Vector3(0.09, 0.09, 140), Vector3(outer * 2.42, 0.46, -62),
		Color(0.78, 0.62, 0.44))

const ENERGY_WALL := preload("res://assets/shaders/energy_wall.gdshader")

func _energy_wall_mesh(width: float, height: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(width, height)
	pm.orientation = PlaneMesh.FACE_Z
	mi.mesh = pm
	var m := ShaderMaterial.new()
	m.shader = ENERGY_WALL
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

func _build_energy_wall(x: float) -> void:
	# 中央能量墙：半透明蓝 + 滚动能量流 shader，沿赛道纵深；上下发光边框
	var wall := _energy_wall_mesh(128.0, 2.6)
	wall.rotation_degrees.y = 90.0
	wall.position = Vector3(x, 1.45, -68)
	add_child(wall)
	for yy in [0.18, 2.78]:
		var rail := box(self, Vector3(0.1, 0.1, 128), Vector3(x, yy, -68),
			Color(0.2, 0.65, 1.0))
		rail.material_override = mat(Color(0.2, 0.65, 1.0), 0.0, Color(0.1, 0.55, 1.0))
	# 能量墙立柱（分段感，概念图里的竖框）
	for i in range(16):
		var seg := Node3D.new()
		seg.position.z = 4.0 - i * 8.0
		seg.set_meta("wrap", 128.0)
		add_child(seg)
		var post := box(seg, Vector3(0.09, 2.7, 0.09), Vector3(x, 1.45, 0),
			Color(0.55, 0.85, 1.0))
		post.material_override = mat(Color(0.55, 0.85, 1.0), 0.0, Color(0.2, 0.6, 1.0))
		post.visibility_range_end = 90.0
		movers.append(seg)

func _build_guardrail_side(side: float) -> void:
	# 发光护栏：双层横杆（上蓝光下黄）+ 立柱，沿赛道滚动
	for yy in [0.95, 0.55]:
		var rail := box(self, Vector3(0.08, 0.08, 128), Vector3(side * 2.35, yy, -68),
			Color(0.2, 0.65, 1.0) if yy > 0.7 else Color(0.98, 0.78, 0.12))
		if yy > 0.7:
			rail.material_override = mat(Color(0.2, 0.65, 1.0), 0.0, Color(0.1, 0.55, 1.0))
	for i in range(24):
		var seg := Node3D.new()
		seg.position.z = 4.0 - i * 5.6
		seg.set_meta("wrap", 134.4)
		add_child(seg)
		var post := box(seg, Vector3(0.09, 1.0, 0.09), Vector3(side * 2.35, 0.5, 0),
			Color(0.75, 0.8, 0.88))
		post.visibility_range_end = 90.0
		movers.append(seg)

func _build_guardrails() -> void:
	_build_guardrail_side(-1.0)
	_build_guardrail_side(1.0)

func _build_future_props() -> void:
	# 未来赛道路边：发光灯柱 / 全息广告牌 / 悬浮光环，替代树木房子
	for i in range(16 if embedded else 24):
		for side in [-1, 1]:
			var tr := Node3D.new()
			tr.position = Vector3(side * randf_range(3.4, 4.6), 0,
				4.0 - i * 6.4 - randf_range(0, 2.0))
			add_child(tr)
			match (i + (0 if side < 0 else 1)) % 3:
				0:  # 灯柱：灰柱 + 蓝光头
					box(tr, Vector3(0.16, 3.4, 0.16), Vector3(0, 1.7, 0),
						Color(0.55, 0.6, 0.68))
					var head := box(tr, Vector3(0.5, 0.14, 0.24),
						Vector3(-side * 0.3, 3.45, 0), Color(0.3, 0.75, 1.0))
					head.material_override = mat(Color(0.3, 0.75, 1.0), 0.0,
						Color(0.15, 0.6, 1.0))
				1:  # 全息广告牌：能量墙材质小片
					box(tr, Vector3(0.12, 1.1, 0.12), Vector3(0, 0.55, 0),
						Color(0.5, 0.55, 0.62))
					var holo := _energy_wall_mesh(1.7, 1.15)
					holo.position = Vector3(0, 1.85, 0)
					holo.rotation_degrees.y = 24.0 * side
					tr.add_child(holo)
				2:  # 悬浮光环
					var ring := MeshInstance3D.new()
					var tm := TorusMesh.new()
					tm.inner_radius = 0.55
					tm.outer_radius = 0.68
					tm.rings = 24
					tm.ring_segments = 8
					ring.mesh = tm
					ring.material_override = mat(Color(0.2, 0.7, 1.0), 0.0,
						Color(0.1, 0.55, 1.0))
					ring.position = Vector3(0, 2.1, 0)
					ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					tr.add_child(ring)
			movers.append(tr)

func _build_city_skyline() -> void:
	# 远景城市剪影：深蓝楼群 + 窗口光点（自发光小盒）+ 星空
	# 全改 MultiMesh：原来 26 楼 + 156 窗 + 90 星 = 272 个 MeshInstance/帧，合并成 3 次 draw call
	var bodies: Array = []
	var wins: Array = []
	for i in range(26):
		var bx := -78.0 + i * 6.4 + randf_range(-1.5, 1.5)
		if abs(bx) < 9.0:
			continue
		var bh := randf_range(7.0, 22.0)
		var bw := randf_range(3.6, 5.6)
		var bz := randf_range(-112, -96)
		bodies.append(Transform3D(Basis.from_scale(Vector3(bw, bh, 4.0)),
			Vector3(bx, bh * 0.5 - 0.5, bz)))
		for w in range(6):
			# 窗格贴在所属楼体的前表面（bz + 2.05），不再固定 -93.5 浮在楼前
			wins.append(Transform3D(Basis.IDENTITY,
				Vector3(bx + randf_range(-bw * 0.35, bw * 0.35), randf_range(1.5, bh - 1.0),
					bz + 2.05)))
	_add_multimesh(_unit_box(), bodies, mat(Color(0.04, 0.09, 0.2)))
	var win_mesh := BoxMesh.new()
	win_mesh.size = Vector3(0.34, 0.34, 0.1)
	_add_multimesh(win_mesh, wins, mat(Color(0.55, 0.85, 1.0), 0.0, Color(0.3, 0.65, 1.0)))
	var stars: Array = []
	for i in range(90):  # 星空
		var sr := randf_range(0.06, 0.16)
		stars.append(Transform3D(Basis.from_scale(Vector3.ONE * sr),
			Vector3(randf_range(-85, 85), randf_range(16, 46), randf_range(-115, -95))))
	var star_mesh := SphereMesh.new()
	star_mesh.radius = 1.0
	star_mesh.height = 2.0
	star_mesh.radial_segments = 8
	star_mesh.rings = 4
	_add_multimesh(star_mesh, stars, mat(Color(0.9, 0.95, 1.0), 0.0, Color(0.8, 0.9, 1.0)))

func _unit_box() -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3.ONE
	return b

func _add_multimesh(mesh: Mesh, xforms: Array, material: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

# ---------- 道具系统（规则在 RunSession，表现监听信号） ----------
func _pick_item_candidate() -> String:
	if demo and not demo_item_queue.is_empty():
		return demo_item_queue.pop_front()
	var keys := ITEM_NAMES.keys()
	return keys[randi() % keys.size()]

func _grant_item() -> void:
	session.grant_item(_pick_item_candidate)

func _on_item_granted(result: Dictionary) -> void:
	if not result["granted"]:
		_show_popup("道具已满 +20")
		return
	_show_popup("得到道具：" + ITEM_NAMES[result["item"]])
	play_sfx("coin", 1.25, -8.0)
	if demo:
		item_use_t = 0.9  # 演示自动使用，展示道具互扔

func _use_item() -> void:
	if item == "" or state != "play":
		return
	item_use_t = -1.0
	session.use_item()

func _on_item_used(used: String) -> void:
	match used:
		"glide":
			glide_board.visible = true
			_show_popup("滑行路！加速")
			_burst(Vector3(0, 0.5, 2.4), Color(0.3, 0.85, 0.95), 26, 3.4, 0.03, 0.8)
			play_sfx("star", 1.3, -6.0)
		"attack":
			_show_popup("给对方加砖墙！")
			play_sfx("punch", 0.9, -4.0)
			if peer != null:
				peer.receive_attack()
		"shield":
			_show_popup("护盾开启")
			_burst(Vector3(0, 1.2, 2.4), Color(0.45, 0.8, 1.0), 24, 2.6, 0.03, 0.8)
			play_sfx("success", 1.2, -8.0)
		"double":
			_show_popup("双倍分 30 秒！")
			_fx_combo5()
			play_sfx("combo", 1.15, -6.0)

func _on_milestone_reached(meters: int) -> void:
	play_sfx("milestone", 1.0, -8.0)
	_fx_milestone()
	_show_popup("%d 米！" % meters)

func _on_obstacle_resolved(result: Dictionary) -> void:
	if not result["success"]:
		if result["shield_blocked"]:
			_show_popup("护盾抵挡！")
			_burst(Vector3(0, 1.2, 2.4), Color(0.45, 0.8, 1.0), 30, 3.6, 0.032, 0.8)
			play_sfx("success", 0.8, -6.0)
		else:
			shake = 1.0
			flash = 1.0
			_show_popup("撞上了！")
			_fx_fail()
			play_sfx("hit", 0.9, -2.0)
			play_sfx("fail", 1.0, -8.0)
		return
	if result["grant_eligible"]:
		_grant_item()
	_show_popup("+%d" % int(result["gain"]))
	_fx_success(result["kind"])
	_pop(hud_panel, 1.1)
	play_sfx("success", 1.0 + combo * 0.04, -8.0)
	play_sfx("coin", 1.0 + combo * 0.03, -12.0)
	if result["combo_milestone"]:
		play_sfx("combo", 1.0, -6.0)
		_fx_combo5()
		_show_popup("连击 x%d！" % combo)

func receive_attack() -> void:
	# 对方道具：在自己跑道前方加一块砖墙，避开现有障碍保证间距可通过
	var zs: Array = []
	for ob in obstacles:
		if not ob.get_meta("done"):
			zs.append(ob.position.z)
	var z := JudgementSystemScript.attack_z(zs)
	_spawn_obstacle("brick", z)
	obstacles[obstacles.size() - 1].set_meta("extra", true)
	_show_popup("对方加了砖墙！")
	play_sfx("hit", 1.1, -6.0)

func _item_hud_text() -> String:
	var key_hint := "空格" if player_id == 0 else "回车"
	var txt: String = "道具：" + (ITEM_NAMES[item] + " [" + key_hint + "]" if item != "" else "无")
	if shield:
		txt += " · 护盾"
	if double_t > 0:
		txt += " · 双倍%ds" % int(ceil(double_t))
	if glide_t > 0:
		txt += " · 滑行%ds" % int(ceil(glide_t))
	return txt

func _house_detail(parent: Node3D, bname: String, brot: float) -> void:
	# Kenney 房子（1.2k-1.7k 面）加细节：烟囱/窗框暖光窗/门/屋檐，与房子同缩放同朝向
	var d := Node3D.new()
	d.scale = Vector3.ONE * 3.0
	d.rotation_degrees.y = brot
	parent.add_child(d)
	var roof_y: float = {"building-type-a": 0.8, "building-type-b": 1.08,
		"building-type-c": 0.98}[bname]
	box(d, Vector3(0.17, 0.42, 0.17), Vector3(0.34, roof_y + 0.1, -0.12),
		Color(0.72, 0.36, 0.28), 0.008)  # 烟囱
	box(d, Vector3(0.23, 0.07, 0.23), Vector3(0.34, roof_y + 0.33, -0.12),
		Color(0.5, 0.28, 0.22), 0.008)  # 烟囱帽
	for wx in [-0.34, 0.34]:  # 窗框 + 暖光玻璃
		box(d, Vector3(0.3, 0.36, 0.05), Vector3(wx, 0.46, 0.52),
			Color(0.97, 0.94, 0.88), 0.006)
		box(d, Vector3(0.23, 0.29, 0.06), Vector3(wx, 0.46, 0.52),
			Color(0.62, 0.82, 0.95), 0.0)
		box(d, Vector3(0.34, 0.05, 0.1), Vector3(wx, 0.26, 0.54),
			Color(0.55, 0.4, 0.28), 0.006)  # 窗台
	box(d, Vector3(0.28, 0.62, 0.05), Vector3(0, 0.31, 0.52),
		Color(0.45, 0.3, 0.2), 0.008)  # 门
	ball(d, 0.035, Vector3(0.09, 0.31, 0.56), Color(0.95, 0.78, 0.3))  # 门把手

func _build_hills_clouds() -> void:
	# 三层剪影山：远浅近深三排扁锥（压扁 z 做剪影感），颜色取色板蓝绿梯度
	var layers := [
		{"z": -118.0, "h": 17.0, "r": 30.0, "c": Color(0.55, 0.72, 0.78), "n": 6, "x0": -78.0, "dx": 30.0},
		{"z": -102.0, "h": 13.0, "r": 24.0, "c": Color(0.38, 0.62, 0.62), "n": 7, "x0": -72.0, "dx": 24.0},
		{"z": -88.0, "h": 9.0, "r": 18.0, "c": Color(0.28, 0.55, 0.45), "n": 8, "x0": -66.0, "dx": 19.0}]
	for li in range(layers.size()):
		var L: Dictionary = layers[li]
		for i in range(int(L["n"])):
			var hill := cone(self, float(L["r"]), float(L["h"]),
				Vector3(float(L["x0"]) + i * float(L["dx"]) + (li * 7.0),
					float(L["h"]) * 0.32, float(L["z"])), L["c"])
			hill.scale.z = 0.35  # 压扁成剪影
			hill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 扁底云：三球压扁 + 平底盒，白色平涂
	for i in range(7):
		var cl := Node3D.new()
		cl.position = Vector3(-42.0 + i * 14.0 + randf_range(-3, 3),
			randf_range(15, 21), randf_range(-92, -60))
		add_child(cl)
		var cw := Color(0.98, 0.99, 1.0)
		var b1 := ball(cl, 2.6, Vector3.ZERO, cw)
		b1.scale.y = 0.45
		var b2 := ball(cl, 1.9, Vector3(2.4, -0.25, 0), cw)
		b2.scale.y = 0.45
		var b3 := ball(cl, 1.7, Vector3(-2.3, -0.3, 0), Color(0.92, 0.95, 0.98))
		b3.scale.y = 0.45
		box(cl, Vector3(6.4, 0.55, 2.6), Vector3(0, -0.75, 0), cw)  # 扁底
		for ch in cl.get_children():
			(ch as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _white_card(accent: Color, radius := 18) -> StyleBoxFlat:
	# UI 一套化（v29）：白色圆角卡 + 玩家色底边 + 柔和投影
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 1.0, 1.0, 0.96)
	sb.set_corner_radius_all(radius)
	sb.border_width_bottom = 5
	sb.border_color = accent
	sb.shadow_color = Color(0.1, 0.2, 0.35, 0.22)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb

func _spawn_obstacle(kind: String, z: float) -> void:
	var ob := Node3D.new()
	ob.position.z = z
	ob.set_meta("kind", kind)
	ob.set_meta("done", false)
	ob.set_meta("triggered", false)
	ob.set_meta("cleared", false)
	add_child(ob)
	var fut := _is_future()
	match kind:
		"mudpit":  # 污泥坑：宽深棕泥+气泡，跳过去（区别于高抬腿浅水洼）；未来=品红能量坑
			var mud := cyl(ob, 1.55, 0.09, Vector3(0, 0.05, 0), Color(0.55, 0.12, 0.55) if fut else Color(0.40, 0.27, 0.15), 0.0, "mud")
			mud.scale = Vector3(1.25, 1, 1.05)
			var mud2 := cyl(ob, 1.15, 0.1, Vector3(0.15, 0.06, 0.1), Color(0.82, 0.32, 0.82) if fut else Color(0.50, 0.36, 0.20), 0.0, "mud")
			mud2.scale = Vector3(1.2, 1, 0.95)
			for j in range(7):
				ball(ob, randf_range(0.09, 0.2),
					Vector3(randf_range(-1.4, 1.4), 0.1, randf_range(-1.1, 1.1)),
					Color(0.95, 0.62, 0.95) if fut else Color(0.55, 0.4, 0.24))
			for j in range(10):  # 泥边石块
				var a := j * TAU / 10
				ball(ob, 0.16, Vector3(cos(a) * 1.95, 0.08, sin(a) * 1.6),
					Color(0.55, 0.45, 0.6) if fut else Color(0.5, 0.42, 0.34), 0.015)
			# 水光圈：环状放在泥坑外沿（不再叠在泥面上，避免半透明排序闪烁）
			var sheen := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 2.02
			tm.outer_radius = 2.24
			tm.rings = 20
			tm.ring_segments = 6
			sheen.mesh = tm
			sheen.material_override = mat(Color(0.95, 0.55, 0.95, 0.55) if fut else Color(0.4, 0.68, 0.98, 0.5))
			sheen.position = Vector3(0, 0.09, 0)
			sheen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ob.add_child(sheen)
		"bar":
			var b := cyl(ob, 0.13, 3.0, Vector3(0, 1.72, 0),
				Color(1.0, 0.3, 0.45) if fut else Color(0.9, 0.26, 0.22), 0.02)
			if fut:  # 能量横杆：自发光
				b.material_override = mat(Color(1.0, 0.3, 0.45), 0.0, Color(1.0, 0.2, 0.4))
			b.rotation_degrees.z = 90
			for j in range(4):
				var ring := cyl(ob, 0.145, 0.32, Vector3(-1.05 + j * 0.7, 1.72, 0),
					Color(0.97, 0.95, 0.9), 0.015)
				ring.rotation_degrees.z = 90
			cyl(ob, 0.09, 1.85, Vector3(-1.42, 0.92, 0), Color(0.5, 0.36, 0.24), 0.015)
			cyl(ob, 0.09, 1.85, Vector3(1.42, 0.92, 0), Color(0.5, 0.36, 0.24), 0.015)
		"brick":
			# 紫砖主体（v28 拳=紫，与跳=橙区分；编码色两主题一致 RULES §11），
			# 未来全息感靠自发光 + 蓝色网格线
			var wall_box := box(ob, Vector3(2.5, 1.95, 0.42), Vector3(0, 0.98, 0),
				PALETTE["punch_purple"], 0.025, "brick")
			if fut:
				wall_box.material_override = mat(PALETTE["punch_purple"], 0.0,
					Color(0.55, 0.28, 0.95), null, 0.0, "brick")
			for r in range(4):
				box(ob, Vector3(2.52, 0.09, 0.44), Vector3(0, 0.28 + r * 0.48, 0),
					Color(0.4, 0.8, 1.0) if fut else Color(0.44, 0.25, 0.74))
			for r in range(4):
				for c in range(3):
					box(ob, Vector3(0.09, 0.4, 0.44),
						Vector3(-0.82 + c * 0.82 + (0.41 if r % 2 else 0.0), 0.52 + r * 0.48, 0),
						Color(0.4, 0.8, 1.0) if fut else Color(0.44, 0.25, 0.74))
			var target := cyl(ob, 0.34, 0.06, Vector3(0, 1.05, 0.24), Color(0.97, 0.9, 0.75))
			target.rotation_degrees.x = 90
			var dot := cyl(ob, 0.16, 0.07, Vector3(0, 1.05, 0.24), PALETTE["star_gold"], 0.012)
			dot.rotation_degrees.x = 90
		"star_left", "star_right":
			var st := Node3D.new()
			st.position = Vector3(-1.05 if kind == "star_left" else 1.05, 2.35, 0)
			st.name = "StarSpin"
			ob.add_child(st)
			var core := ball(st, 0.42, Vector3.ZERO, Color(0.99, 0.8, 0.18), 0.02, Color(1.0, 0.75, 0.15))
			core.scale = Vector3(1, 1, 0.4)
			for j in range(5):
				var a := -PI / 2 + j * TAU / 5
				var spike := cone(st, 0.2, 0.62,
					Vector3(cos(a) * 0.52, sin(a) * 0.52, 0), Color(0.99, 0.8, 0.18), 0.02, Color(1.0, 0.75, 0.15))
				spike.rotation_degrees.z = rad_to_deg(a) - 90
				spike.scale.z = 0.4
		"beam":
			var beam_top := box(ob, Vector3(0.55, 0.14, 4.6), Vector3(0, 0.62, 0),
				Color(0.15, 0.9, 0.85) if fut else PALETTE["balance_teal"], 0.02, "dirt")
			if fut:
				beam_top.material_override = mat(Color(0.15, 0.9, 0.85), 0.0,
					Color(0.05, 0.7, 0.65))
			box(ob, Vector3(0.7, 0.55, 0.5), Vector3(0, 0.28, -1.9), Color(0.16, 0.56, 0.54), 0.02)
			box(ob, Vector3(0.7, 0.55, 0.5), Vector3(0, 0.28, 1.9), Color(0.16, 0.56, 0.54), 0.02)
			box(ob, Vector3(3.2, 0.06, 5.2), Vector3(0, 0.05, 0),
				Color(0.3, 0.62, 0.88, 0.75))
		"puddle":
			var p := cyl(ob, 1.35, 0.07, Vector3(0, 0.05, 0), Color(0.22, 0.62, 1.0, 0.82), 0.0, "water")
			p.scale = Vector3(1.15, 1, 0.72)
			var p2 := cyl(ob, 0.7, 0.08, Vector3(-0.35, 0.06, 0.15), Color(0.62, 0.84, 0.96))
			p2.scale = Vector3(1.2, 1, 0.6)
	# 地面动作色垫（v29）：障碍下方整块动作色，远处先读颜色再读形状
	var pad_len := 5.4 if kind == "beam" else 2.6
	var pad_x := -1.05 if kind == "star_left" else (1.05 if kind == "star_right" else 0.0)
	var pad_w := 1.7 if kind in ["star_left", "star_right"] else 3.3
	var pad := box(ob, Vector3(pad_w, 0.045, pad_len), Vector3(pad_x, 0.035, 0),
		_kind_color(kind))
	pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 单字圆形徽章（v29）：动作色圆盘 + 白字，billboard 朝向玩家
	var badge_pos := {
		"mudpit": Vector3(0, 1.55, 0), "puddle": Vector3(0, 1.45, 0),
		"bar": Vector3(0, 2.75, 0), "brick": Vector3(0, 2.62, 0),
		"beam": Vector3(0, 1.75, 0),
		"star_left": Vector3(-1.05, 3.55, 0), "star_right": Vector3(1.05, 3.55, 0)}
	var badge := Node3D.new()
	badge.position = badge_pos.get(kind, Vector3(0, 2.2, 0))
	ob.add_child(badge)
	var disc := cyl(badge, 0.40, 0.07, Vector3.ZERO, _kind_color(kind), 0.018)
	disc.rotation_degrees.x = 90
	var rim := MeshInstance3D.new()
	var tm2 := TorusMesh.new()
	tm2.inner_radius = 0.39
	tm2.outer_radius = 0.47
	tm2.rings = 24
	tm2.ring_segments = 6
	rim.mesh = tm2
	rim.material_override = mat(Color(1, 1, 1))
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	badge.add_child(rim)
	var blab := Label3D.new()
	blab.font = _ui_font()
	blab.text = BADGES[kind]
	blab.font_size = 128
	blab.pixel_size = 0.0044
	blab.position = Vector3(0, 0, 0.07)
	blab.modulate = Color.WHITE
	blab.outline_size = 10
	blab.outline_modulate = _kind_color(kind).darkened(0.35)
	badge.add_child(blab)
	badge.visible = false  # v30：正式跑酷不显示徽章，教学时由 _tutorial_refresh 打开
	ob.set_meta("badge", badge)
	# 动作提示标签：按障碍本体位置贴（地面障碍标签贴近地面，金星标签抬高不压住星体）
	var lab := Label3D.new()
	lab.font = _ui_font()
	lab.text = LABELS[kind]
	lab.font_size = 80
	lab.pixel_size = 0.0042
	var lab_pos := {
		"mudpit": Vector3(0, 1.05, 0), "puddle": Vector3(0, 0.95, 0),
		"bar": Vector3(0, 2.62, 0), "brick": Vector3(0, 2.48, 0),
		"beam": Vector3(0, 1.3, 0),
		"star_left": Vector3(-1.05, 3.45, 0), "star_right": Vector3(1.05, 3.45, 0)}
	lab.position = lab_pos.get(kind, Vector3(0, 2.2, 0))
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.modulate = _kind_color(kind)
	lab.outline_size = 18
	lab.outline_modulate = Color(0.08, 0.14, 0.3)
	lab.visible = false  # v30：正式跑酷不显示文字标签，教学时打开
	ob.add_child(lab)
	ob.set_meta("label", lab)
	# v30：指向箭头随标签一并去掉
	_set_view_range(ob)
	obstacles.append(ob)
	movers.append(ob)


# ---------- 粒子反馈（CPUParticles3D，Compatibility 兼容） ----------
func _particle_mesh(r: float, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2
	sm.radial_segments = 8
	sm.rings = 4
	mi.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	if c.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

func _burst(pos: Vector3, c: Color, amount := 22, speed := 3.2, size := 0.05,
		lifetime := 0.7, gravity := Vector3(0, -5.5, 0), spread := 180.0,
		dir := Vector3(0, 1, 0), flat := 0.0) -> void:
	# 一次性爆发：播完自毁。flat>0 时压扁 Y 做落地尘圈
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 0.92
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed * 0.45
	p.initial_velocity_max = speed
	p.gravity = gravity
	p.damping_min = 1.2
	p.damping_max = 2.4
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.1
	if flat > 0.0:
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.3
	p.mesh = _particle_mesh(size, c).mesh
	p.material_override = _particle_mesh(size, c).material_override
	p.position = pos
	if flat > 0.0:
		p.scale = Vector3(1, flat, 1)
	add_child(p)
	p.emitting = true
	var tw := create_tween()
	tw.tween_interval(lifetime + 0.25)
	tw.tween_callback(p.queue_free)

func _build_dust() -> void:
	# 脚下持续扬尘：play 状态发射，克制数量
	dust = CPUParticles3D.new()
	dust.amount = 30
	dust.lifetime = 0.7
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	dust.emission_sphere_radius = 0.22
	dust.direction = Vector3(0, 0.35, 1)
	dust.spread = 42.0
	dust.initial_velocity_min = 0.7
	dust.initial_velocity_max = 1.6
	dust.gravity = Vector3(0, 0.6, 0)
	dust.damping_min = 1.6
	dust.damping_max = 2.6
	dust.scale_amount_min = 0.7
	dust.scale_amount_max = 1.9
	var proto := _particle_mesh(0.034, Color(0.45, 0.75, 1.0, 0.30) if _is_future() else Color(0.92, 0.80, 0.60, 0.36))
	dust.mesh = proto.mesh
	dust.material_override = proto.material_override
	dust.position = Vector3(0, 0.1, 2.55)
	dust.emitting = false
	add_child(dust)

func _build_ambient_particles() -> void:
	# 六技粒子增强：环境漂浮层——田园落叶/花粉，未来霓虹微尘。
	# 单个 CPUParticles 36 粒环绕玩家前方，低成本氛围层（分屏减半）
	var p := CPUParticles3D.new()
	p.amount = 18 if embedded else 36
	p.lifetime = 6.0
	p.preprocess = 6.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(7.0, 2.6, 16.0)
	p.direction = Vector3(0.25, -1, 0.55)
	p.spread = 26.0
	p.initial_velocity_min = 0.35
	p.initial_velocity_max = 0.85
	p.gravity = Vector3(0.12, -0.32, 0.25)
	p.damping_min = 0.05
	p.damping_max = 0.2
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.5
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.angular_velocity_min = -90.0
	p.angular_velocity_max = 90.0
	var c := Color(0.45, 0.85, 1.0, 0.75) if _is_future() else Color(0.62, 0.88, 0.42, 0.85)
	var proto := _particle_mesh(0.045 if _is_future() else 0.055, c)
	p.mesh = proto.mesh
	p.material_override = proto.material_override
	p.position = Vector3(0, 3.4, -11.0)
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)

func _fx_success(kind: String) -> void:
	var c: Color = _kind_color(kind)
	if kind in ["star_left", "star_right"]:
		# 摘星：金色大爆发 + 上升拖尾
		var x := -1.05 if kind == "star_left" else 1.05
		_burst(Vector3(x, 2.35, 2.2), Color(1.0, 0.82, 0.2), 34, 3.6, 0.032, 0.85)
		_burst(Vector3(x * 0.6, 1.7, 2.35), Color(1.0, 0.92, 0.5), 16, 1.4, 0.022,
			0.9, Vector3(0, 1.6, 0), 35.0, Vector3(0, 1, 0))
	else:
		_burst(Vector3(0, 1.35, 2.3), c, 30, 3.4, 0.03, 0.75)
		_burst(Vector3(0, 1.35, 2.3), Color(1, 0.98, 0.9), 12, 2.2, 0.02, 0.55)
		if not _is_future():  # 田园命中扬起落叶
			_burst(Vector3(0, 0.4, 2.35), Color(0.55, 0.85, 0.38), 12, 2.0, 0.045,
				1.0, Vector3(0, -2.2, 0), 70.0, Vector3(0, 1, 0.3))

func _fx_fail() -> void:
	_burst(Vector3(0, 1.1, 2.3), Color(0.85, 0.3, 0.2), 26, 3.8, 0.03, 0.75)
	_burst(Vector3(0, 0.5, 2.4), Color(0.55, 0.42, 0.3), 14, 2.4, 0.035, 0.65)

func _fx_combo5() -> void:
	# 连击满 5：三色彩带（红/金/青）从人物两侧喷
	for i in range(3):
		var c: Color = [Color(1, 0.42, 0.36), Color(1, 0.8, 0.2), Color(0.3, 0.9, 0.85)][i]
		_burst(Vector3(-0.7 + i * 0.7, 1.9, 2.35), c, 18, 4.4, 0.026, 1.0,
			Vector3(0, -6.5, 0), 38.0, Vector3(-0.35 + i * 0.35, 1, 0))

func _fx_milestone() -> void:
	# 里程碑小烟花：前方上空三连爆
	for i in range(3):
		var c: Color = [Color(1, 0.75, 0.3), Color(0.45, 0.8, 1), Color(1, 0.55, 0.75)][i]
		_burst(Vector3(-2.2 + i * 2.2, 4.6 + (i % 2) * 0.8, -7.0), c, 30, 4.2, 0.04,
			1.15, Vector3(0, -3.2, 0))

func _fx_land() -> void:
	# 跳跃落地尘圈：扁平环向外扩
	_burst(Vector3(0, 0.12, 2.45), Color(0.87, 0.76, 0.58, 0.75), 22, 2.6, 0.04,
		0.6, Vector3(0, -0.4, 0), 180.0, Vector3(0, 0.12, 0), 0.22)

# ---------- UI 动效（Tween） ----------
func _pop(ctrl: Control, peak := 1.14, dur := 0.28) -> void:
	if ctrl == null:
		return
	ctrl.pivot_offset = ctrl.size * 0.5
	var tw := create_tween()
	tw.tween_property(ctrl, "scale", Vector2.ONE * peak, dur * 0.4) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(ctrl, "scale", Vector2.ONE, dur * 0.6) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

func _init_audio() -> void:
	for i in range(8):
		var pl := AudioStreamPlayer.new()
		pl.volume_db = -6.0
		add_child(pl)
		sfx_pool.append(pl)
	if embedded:
		return
	var bgm := AudioStreamPlayer.new()
	bgm_player = bgm
	var stream: AudioStreamWAV = load("res://assets/audio/bgm_loop.wav")
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = int(stream.get_length() * stream.mix_rate)
	bgm.stream = stream
	_apply_audio_settings()
	add_child(bgm)
	bgm.play()

func play_sfx(name: String, pitch := 1.0, vol_db := -6.0) -> void:
	var pl: AudioStreamPlayer = sfx_pool[sfx_idx % sfx_pool.size()]
	sfx_idx += 1
	pl.stream = load(SFX[name])
	pl.pitch_scale = pitch
	pl.volume_db = vol_db + _vol_db(sfx_volume) - (3.0 if embedded else 0.0)  # 设置音量 + 双人降 3dB
	pl.play()

func _build_hud() -> void:
	# 布局全走锚点：窗口放大/宽屏/4K 时 HUD 自动贴边、字号随缩放（不再写死 1280 像素）
	var layer := CanvasLayer.new()
	add_child(layer)
	flash_rect = ColorRect.new()
	flash_rect.color = Color(1, 0.15, 0.1, 0)
	flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(flash_rect)
	var accent := _player_accent()
	var hud_y := 46.0 if embedded else 32.0  # 提示整体下移，不贴顶挡远景
	var panel := PanelContainer.new()
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = 18.0
	panel.offset_top = hud_y
	# v29 UI 一套化：白色圆角卡 + 玩家色底边（P1 蓝 / P2 橙）
	panel.add_theme_stylebox_override("panel", _white_card(accent, 18))
	layer.add_child(panel)
	hud_panel = panel
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	panel.add_child(vb)
	hud_score = Label.new()
	hud_score.add_theme_font_override("font", _ui_font())
	hud_score.add_theme_font_size_override("font_size", 34 if embedded else 46)
	hud_score.add_theme_color_override("font_color", Color(0.13, 0.22, 0.38))
	hud_score.add_theme_color_override("font_outline_color", Color(1, 1, 1))
	hud_score.add_theme_constant_override("outline_size", 0)
	vb.add_child(hud_score)
	hud_lives = Label.new()
	hud_lives.add_theme_font_override("font", _ui_font())
	hud_lives.add_theme_font_size_override("font_size", 22 if embedded else 26)
	hud_lives.add_theme_color_override("font_color", Color(0.85, 0.25, 0.3))
	vb.add_child(hud_lives)
	hud_sub = Label.new()
	hud_sub.add_theme_font_override("font", _ui_font())
	hud_sub.add_theme_font_size_override("font_size", 20 if embedded else 24)
	hud_sub.add_theme_color_override("font_color", Color(0.35, 0.45, 0.58))
	vb.add_child(hud_sub)
	var panel2 := PanelContainer.new()
	# 右上角锚点 + 向左生长：贴着右边缘，宽度随文字自适应
	panel2.anchor_left = 1.0
	panel2.anchor_right = 1.0
	panel2.anchor_top = 0.0
	panel2.anchor_bottom = 0.0
	panel2.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel2.offset_left = -18.0
	panel2.offset_right = -18.0
	panel2.offset_top = hud_y
	panel2.add_theme_stylebox_override("panel", _white_card(accent, 16))
	layer.add_child(panel2)
	hud_next_panel = panel2
	hud_next = Label.new()
	hud_next.add_theme_font_override("font", _ui_font())
	hud_next.add_theme_font_size_override("font_size", 24 if embedded else 34)
	hud_next.add_theme_color_override("font_color", Color(0.35, 0.24, 0.14))
	panel2.add_child(hud_next)
	hud_popup = Label.new()
	hud_popup.add_theme_font_override("font", _ui_font())
	hud_popup.add_theme_font_size_override("font_size", 42 if embedded else 54)
	hud_popup.add_theme_color_override("font_color", Color(1.0, 0.72, 0.15))
	hud_popup.add_theme_color_override("font_outline_color", Color(0.35, 0.2, 0.05))
	hud_popup.add_theme_constant_override("outline_size", 10)
	# 水平居中锚点：飘字始终在画面中线，不随窗口宽度跑偏
	hud_popup.anchor_left = 0.5
	hud_popup.anchor_right = 0.5
	hud_popup.anchor_top = 0.0
	hud_popup.anchor_bottom = 0.0
	hud_popup.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hud_popup.offset_left = 0.0
	hud_popup.offset_right = 0.0
	hud_popup.offset_top = 296.0
	hud_popup.offset_bottom = 296.0
	layer.add_child(hud_popup)
	_build_cam_window(layer)

func _build_cam_window(layer: CanvasLayer) -> void:
	# 右上摄像头状态小窗占位（v29）：状态点+文字+骨骼占位框；
	# 摄像头联调后此处换真人画面/骨骼流（律动左下预留区同理）
	if embedded:
		return
	cam_panel = PanelContainer.new()
	cam_panel.anchor_left = 1.0
	cam_panel.anchor_right = 1.0
	cam_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cam_panel.offset_left = -18.0
	cam_panel.offset_right = -18.0
	cam_panel.offset_top = 118.0
	cam_panel.add_theme_stylebox_override("panel", _white_card(_player_accent(), 14))
	layer.add_child(cam_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	cam_panel.add_child(vb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	vb.add_child(row)
	cam_dot = PanelContainer.new()  # 状态圆点（字体子集无 ●，程序绘制）
	cam_dot.custom_minimum_size = Vector2(14, 14)
	cam_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_set_cam_dot(Color(0.75, 0.75, 0.75))
	row.add_child(cam_dot)
	cam_status = Label.new()
	cam_status.text = "摄像头未连接"
	cam_status.add_theme_font_override("font", _ui_font())
	cam_status.add_theme_font_size_override("font_size", 19)
	cam_status.add_theme_color_override("font_color", Color(0.25, 0.35, 0.48))
	row.add_child(cam_status)
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(150, 84)
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color(0.08, 0.14, 0.26, 0.95)
	fsb.set_corner_radius_all(10)
	frame.add_theme_stylebox_override("panel", fsb)
	vb.add_child(frame)
	var stick := Label.new()
	stick.text = "真人画面预留"
	stick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stick.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stick.add_theme_font_override("font", _ui_font())
	stick.add_theme_font_size_override("font_size", 17)
	stick.add_theme_color_override("font_color", Color(0.55, 0.85, 0.95))
	frame.add_child(stick)

func _set_cam_dot(c: Color) -> void:
	if cam_dot == null:
		return
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = c
	dsb.set_corner_radius_all(7)
	cam_dot.add_theme_stylebox_override("panel", dsb)

func _update_cam_window() -> void:
	if cam_status == null:
		return
	if perception != null and perception.pose_fresh(1.0):
		_set_cam_dot(Color(0.2, 0.8, 0.35))
		cam_status.text = "摄像头已连接"
	elif perception != null and perception.frames_received > 0:
		_set_cam_dot(Color(0.95, 0.7, 0.15))
		cam_status.text = "等待真人"
	else:
		_set_cam_dot(Color(0.75, 0.75, 0.75))
		cam_status.text = "摄像头未连接"

func _load_avatar_model() -> void:
	avatar.outline_width = 0.0 if embedded else MODEL_OUTLINE[sel_idx]
	avatar.hips_scale = MODEL_HIPS_SCALE[sel_idx]
	avatar.head_scale = 1.9 if sel_idx == Q_IDX else 1.0
	avatar.limb_scale = 0.72 if sel_idx == Q_IDX else 1.0
	ground_clamp = 0.35 if sel_idx == Q_IDX else 0.12
	# Quaternius Casual 材质校正为运动配色（镜像文件材质色压暗）
	avatar.material_palette = {}
	if sel_idx in [2, 3]:
		avatar.material_palette = {"Skin": Color(0.96, 0.76, 0.62),
			"Hair": Color(0.32, 0.20, 0.14),
			"Shirt": Color(0.98, 0.45, 0.42) if sel_idx == 2 else Color(0.20, 0.62, 0.72),
			"Pants": Color(0.25, 0.32, 0.55), "Belt": Color(0.45, 0.30, 0.18)}
	avatar.load_model(MODEL_PATHS[sel_idx])
	avatar.scale = MODEL_SCALES[sel_idx]
	avatar.position.y = MODEL_Y_OFFSET[sel_idx]
	if avatar.clips.is_empty():
		avatar.load_clips("res://assets/anim_clips.json")
	avatar.sharpen_materials()

func _v20_tick() -> void:
	# v20 录制脚本：设置 -> 引导逐动作 -> 正式游戏 -> 暂停 -> 继续
	# 按录制帧步进驱动（--fixed-fps 30）：软件渲染真实耗时远大于帧时长，
	# 用真实时钟会跳过设置/暂停画面；暂停时 delta=0 也能推进演示
	v20_t += 1.0 / 30.0
	match v20_stage:
		0:
			if v20_t > 0.7 and settings_idx == 0:
				settings_idx = 1
				_settings_adjust(-1)
			elif v20_t > 1.4 and settings_idx == 1:
				settings_idx = 2
				_refresh_settings()
			elif v20_t > 2.1:
				_close_settings()
				_enter_state("tutorial")
				v20_stage = 1
				v20_t = 0.0
		1:
			if state == "select":
				v20_stage = 2
				v20_t = 0.0
			elif v20_t > 1.3 and tutorial_idx < TUTORIAL_KINDS.size():
				_tutorial_action(TUTORIAL_KINDS[tutorial_idx])
				v20_t = 0.0
		2:
			if v20_t > 0.8:
				_enter_state("countdown")
				state_t = 3.0
				v20_stage = 3
				v20_t = 0.0
		3:
			if state == "play" and v20_t > 2.4:
				_pause_game()
				v20_stage = 4
				v20_t = 0.0
		4:
			if v20_t > 0.8 and pause_idx == 0:
				pause_idx = 2
				_refresh_pause()
			elif v20_t > 1.7:
				pause_idx = 0
				_resume_game()
				v20_stage = 5
				v20_t = 0.0
		5:
			if v20_t > 1.4:
				get_tree().quit()

func _dev_observe(delta: float) -> void:
	# 阶段 0 基线工具：--perf 打 draw call/帧时间，--shot 截一帧后退出
	if perf_log and not embedded:
		perf_frames += 1
		perf_accum += delta
		if perf_frames % 60 == 0:
			print("PERF draws=%d prims=%d objs=%d frame_ms=%.2f fps=%.1f" % [
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				perf_accum / 60.0 * 1000.0, 60.0 / maxf(perf_accum, 0.0001)])
			perf_accum = 0.0
	if shot_path != "" and not shot_taken:
		shot_frames += 1
		if shot_frames >= shot_frame:
			shot_taken = true
			_take_shot()

func _take_shot() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png(shot_path)
		print("SHOT ", shot_path, " ", img.get_size())
	get_tree().quit()

func _process(delta: float) -> void:
	# 镜像只在单人游玩/教学/倒计时覆盖程序姿态；大厅选人保持待机展示，
	# 双人主实例 Avatar 非 P1 本体，暂不镜像（双人骨骼分离待联调）
	if perception != null:
		perception.mirror_active = two_p_layer == null and state in ["play", "tutorial", "countdown"]
	_update_cam_window()
	_dev_observe(delta)
	if record_v20 and not embedded:
		_v20_tick()
	if record_v22 and not embedded and state == "lobby":
		# v22 录制：大厅展示游戏选择 -> 切到律动 -> 进入律动场景自动演示
		if v22_stage == 0 and state_t > 0.9:
			v22_stage = 1
			game_choice = "rhythm"
			_refresh_lobby_text()
		elif v22_stage == 1 and state_t > 1.8:
			v22_stage = 2
			get_tree().change_scene_to_file("res://rhythm.tscn")
			return
	if paused_game:
		return  # 时间已冻结（time_scale=0），只等菜单输入
	if two_p_layer != null:
		_process_two_player(delta)
		return
	if freeze_pose != "":
		if freeze_frames == 0:
			ui_panel.visible = false
		if freeze_frames == 0 and not debug_side:
			avatar.rotation_degrees.y = 180.0
			cam.position = Vector3(0, 2.45, 5.15)
			cam.rotation_degrees = Vector3(-14, 0, 0)
			for i in range(obstacles.size()):
				obstacles[i].position.z = -6.0 - i * 13.0
		if debug_side:
			avatar.rotation_degrees.y = 90.0
		t = 0.09
		if freeze_pose == "idle":
			avatar.rotation_degrees.y = 0.0
			cam.position = Vector3(0, 1.9, 6.4)
			cam.rotation_degrees = Vector3(-6, 0, 0)
			if MODEL_NATIVE[sel_idx]:
				avatar.play_native(_native_anim("idle"), 0.0)
				avatar.advance_native(0.4)
			else:
				_apply_idle_pose(0.0)
		else:
			if freeze_pose != "run":
				action_name = freeze_pose
				action_t = 0.425
			_update_avatar(0.0)
		if debug_vec.x < 900.0:
			avatar.set_pose({"leftUpperArm": debug_vec, "rightUpperArm": debug_vec,
				"leftLowerArm": Vector3.ZERO, "rightLowerArm": Vector3.ZERO})
		elif debug_arm < 900.0:
			var dp := {}
			var v := Vector3(78, 0, 0) if debug_axis != 0 else Vector3.ZERO
			v[debug_axis] = debug_arm
			dp["leftUpperArm"] = v
			dp["rightUpperArm"] = v
			if debug_elbow < 900.0:
				var ev := Vector3.ZERO
				ev[debug_axis] = debug_elbow
				dp["leftLowerArm"] = ev
				dp["rightLowerArm"] = ev
			avatar.set_pose(dp)
		hud_score.text = "★ 128"
		hud_lives.text = "♥♥♥   连击 x3"
		hud_sub.text = "86m · 道具：无"
		hud_next.text = "下一个：" + LABELS.get(freeze_pose, "跑步")
		freeze_frames += 1
		if freeze_frames > 12:
			get_tree().quit()
		return
	state_t += delta
	if state != "play":
		if dust != null:
			dust.emitting = false
		t += delta
		if state == "tutorial":
			if popup_t > 0:
				popup_t -= delta
				hud_popup.position.y -= delta * 55
				hud_popup.modulate.a = clamp(popup_t / 0.9, 0, 1)
			for ob in obstacles:
				var st2: Node3D = ob.get_node_or_null("StarSpin")
				if st2 != null and ob.visible:
					st2.rotation.z += delta * 2.2
			if action_name != "":
				_update_avatar(delta)
			elif MODEL_NATIVE[sel_idx]:
				avatar.play_native(_native_anim("idle"))
				avatar.advance_native(delta)
				avatar.position.y = MODEL_Y_OFFSET[sel_idx]
			else:
				_apply_idle_pose(delta)
			if tutorial_wait > 0.0:
				tutorial_wait -= delta
				if tutorial_wait <= 0.0:
					tutorial_idx += 1
					tutorial_msg = ""
					if tutorial_idx >= TUTORIAL_KINDS.size():
						_tutorial_refresh()
						_tutorial_finish()
					else:
						_tutorial_refresh()
			return
		# 非游戏状态：人物待机呼吸/轻摆，场景静止；下半身修正为自然站立
		if MODEL_NATIVE[sel_idx]:
			avatar.play_native(_native_anim("idle"))
			avatar.advance_native(delta)
			avatar.position.y = MODEL_Y_OFFSET[sel_idx]
		else:
			_apply_idle_pose(delta)
		if state == "countdown":
			var n := 3 - int(state_t)
			var txt := str(n) if n > 0 else "GO!"
			if txt != last_count_text:
				last_count_text = txt
				ui_count.text = txt
				ui_count.pivot_offset = ui_count.size * 0.5
				ui_count.scale = Vector2.ONE * 1.7
				ui_count.modulate.a = 0.0
				var tw := create_tween().set_parallel(true)
				tw.tween_property(ui_count, "scale", Vector2.ONE, 0.42) \
					.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				tw.tween_property(ui_count, "modulate:a", 1.0, 0.18)
			if state_t >= 3.6:
				_enter_state("play")
		if demo and not embedded and not record_v22:
			if state == "lobby" and state_t > 2.2:
				_enter_state("select")
			elif state == "select" and state_t > 2.0:
				if mode_2p:
					_start_two_player()  # 演示流程也要走真实双人入口（原来 --demo2p 实际跑成单人）
				else:
					_enter_state("countdown")
			elif state == "result" and state_t > 3.5:
				get_tree().quit()
		return
	t += delta
	if session.tick_timers(delta):
		glide_board.visible = false
	if demo and item != "" and item_use_t > 0.0:
		item_use_t -= delta
		if item_use_t <= 0.0:
			_use_item()
	var speed_now: float = session.advance_distance(delta)
	var to_remove: Array = []
	for m in movers:
		m.position.z += speed_now * delta
		if m.position.z > 16.0:
			if m.get_meta("extra", false):
				to_remove.append(m)  # 道具加的障碍一次性，用完移除不循环
				continue
			m.position.z -= m.get_meta("wrap", 168.0)
			if obstacles.has(m):
				m.set_meta("done", false)
				m.set_meta("triggered", false)
				m.set_meta("cleared", false)
	for m in to_remove:
		movers.erase(m)
		obstacles.erase(m)
		m.queue_free()
	# 障碍判定与自动演示
	var next_ob: Node3D = null
	for ob in obstacles:  # 先定最近障碍，标签只留它一个（v29）
		if not ob.get_meta("done") and (next_ob == null or ob.position.z > next_ob.position.z):
			next_ob = ob
	for ob in obstacles:
		if ob.get_meta("done"):
			continue
		pass  # next_ob 已预计算
		var z: float = ob.position.z
		# v30：正式跑酷无徽章/文字标签提示，靠色垫+形状+颜色识别
		if ob.has_meta("label"):
			ob.get_meta("label").visible = false
		if ob.has_meta("badge"):
			ob.get_meta("badge").visible = false
		if glide_t > 0.0 and JudgementSystemScript.glide_auto_clear(z):
			ob.set_meta("cleared", true)  # 滑行路期间自动通过
		if z > -2.7 and z < -1.9 and action_name == "" and not ob.get_meta("triggered"):
			ob.set_meta("triggered", true)
			resolved += 1
			if demo:
				var fail_set: Array = [4, 5, 6]
				if embedded:
					fail_set = [5] if player_id == 0 else [4, 6]
				var will_fail: bool = resolved in fail_set  # 演示失败改到出拳/单脚/高抬腿，下蹲成功展示
				ob.set_meta("will_fail", will_fail)
				if not will_fail and glide_t <= 0.0:
					_do_action(ob.get_meta("kind"))
			else:
				ob.set_meta("will_fail", not ob.get_meta("cleared", false))
		if z >= JudgementSystemScript.WINDOW_MAX_Z:
			ob.set_meta("done", true)
			session.resolve_obstacle(ob.get_meta("kind"),
				ob.get_meta("cleared", false), demo,
				ob.get_meta("will_fail", false), action_name != "")
	if next_ob != null:
		hud_next.text = "下一个：" + LABELS[next_ob.get_meta("kind")]
		hud_next.add_theme_color_override("font_color",
			_kind_color(next_ob.get_meta("kind")).darkened(0.25))
		# 右上角锚点：按最小宽度把左边界算出来（贴住右边缘 18px，宽度随文字自适应）
		var next_w := hud_next_panel.get_minimum_size().x
		hud_next_panel.offset_left = -18.0 - next_w
		hud_next_panel.offset_right = -18.0
		if next_ob.get_meta("kind") != last_next_kind:
			last_next_kind = next_ob.get_meta("kind")
			# 预告条淡入 + 轻弹（锚点布局下不再做像素位移）
			hud_next_panel.modulate.a = 0.0
			_pop(hud_next_panel, 1.06, 0.28)
			var tw := create_tween()
			tw.tween_property(hud_next_panel, "modulate:a", 1.0, 0.22)
	hud_score.text = "★ %d" % score
	hud_lives.text = "%s   连击 x%d%s" % ["♥".repeat(max(lives, 0)), combo,
		" · 半速" if dev_slow else ""]
	if combo >= 5:
		hud_lives.add_theme_color_override("font_color", Color(0.9, 0.55, 0.05))
	else:
		hud_lives.add_theme_color_override("font_color", Color(0.85, 0.25, 0.3))  # 白卡上红心
	hud_sub.text = "%dm · %s" % [int(dist), _item_hud_text()]
	if popup_t > 0:
		popup_t -= delta
		hud_popup.position.y -= delta * 55
		hud_popup.modulate.a = clamp(popup_t / 0.9, 0, 1)
	# 震屏与红闪
	shake = max(0.0, shake - delta * 2.4)
	flash = max(0.0, flash - delta * 2.8)
	var cb := _cam_play_pos()
	cam.position = Vector3(randf_range(-1, 1) * 0.14 * shake,
		cb.y + randf_range(-1, 1) * 0.1 * shake, cb.z)
	# 高连击时镜头轻微拉远（FOV 呼吸），给速度感
	var target_fov := (62.0 if embedded else 58.0) + (2.5 if combo >= 5 else 0.0)
	cam.fov = lerpf(cam.fov, target_fov, clampf(delta * 3.0, 0.0, 1.0))
	flash_rect.color.a = 0.32 * flash
	# 金星旋转
	for ob in obstacles:
		var st: Node3D = ob.get_node_or_null("StarSpin")
		if st != null:
			st.rotation.z += delta * 2.2
	dust.emitting = false  # v17 改落脚相位触发，见 _ground_avatar
	if _prev_action == "mudpit" and action_name == "":
		_fx_land()
	_prev_action = action_name
	if fxshot:
		fx_frames += 1
		if fx_frames == 6:
			_fx_success("star_right")
			_fx_combo5()
			_fx_milestone()
			_fx_land()
			_show_popup("+105")
			_pop(hud_panel, 1.12)
		if fx_frames > 42:
			get_tree().quit()
	_update_avatar(delta)
	if lives <= 0:
		_enter_state("result")
	elif record and not embedded and t > 10.0:
		get_tree().quit()

func _show_popup(text: String) -> void:
	hud_popup.text = text
	hud_popup.reset_size()
	var w := hud_popup.size.x
	# 锚点居中（anchor 0.5）：偏移围绕画面中线，不随窗口宽度跑偏
	hud_popup.offset_left = -w * 0.5
	hud_popup.offset_right = w * 0.5
	hud_popup.offset_top = 316.0
	hud_popup.offset_bottom = 316.0
	hud_popup.modulate.a = 1.0
	popup_t = 0.9
	_pop(hud_popup, 1.3, 0.34)

func _action_envelope(u: float) -> float:
	# 平滑包络：进出都用 smoothstep，无导数突变（旧 sin 包络起止有顿挫跳变）
	return smoothstep(0.0, 0.2, u) * (1.0 - smoothstep(0.8, 1.0, u))

func _jump_hips_curve(u: float) -> float:
	# 跳跃三段：下蹲蓄力 -> 腾空 -> 落地压缩回弹（旧版只有正弦弧，无重量感）
	if u < 0.15:
		return -0.13 * sin(u / 0.15 * PI * 0.5)
	elif u < 0.55:
		var k := (u - 0.15) / 0.4
		return lerpf(-0.13, 0.58, 1.0 - pow(1.0 - k, 2.0))
	elif u < 0.85:
		var k2 := (u - 0.55) / 0.3
		return lerpf(0.58, 0.0, k2 * k2)
	else:
		return -0.15 * sin((u - 0.85) / 0.15 * PI)

func _native_anim(key: String) -> String:
	return str(MODEL_ANIMS[sel_idx].get(key, "Idle"))

func _update_native_avatar(delta: float) -> void:
	# native 角色（KayKit/Quaternius/机器人/雪人）：自带动画为主，
	# 蹲（无 clip）/摘星左右/单脚/高抬腿程序叠加；判定/计分与 VRM 一致
	var base := _native_anim("run")
	var speed := 1.15
	var squash := 1.0
	var k := 0.0
	if action_name != "":
		action_t += delta
		var u: float = clampf(action_t / 0.95, 0.0, 1.0)
		k = _action_envelope(u)
		match action_name:
			"mudpit":
				avatar.play_native(_native_anim("jump"))
				speed = 1.6
			"brick":
				avatar.play_native(_native_anim("punch"))
				speed = 1.5
			"star_left", "star_right":
				avatar.play_native(_native_anim("star"))
				speed = 1.4
			"bar":
				if _native_anim("squat") != "":
					avatar.play_native(_native_anim("squat"))
					speed = 1.3
				else:
					avatar.play_native(base)
					speed = 0.55
					squash = 1.0 - 0.20 * k
			"beam":
				avatar.play_native(base)
				speed = 0.45
			"puddle":
				avatar.play_native(base)
				speed = 1.95
		if action_t > 0.95:
			action_name = ""
	else:
		avatar.play_native(base)
	if freeze_pose != "":
		avatar.seek_native(0.45)
	else:
		avatar.advance_native(delta * speed)
	# 程序叠加（在 native 动画姿态之上）
	if action_name == "star_left" or action_name == "star_right":
		# 摘星左右区分：目标手上举、另一手下垂（自带 clip 双手同举）
		var up := Vector3(0.72, 0.92, 0.12)  # Q版手臂短，斜上举才不被头/兜帽挡住
		var down := Vector3(0.22, -1.0, 0.0)
		if action_name == "star_left":
			avatar.set_arm_directions(
				down.lerp(up, k), Vector3(0.18, -0.6, 0.2).lerp(Vector3(0.62, 0.95, 0.15), k),
				Vector3(-0.22, -1.0, 0.0), Vector3(-0.18, -0.6, 0.2))
		else:
			avatar.set_arm_directions(
				Vector3(0.22, -1.0, 0.0), Vector3(0.18, -0.6, 0.2),
				Vector3(-0.22, -1.0, 0.0).lerp(Vector3(-0.72, 0.92, 0.12), k),
				Vector3(-0.18, -0.6, 0.2).lerp(Vector3(-0.62, 0.95, 0.15), k))
	elif action_name == "beam":
		avatar.set_arm_directions(
			Vector3(1.0, -0.12, 0.05).lerp(Vector3(0.22, -1.0, 0.0), 1.0 - k),
			Vector3(1.0, -0.05, 0.1), Vector3(-1.0, -0.12, 0.05), Vector3(-1.0, -0.05, 0.1))
		avatar.set_bone_direction("leftUpperLeg",
			Vector3(0.12, -1.0, 0.0).lerp(Vector3(0.15, -0.15, 1.0), k), "leftLowerLeg")
		avatar.set_bone_direction("leftLowerLeg",
			Vector3(0.05, -1.0, 0.0).lerp(Vector3(0.08, -1.0, -0.15), k), "leftFoot")
	elif action_name == "bar" and _native_anim("squat") == "":
		# 蹲叠加：屈膝屈髋+躯干前倾+双臂前伸（配合压扁）
		avatar.set_bone_direction("leftUpperLeg",
			Vector3(0.12, -1.0, 0.0).lerp(Vector3(0.18, -0.55, 0.85), k), "leftLowerLeg")
		avatar.set_bone_direction("rightUpperLeg",
			Vector3(-0.12, -1.0, 0.0).lerp(Vector3(-0.18, -0.55, 0.85), k), "rightLowerLeg")
		avatar.set_bone_direction("leftLowerLeg",
			Vector3(0.05, -1.0, 0.0).lerp(Vector3(0.08, -1.0, -0.30), k), "leftFoot")
		avatar.set_bone_direction("rightLowerLeg",
			Vector3(-0.05, -1.0, 0.0).lerp(Vector3(-0.08, -1.0, -0.30), k), "rightFoot")
		avatar.set_bone_direction("spine",
			Vector3(0, 1.0, 0.0).lerp(Vector3(0, 1.0, 0.30), k), "chest")
		avatar.set_arm_directions(
			Vector3(0.22, -1.0, 0.0).lerp(Vector3(0.62, -0.62, 0.72), k),
			Vector3(0.5, -0.55, 0.8), Vector3(-0.22, -1.0, 0.0).lerp(Vector3(-0.62, -0.62, 0.72), k),
			Vector3(-0.5, -0.55, 0.8))
	elif action_name == "puddle":
		# 高抬腿叠加：下肢快速交替提膝（加速跑之上）
		var hk := sin(t * 17.0)
		var lift_l := maxf(0.0, hk) * k
		var lift_r := maxf(0.0, -hk) * k
		avatar.set_bone_direction("leftUpperLeg",
			Vector3(0.12, -1.0, 0.1).lerp(Vector3(0.15, -0.10, 1.0), lift_l), "leftLowerLeg")
		avatar.set_bone_direction("rightUpperLeg",
			Vector3(-0.12, -1.0, 0.1).lerp(Vector3(-0.15, -0.10, 1.0), lift_r), "rightLowerLeg")
		avatar.set_bone_direction("leftLowerLeg",
			Vector3(0.05, -1.0, -0.1).lerp(Vector3(0.08, -1.0, -0.35), lift_l), "leftFoot")
		avatar.set_bone_direction("rightLowerLeg",
			Vector3(-0.05, -1.0, -0.1).lerp(Vector3(-0.08, -1.0, -0.35), lift_r), "rightFoot")
	elif glide_t > 0.0 and action_name == "":
		avatar.set_arm_directions(
			Vector3(0.95, -0.25, -0.25), Vector3(0.95, -0.2, -0.1),
			Vector3(-0.95, -0.25, -0.25), Vector3(-0.95, -0.2, -0.1))
	avatar.scale = MODEL_SCALES[sel_idx]
	avatar.scale.y *= squash
	avatar.position.y = MODEL_Y_OFFSET[sel_idx]
	if blob_shadow != null:
		(blob_shadow.material_override as StandardMaterial3D).albedo_color.a = 0.6
	for fb in foot_blobs:
		fb.visible = false
	# 落脚扬尘与步频同相位
	if dust != null and state == "play":
		var phase := int(t * 1.42 * 2.0)
		if phase != _strike_phase:
			_strike_phase = phase
			if action_name in ["", "puddle"] or glide_t > 0.0:
				dust.restart()

func _update_avatar(delta: float) -> void:
	if MODEL_NATIVE[sel_idx]:
		_update_native_avatar(delta)
		return
	# v17 分层混合：基础层永远是 jog 动捕片段，动作只叠加目标肢体，
	# 不再整身切换程序姿态（举手/单脚/高抬腿/蹲的跳变与纸片感来源）。
	# 步频对齐：jog 片段 0.93s，播放 1.32 倍 -> 1.42 周期/s = 170 步/分，
	# 8.5m/s 下步长 3.0m，与地面速度匹配防滑步；摆臂/扬尘同相位。
	var cycle := t * 1.42
	var sw: float = sin(cycle * TAU)
	var pose: Dictionary = avatar.clip_pose("jog", t * 1.32)
	# 跑步重心起伏与脚步同步（片段 hips 之外再加小幅 bob，落地相位最低）
	pose["hips"] = (pose["hips"] as Vector3) + Vector3(0, -0.02 + absf(cos(cycle * TAU)) * 0.035, 0)
	var arm_ul := Vector3(0.22, -1.0, sw * 0.42)
	var arm_ur := Vector3(-0.22, -1.0, -sw * 0.42)
	var arm_ll := Vector3(0.18, -0.5, 0.85 + sw * 0.25)
	var arm_lr := Vector3(-0.18, -0.5, 0.85 - sw * 0.25)
	var overlay := {}
	var overlay_w := 0.0
	var dur := 0.95
	if action_name != "":
		action_t += delta
		var u: float = clampf(action_t / dur, 0.0, 1.0)
		var k := _action_envelope(u)
		match action_name:
			"mudpit":  # 跳：动捕片段 + 三段髋曲线 + 收腿叠加修正
				var ap: Dictionary = avatar.clip_pose("jump", u * 1.83)
				pose = Avatar.blend_poses(pose, ap, pow(sin(u * PI), 0.75) * 0.94)
				pose["hips"] = (pose["hips"] as Vector3) + Vector3(0, _jump_hips_curve(u) + 0.3, 0)
				# 腿姿三段：蹬地伸展 -> 腾空收腿 -> 落地屈膝缓冲
				var leg_k: float = smoothstep(0.1, 0.35, u) * (1.0 - smoothstep(0.78, 0.97, u))
				overlay = {
					"leftUpperLeg": Vector3(80, 0, 0), "rightUpperLeg": Vector3(54, 0, 0),
					"leftLowerLeg": Vector3(98, 0, 0), "rightLowerLeg": Vector3(72, 0, 0),
					"leftFoot": Vector3(-28, 0, 0), "rightFoot": Vector3(-20, 0, 0),
					"spine": Vector3(12, 0, 0)}
				overlay_w = leg_k * 0.95
				if u > 0.8:  # 落地缓冲：双腿屈膝、躯干前倾吸收
					var lk: float = sin((u - 0.8) / 0.2 * PI)
					overlay = {
						"leftUpperLeg": Vector3(36, 0, 0), "rightUpperLeg": Vector3(30, 0, 0),
						"leftLowerLeg": Vector3(58, 0, 0), "rightLowerLeg": Vector3(50, 0, 0),
						"spine": Vector3(16, 0, 0), "chest": Vector3(8, 0, 0)}
					overlay_w = lk * 0.8
				arm_ul = arm_ul.lerp(Vector3(0.36, -0.5, 0.68), k)
				arm_ur = arm_ur.lerp(Vector3(-0.36, -0.5, 0.68), k)
				arm_ll = arm_ll.lerp(Vector3(0.4, -0.2, 0.65), k)
				arm_lr = arm_lr.lerp(Vector3(-0.4, -0.2, 0.65), k)
			"brick":  # 出拳：动捕片段整身混合（原有，效果可）
				var ap2: Dictionary = avatar.clip_pose("punch", u * 1.0)
				pose = Avatar.blend_poses(pose, ap2, k * 0.9)
			"bar":  # 蹲：下肢+躯干叠加半蹲，手臂前伸平衡；髋下沉
				pose["hips"] = (pose["hips"] as Vector3) + Vector3(0, -0.34 * k, 0)
				overlay = {
					"leftUpperLeg": Vector3(58, 0, 0), "rightUpperLeg": Vector3(58, 0, 0),
					"leftLowerLeg": Vector3(68, 0, 0), "rightLowerLeg": Vector3(68, 0, 0),
					"leftFoot": Vector3(-24, 0, 0), "rightFoot": Vector3(-24, 0, 0),
					"spine": Vector3(12, 0, 0), "chest": Vector3(5, 0, 0), "head": Vector3(-7, 0, 0)}
				overlay_w = k * 0.92
				arm_ul = arm_ul.lerp(Vector3(0.62, -0.62, 0.72), k)
				arm_ur = arm_ur.lerp(Vector3(-0.62, -0.62, 0.72), k)
				arm_ll = arm_ll.lerp(Vector3(0.5, -0.55, 0.8), k)
				arm_lr = arm_lr.lerp(Vector3(-0.5, -0.55, 0.8), k)
			"star_left", "star_right":  # 举手：只叠上肢+头，下肢继续跑
				pose["hips"] = (pose["hips"] as Vector3) + Vector3(0, 0.1 * k, 0)
				overlay = {"head": Vector3(-14, 0, 0), "spine": Vector3(-4, 0, 0),
					"chest": Vector3(-3, 6 if action_name == "star_left" else -6, 0)}
				overlay_w = k
				if action_name == "star_left":
					arm_ul = arm_ul.lerp(Vector3(0.28, 1.0, 0.18), k)
					arm_ll = arm_ll.lerp(Vector3(0.18, 1.0, 0.22), k)
				else:
					arm_ur = arm_ur.lerp(Vector3(-0.28, 1.0, 0.18), k)
					arm_lr = arm_lr.lerp(Vector3(-0.18, 1.0, 0.22), k)
			"beam":  # 单脚：支撑腿伸直、提膝腿叠加、手臂侧平举、躯干微晃
				overlay = {
					"leftUpperLeg": Vector3(70, 0, 0), "leftLowerLeg": Vector3(56, 0, 0),
					"rightUpperLeg": Vector3(-3, 0, 0), "rightLowerLeg": Vector3(5, 0, 0),
					"rightFoot": Vector3(-4, 0, 0),
					"spine": Vector3(2, 0, sin(t * 6.0) * 6), "head": Vector3(0, 0, sin(t * 6.0) * -4)}
				overlay_w = k * 0.95
				arm_ul = arm_ul.lerp(Vector3(1.0, -0.12, 0.05), k)
				arm_ur = arm_ur.lerp(Vector3(-1.0, -0.12, 0.05), k)
				arm_ll = arm_ll.lerp(Vector3(1.0, -0.05, 0.1), k)
				arm_lr = arm_lr.lerp(Vector3(-1.0, -0.05, 0.1), k)
			"puddle":  # 高抬腿：下肢快速交替叠加（频率高于跑步），摆臂配合
				var hk := sin(t * 17.0)
				pose["hips"] = (pose["hips"] as Vector3) + Vector3(0, absf(hk) * 0.07 * k, 0)
				overlay = {
					"leftUpperLeg": Vector3(maxf(0.0, hk) * 80 + 6, 0, 0),
					"rightUpperLeg": Vector3(maxf(0.0, -hk) * 80 + 6, 0, 0),
					"leftLowerLeg": Vector3(maxf(0.0, hk) * 68 + 8, 0, 0),
					"rightLowerLeg": Vector3(maxf(0.0, -hk) * 68 + 8, 0, 0),
					"spine": Vector3(9, 0, 0)}
				overlay_w = k * 0.92
				arm_ul = arm_ul.lerp(Vector3(0.22, -1.0, -hk * 0.55), k)
				arm_ur = arm_ur.lerp(Vector3(-0.22, -1.0, hk * 0.55), k)
		if action_t > dur:
			action_name = ""
	avatar.apply_clip_pose(pose)
	if overlay_w > 0.001:
		avatar.overlay_euler(overlay, overlay_w)
	if glide_t > 0.0 and action_name == "":
		avatar.set_arm_directions(
			Vector3(0.95, -0.25, -0.25), Vector3(0.95, -0.2, -0.1),
			Vector3(-0.95, -0.25, -0.25), Vector3(-0.95, -0.2, -0.1))
	elif action_name != "brick":
		avatar.set_arm_directions(arm_ul, arm_ll, arm_ur, arm_lr)
	avatar.apply_proportions()
	_ground_avatar(delta)

func _ground_avatar(delta: float) -> void:
	# 触地校正（IK-lite）：最低脚踝对齐地面高度，防穿地/漂浮；
	# 双脚 AO 跟随脚掌、接触阴影随腾空高度变淡变小（扎实感）
	if avatar == null or avatar.skeleton == null:
		return
	var fl: Vector3 = avatar.foot_world_pos("left")
	var fr: Vector3 = avatar.foot_world_pos("right")
	var min_y := minf(fl.y, fr.y)
	var ankle := 0.09
	var target := ground_offset
	if action_name == "mudpit":
		# 跳跃只防穿地，不把腾空拉回来
		if min_y < ankle:
			target = ground_offset + (ankle - min_y)
	else:
		target = ground_offset + clampf(ankle - min_y, -ground_clamp, ground_clamp)
	target = clampf(target, -0.2, ground_clamp + 0.05)
	ground_offset = lerpf(ground_offset, target, clampf(delta * 14.0, 0.0, 1.0)) if delta > 0.0 else target
	avatar.position.y = ground_offset
	# 接触阴影：腾空越高越淡越大（物理直觉），落地最实
	var air: float = clampf((min_y - ankle) / 0.55, 0.0, 1.0)
	if player_ring != null:
		player_ring.position.x = avatar.position.x
		var rp: float = 1.0 + sin(t * 4.2) * 0.045  # 呼吸脉冲
		player_ring.scale = Vector3(rp, 1.0, rp)
	if blob_shadow != null:
		var bs: float = 1.0 + air * 0.45
		blob_shadow.scale = Vector3(bs, 1.0, bs)
		var bm := blob_shadow.material_override as StandardMaterial3D
		if bm != null:
			bm.albedo_color.a = lerpf(0.72, 0.3, air) * shadow_alpha_scale
	for i in range(foot_blobs.size()):
		var fp := fl if i == 0 else fr
		var fb := foot_blobs[i] as MeshInstance3D
		fb.position = Vector3(fp.x, 0.065, fp.z)
		var fh: float = clampf((fp.y - ankle) / 0.4, 0.0, 1.0)
		var fs: float = 1.0 + fh * 0.8
		fb.scale = Vector3(fs, 1.0, fs)
		var fm := fb.material_override as StandardMaterial3D
		if fm != null:
			fm.albedo_color.a = lerpf(0.62, 0.12, fh) * shadow_alpha_scale
	# 落脚扬尘与步频同相位：每半周期一次（旧版持续喷，像拖烟）
	if dust != null and state == "play":
		var phase := int(t * 1.42 * 2.0)
		if phase != _strike_phase:
			_strike_phase = phase
			if action_name in ["", "puddle"] or glide_t > 0.0:
				dust.restart()

var _cached_font: Font = null

func _ui_font() -> Font:
	# 嵌入子集字体（Web 版无系统字体，SystemFont 会变豆腐块）；系统字体仅作回退
	if _cached_font != null:
		return _cached_font
	var f: FontFile = load("res://assets/fonts/NotoSansSC-Bold-subset.ttf")
	if f != null:
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Noto Sans CJK SC", "Noto Sans SC",
			"Microsoft YaHei", "PingFang SC", "sans-serif"])
		sys.font_weight = 700
		f.fallbacks = [sys]
		_cached_font = f
	else:
		var sys2 := SystemFont.new()
		sys2.font_names = PackedStringArray(["Noto Sans CJK SC", "Noto Sans SC",
			"Microsoft YaHei", "PingFang SC", "sans-serif"])
		sys2.font_weight = 700
		_cached_font = sys2
	return _cached_font

func _load_best() -> void:
	if FileAccess.file_exists("user://best.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("user://best.json"))
		if d is Dictionary:
			best = d

func _save_best() -> void:
	if score > int(best.get("score", 0)):
		best = {"score": score, "dist": int(dist)}
	var f := FileAccess.open("user://best.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(best))

func _build_flow_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)
	ui_panel = PanelContainer.new()
	ui_panel.anchor_left = 0.5; ui_panel.anchor_right = 0.5
	ui_panel.anchor_top = 0.5; ui_panel.anchor_bottom = 0.5
	ui_panel.offset_left = -320; ui_panel.offset_right = 320
	ui_panel.offset_top = -280; ui_panel.offset_bottom = 280
	var sb := _white_card(_player_accent(), 28)  # v29 白卡一套化
	sb.set_content_margin_all(28)
	ui_panel.add_theme_stylebox_override("panel", sb)
	ui_layer.add_child(ui_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	ui_panel.add_child(vb)
	ui_title = Label.new()
	ui_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_title.add_theme_font_override("font", _ui_font())
	ui_title.add_theme_font_size_override("font_size", 64)
	ui_title.add_theme_color_override("font_color", Color(0.13, 0.35, 0.62))
	vb.add_child(ui_title)
	ui_body = Label.new()
	ui_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_body.add_theme_font_override("font", _ui_font())
	ui_body.add_theme_font_size_override("font_size", 32)
	ui_body.add_theme_color_override("font_color", Color(0.16, 0.22, 0.32))
	vb.add_child(ui_body)
	ui_hint = Label.new()
	ui_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_hint.add_theme_font_override("font", _ui_font())
	ui_hint.add_theme_font_size_override("font_size", 26)
	ui_hint.add_theme_color_override("font_color", Color(0.42, 0.52, 0.62))
	vb.add_child(ui_hint)
	ui_count = Label.new()
	ui_count.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ui_count.add_theme_font_override("font", _ui_font())
	ui_count.add_theme_font_size_override("font_size", 180)
	ui_count.add_theme_color_override("font_color", Color.WHITE)
	ui_count.add_theme_color_override("font_outline_color", Color(0.05, 0.2, 0.4))
	ui_count.add_theme_constant_override("outline_size", 24)
	ui_layer.add_child(ui_count)
	# 新手引导提示条：顶部居中，不挡人物与障碍
	tutorial_panel = PanelContainer.new()
	tutorial_panel.anchor_left = 0.5; tutorial_panel.anchor_right = 0.5
	tutorial_panel.offset_left = -430; tutorial_panel.offset_right = 430
	tutorial_panel.offset_top = 28; tutorial_panel.offset_bottom = 168
	var tsb := _white_card(Color(0.35, 0.62, 0.95), 24)
	tsb.set_content_margin_all(20)
	tutorial_panel.add_theme_stylebox_override("panel", tsb)
	tutorial_panel.visible = false
	ui_layer.add_child(tutorial_panel)
	tutorial_body = Label.new()
	tutorial_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tutorial_body.add_theme_font_override("font", _ui_font())
	tutorial_body.add_theme_font_size_override("font_size", 36)
	tutorial_body.add_theme_color_override("font_color", Color(0.2, 0.24, 0.2))
	tutorial_panel.add_child(tutorial_body)

func _refresh_lobby_text() -> void:
	ui_title.text = "体感游戏"
	ui_body.text = "跟着障碍做动作\n蹲 · 跳 · 举手 · 出拳\n\n游戏：%s\n模式：%s · 主题：%s\n画质：%s · 半速：%s\n最佳成绩  ★ %d   %dm" % [
		"音乐律动跟练" if game_choice == "rhythm" else "体感跑酷",
		"双人分屏" if mode_2p else "单人",
		"未来赛道" if _is_future() else "田园",
		QUALITY_NAMES[quality],
		"开" if dev_slow else "关",
		int(best.get("score",0)), int(best.get("dist",0))]
	ui_hint.text = "回车开始 · G切换游戏 · O设置 · H新手引导\n1单人 2双人 · T主题 · F10画质 · F9半速\nW跳 S蹲 Q左手 E右手\nF出拳 R单脚 T高抬腿"

func _layout_ui_panel(left_side: bool) -> void:
	# 大厅/选人：面板靠左，右侧留给 Avatar（原居中 0.94 不透明面板把人物整个挡住）；
	# 结算：仍是居中面板（盖住跑道无妨）
	if left_side:
		ui_panel.anchor_left = 0.0; ui_panel.anchor_right = 0.0
		ui_panel.anchor_top = 0.5; ui_panel.anchor_bottom = 0.5
		ui_panel.offset_left = 44.0; ui_panel.offset_right = 604.0
		ui_panel.offset_top = -280.0; ui_panel.offset_bottom = 280.0
	else:
		ui_panel.anchor_left = 0.5; ui_panel.anchor_right = 0.5
		ui_panel.anchor_top = 0.5; ui_panel.anchor_bottom = 0.5
		ui_panel.offset_left = -320.0; ui_panel.offset_right = 320.0
		ui_panel.offset_top = -280.0; ui_panel.offset_bottom = 280.0

func _enter_state(st: String) -> void:
	state = st
	state_t = 0.0
	ui_panel.visible = not embedded and st in ["lobby", "select", "result"]
	if ui_panel.visible:
		var left_side := st in ["lobby", "select"]
		_layout_ui_panel(left_side)
		ui_panel.pivot_offset = Vector2(280, 280) if left_side else Vector2(320, 280)
		ui_panel.scale = Vector2.ONE * 0.92
		var tw := create_tween()
		tw.tween_property(ui_panel, "scale", Vector2.ONE, 0.45) \
			.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		_pop(ui_hint, 1.06, 0.5)
	ui_count.visible = st == "countdown"
	if hud_panel != null:
		hud_panel.visible = st in ["countdown", "play"]
		hud_next_panel.visible = st in ["countdown", "play"]
	if tutorial_panel != null:
		tutorial_panel.visible = st == "tutorial"
	if st == "tutorial":
		tutorial_idx = 0
		tutorial_wait = 0.0
		tutorial_msg = ""
		action_name = ""
		avatar.position.x = 0.0
		avatar.rotation_degrees.y = 180.0
		cam.position = _cam_play_pos()
		cam.rotation_degrees = Vector3(-14, 0, 0)
		_tutorial_refresh()
	elif st == "lobby":
		avatar.position.x = 1.15  # 让出左半屏的面板，人物站右侧
		avatar.rotation_degrees.y = 0.0
		cam.position = Vector3(0, 1.9, 6.4)
		cam.rotation_degrees = Vector3(-6, 0, 0)
		_refresh_lobby_text()
	elif st == "select":
		avatar.position.x = 1.15
		ui_title.text = "选择人物"
		ui_body.text = "◀   %s   ▶" % MODELS[sel_idx]
		if MODEL_NOTES[sel_idx] != "":
			ui_body.text += "\n\n" + MODEL_NOTES[sel_idx]
		ui_hint.text = "← → 切换 · 回车确认" + ("\nP2 自动用下一人物" if mode_2p else "")
	elif st == "countdown":
		avatar.position.x = 0.0
		avatar.rotation_degrees.y = 180.0
		cam.position = _cam_play_pos()
		cam.rotation_degrees = Vector3(-14, 0, 0)
		_reset_run()
		# 倒计时阶段 HUD 已显示：给占位文字，避免空面板缩成一条竖条
		hud_score.text = "★ 0"
		hud_lives.text = "♥♥♥   连击 x0"
		hud_sub.text = "0m · 道具：无"
		hud_next.text = "下一个：跑步"
		hud_next_panel.offset_left = -18.0 - hud_next_panel.get_minimum_size().x
		hud_next_panel.offset_right = -18.0
	if blob_shadow != null and st in ["lobby", "select", "countdown", "tutorial"]:
		blob_shadow.position.x = avatar.position.x
	if st == "result":
		if embedded:
			if dust != null:
				dust.emitting = false
			return
		_save_best()
		ui_title.text = "本局结算"
		ui_hint.text = "回车再来一局 · Esc 回大厅"
		play_sfx("milestone", 1.0, -6.0)
		_fx_milestone()
		# 结算数字滚动计数
		if _result_tween != null:
			_result_tween.kill()
		var f_score := score
		var f_dist := int(dist)
		var f_combo := max_combo
		var f_kcal: float = session.kcal()
		var f_best := int(best.get("score", 0))
		_result_tween = create_tween()
		_result_tween.tween_method(func(k: float) -> void:
			ui_body.text = "分数  ★ %d\n距离  %d m\n最高连击  x%d\n消耗约  %.1f 千卡\n\n最佳  ★ %d" % [
				int(f_score * k), int(f_dist * k), int(f_combo * k), f_kcal * k, f_best],
			0.0, 1.0, 1.1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _tutorial_refresh() -> void:
	if tutorial_body == null:
		return
	if tutorial_idx >= TUTORIAL_KINDS.size():
		tutorial_body.text = "全部练完，太棒了！\n进入选人，开始正式跑酷"
		return
	var kind: String = TUTORIAL_KINDS[tutorial_idx]
	tutorial_body.text = "新手引导 %d/%d　%s\n按 %s 键 · %s%s" % [
		tutorial_idx + 1, TUTORIAL_KINDS.size(), LABELS[kind],
		TUTORIAL_KEYS[kind], TUTORIAL_TIPS[kind],
		("\n" + tutorial_msg) if tutorial_msg != "" else "\n摄像头版：直接做这个动作"]
	# 只展示当前教学障碍，放在人物前方
	for ob in obstacles:
		ob.visible = ob.get_meta("kind") == kind
		# 教学模式保留徽章+文字标签提示（正式跑酷已去掉，v30）
		if ob.has_meta("label"):
			ob.get_meta("label").visible = ob.visible
			ob.get_meta("label").modulate.a = 1.0
		if ob.has_meta("badge"):
			ob.get_meta("badge").visible = ob.visible
		if ob.visible:
			ob.position.z = -4.6
			ob.set_meta("done", false)
			ob.set_meta("cleared", false)

func _tutorial_action(kind: String) -> void:
	if tutorial_wait > 0.0 or tutorial_idx >= TUTORIAL_KINDS.size():
		return
	action_name = kind
	action_t = 0.0
	if kind == TUTORIAL_KINDS[tutorial_idx]:
		tutorial_msg = "成功！太棒了"
		tutorial_wait = 1.15
		_show_popup("成功！")
		_fx_success(kind)
		play_sfx("success", 1.0, -8.0)
		play_sfx("coin", 1.0, -12.0)
	else:
		tutorial_msg = "不对哦，再试一次"
		_show_popup("再试一次")
		play_sfx("fail", 1.0, -10.0)
	_tutorial_refresh()

func _tutorial_finish() -> void:
	tutorial_done = true
	_save_settings()
	for ob in obstacles:
		ob.visible = true
		if ob.has_meta("label"):
			ob.get_meta("label").visible = false
		if ob.has_meta("badge"):
			ob.get_meta("badge").visible = false
	_enter_state("select")

func _reset_run() -> void:
	for ob in obstacles.duplicate():
		if ob.get_meta("extra", false):
			obstacles.erase(ob)
			movers.erase(ob)
			ob.queue_free()
	session.reset()
	action_name = ""; item_use_t = -1.0
	if glide_board != null:
		glide_board.visible = false
	for i in range(obstacles.size()):
		var ob: Node3D = obstacles[i]
		ob.position.z = (-18.0 - i * 13.0) if demo else (-26.0 - i * 19.0)
		ob.set_meta("done", false)
		ob.set_meta("triggered", false)
		ob.set_meta("cleared", false)

func _do_action(kind: String, t_event_game := -1.0) -> void:
	action_name = kind
	action_t = 0.0
	match kind:
		"mudpit": play_sfx("jump", 1.0, -10.0)
		"bar": play_sfx("squat", 1.0, -10.0)
		"star_left", "star_right": play_sfx("star", 1.0, -8.0)
		"brick": play_sfx("punch", 1.0, -4.0)
	# 判定按动作发生时刻的障碍位置（感知事件带 t_event_game，链路延迟 80~150ms
	# 不再吃判定窗）；键盘 t_event_game=-1 即当前帧，行为不变。
	# 障碍快照喂纯逻辑层，命中才回写 cleared 标记。
	var age := 0.0
	if t_event_game >= 0.0:
		age = clampf(Time.get_ticks_msec() / 1000.0 - t_event_game, 0.0, 0.6)
	var snapshot: Array = []
	for ob in obstacles:
		snapshot.append({"kind": ob.get_meta("kind"), "z": ob.position.z,
			"done": ob.get_meta("done"), "cleared": ob.get_meta("cleared", false)})
	var hit: int = session.try_clear(kind, snapshot, age)
	if hit >= 0:
		obstacles[hit].set_meta("cleared", true)

func _on_perception_event(event_name: String, _amplitude: float, t_event_game: float) -> void:
	if event_name == "PAUSE":  # 双手胸前打叉暂停/继续
		if paused_game:
			_resume_game()
		elif state == "play" or two_p_layer != null:
			_pause_game()
		return
	if paused_game or settings_open or not EVENT_TO_KIND.has(event_name):
		return
	var kind: String = EVENT_TO_KIND[event_name]
	if two_p_layer != null:  # 双人感知暂只驱动 P1（双人骨骼分离待摄像头联调）
		if not two_p_done and two_p_players.size() > 0:
			two_p_players[0]._do_action(kind, t_event_game)
	elif state == "tutorial":
		_tutorial_action(kind)
	elif state == "play":
		_do_action(kind, t_event_game)

func handle_key(keycode: int) -> void:
	# 双人键盘映射：P1 WASD+QEFRT+空格道具；P2 方向键+数字键1-5+回车/小键盘0道具
	if state != "play":
		return
	var kind := ""
	if player_id == 0:
		match keycode:
			KEY_W: kind = "mudpit"
			KEY_S: kind = "bar"
			KEY_Q: kind = "star_left"
			KEY_E: kind = "star_right"
			KEY_F: kind = "brick"
			KEY_R: kind = "beam"
			KEY_T: kind = "puddle"
			KEY_SPACE:
				_use_item()
				return
			KEY_UP:
				if not embedded: kind = "mudpit"
			KEY_DOWN:
				if not embedded: kind = "bar"
	else:
		match keycode:
			KEY_UP: kind = "mudpit"
			KEY_DOWN: kind = "bar"
			KEY_1, KEY_KP_1: kind = "star_left"
			KEY_2, KEY_KP_2: kind = "star_right"
			KEY_3, KEY_KP_3: kind = "brick"
			KEY_4, KEY_KP_4: kind = "beam"
			KEY_5, KEY_KP_5: kind = "puddle"
			KEY_ENTER, KEY_KP_ENTER, KEY_KP_0:
				_use_item()
				return
	if kind != "":
		_do_action(kind)

func _unhandled_input(event: InputEvent) -> void:
	if embedded:
		return  # 分屏输入由协调器统一路由，避免双份触发
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var kc: int = event.keycode
	# 设置菜单优先（大厅或暂停中打开）
	if settings_open:
		match kc:
			KEY_ESCAPE:
				_close_settings()
			KEY_UP, KEY_W:
				settings_idx = (settings_idx + 7) % 8
				_refresh_settings()
			KEY_DOWN, KEY_S:
				settings_idx = (settings_idx + 1) % 8
				_refresh_settings()
			KEY_LEFT, KEY_A:
				_settings_adjust(-1)
			KEY_RIGHT, KEY_D:
				_settings_adjust(1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_settings_activate()
		return
	# 暂停菜单
	if paused_game:
		match kc:
			KEY_ESCAPE:
				_resume_game()
			KEY_UP, KEY_W:
				pause_idx = (pause_idx + 3) % 4
				_refresh_pause()
			KEY_DOWN, KEY_S:
				pause_idx = (pause_idx + 1) % 4
				_refresh_pause()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_pause_activate()
		return
	if kc == KEY_F9:
		_toggle_dev_slow()  # 开发慢速：任意状态可切，默认关
		_save_settings()
		return
	if kc == KEY_F10:
		quality = (quality + 1) % 3
		_apply_quality()
		_save_settings()
		if state == "lobby":
			_refresh_lobby_text()
		return
	if two_p_layer != null:
		if two_p_done:
			if kc in [KEY_ENTER, KEY_KP_ENTER]:
				_start_two_player()
			elif kc == KEY_ESCAPE:
				_exit_two_player()
		elif kc == KEY_ESCAPE:
			_pause_game()  # 双人同样 Esc 暂停，整局冻结
		else:
			for pl in two_p_players:
				pl.handle_key(kc)
		return
	if state == "tutorial":
		if kc == KEY_ESCAPE:
			tutorial_done = true
			_save_settings()
			for ob in obstacles:
				ob.visible = true
			_enter_state("lobby")
			return
		var tkind := ""
		match kc:
			KEY_W, KEY_UP: tkind = "mudpit"
			KEY_S, KEY_DOWN: tkind = "bar"
			KEY_Q: tkind = "star_left"
			KEY_E: tkind = "star_right"
			KEY_F: tkind = "brick"
			KEY_R: tkind = "beam"
			KEY_T: tkind = "puddle"
		if tkind != "":
			_tutorial_action(tkind)
		return
	if state == "play":
		if kc == KEY_ESCAPE:
			_pause_game()
			return
		handle_key(kc)
		return
	if state == "lobby":
		match kc:
			KEY_ESCAPE:
				get_tree().change_scene_to_file("res://home.tscn")  # v31 Esc 回首页
				return
			KEY_G:
				game_choice = "rhythm" if game_choice == "runner" else "runner"
				_refresh_lobby_text()
				return
			KEY_1:
				mode_2p = false
				_enter_state("lobby")
				return
			KEY_2:
				mode_2p = true
				_enter_state("lobby")
				return
			KEY_TAB:
				mode_2p = not mode_2p
				_enter_state("lobby")
				return
			KEY_T:
				theme_choice = "pastoral" if theme_choice == "future" else "future"
				_save_settings()
				get_tree().reload_current_scene()  # 重建场景应用主题，static 保留选择
				return
			KEY_O:
				_open_settings("lobby")
				return
			KEY_H:
				_enter_state("tutorial")
				return
	if event.is_action_pressed("ui_accept"):
		match state:
			"lobby":
				if game_choice == "rhythm":
					get_tree().change_scene_to_file("res://rhythm.tscn")
				else:
					_enter_state("select")
			"select":
				if mode_2p:
					_start_two_player()
				else:
					_enter_state("countdown")
			"result": _enter_state("countdown")
	elif event.is_action_pressed("ui_cancel") and state == "result":
		_enter_state("lobby")
	elif state == "select" and event.is_action_pressed("ui_left"):
		sel_idx = (sel_idx + MODELS.size() - 1) % MODELS.size()
		_load_avatar_model()
		_enter_state("select")
	elif state == "select" and event.is_action_pressed("ui_right"):
		sel_idx = (sel_idx + 1) % MODELS.size()
		_load_avatar_model()
		_enter_state("select")

# ---------- 双人分屏协调器 ----------
func _start_two_player() -> void:
	if two_p_layer != null:
		two_p_layer.queue_free()
		two_p_layer = null
		two_p_players.clear()
	# 隐藏主实例世界与 UI（BGM 保留），协调器只管分屏与结算
	# 记录被隐藏的节点，退出时按原状恢复（glide_board 等默认隐藏的节点不能被一律置 true）
	if _hidden_children.is_empty():
		for ch in get_children():
			if (ch is Node3D or ch is CanvasLayer) and ch.visible:
				_hidden_children.append(ch)
				ch.visible = false
			elif ch is Node3D or ch is CanvasLayer:
				ch.visible = false
	two_p_layer = CanvasLayer.new()
	two_p_layer.layer = 20
	add_child(two_p_layer)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.08, 0.2) if _is_future() else Color(0.74, 0.83, 0.78)  # 视口间隙底色随主题
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	two_p_layer.add_child(bg)
	var scene: PackedScene = load("res://runner3d.tscn")
	for i in range(2):
		var cont := SubViewportContainer.new()
		cont.anchor_left = 0.5 * i
		cont.anchor_right = 0.5 * (i + 1)
		cont.anchor_top = 0.0
		cont.anchor_bottom = 1.0
		cont.stretch = true
		two_p_layer.add_child(cont)
		var vp := SubViewport.new()
		var ws := get_viewport().get_visible_rect().size
		vp.size = Vector2i(int(ws.x / 2), int(ws.y))
		vp.own_world_3d = true
		# 双视口画质跟随档位（高档封顶 MSAA2+FXAA 保 N100 性能）；录制关 MSAA
		vp.msaa_3d = Viewport.MSAA_DISABLED if (record2p or quality == 0) else Viewport.MSAA_2X
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if quality == 0 else Viewport.SCREEN_SPACE_AA_FXAA
		vp.scaling_3d_scale = 0.85 if quality == 0 else 1.0
		vp.handle_input_locally = false
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		cont.add_child(vp)
		var pl: Node = scene.instantiate()
		pl.embedded = true
		pl.player_id = i
		pl.demo = demo
		pl.record2p = record2p
		pl.sel_idx = sel_idx if i == 0 else (sel2_idx if sel2_idx >= 0 else (sel_idx + 1) % MODELS.size())
		pl.demo_item_queue = ["attack", "double", "shield"] if i == 0 else ["glide", "attack", "shield"]
		vp.add_child(pl)
		two_p_players.append(pl)
	two_p_players[0].peer = two_p_players[1]
	two_p_players[1].peer = two_p_players[0]
	# 中央隔离带（世界内）+ 画面正中细竖线（锚点居中随窗口自适应，不写死像素）
	var divider := ColorRect.new()
	divider.color = Color(0.99, 0.96, 0.88, 0.55)
	divider.anchor_left = 0.5
	divider.anchor_right = 0.5
	divider.anchor_top = 0.0
	divider.anchor_bottom = 1.0
	divider.offset_left = -2
	divider.offset_right = 2
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	two_p_layer.add_child(divider)
	# 玩家标 + 计时
	for i in range(2):
		var lab := Label.new()
		lab.text = "P%d" % (i + 1)
		lab.add_theme_font_override("font", _ui_font())
		lab.add_theme_font_size_override("font_size", 34)
		lab.add_theme_color_override("font_color", Color(0.35, 0.62, 0.95) if i == 0 else Color(0.98, 0.58, 0.28))
		lab.add_theme_color_override("font_outline_color", Color(0.99, 0.96, 0.88))
		lab.add_theme_constant_override("outline_size", 10)
		lab.anchor_left = 0.25 + 0.5 * i
		lab.anchor_right = 0.25 + 0.5 * i
		lab.anchor_top = 1.0
		lab.anchor_bottom = 1.0
		lab.offset_left = -24
		lab.offset_top = -52
		two_p_layer.add_child(lab)
	var timer_panel := PanelContainer.new()
	timer_panel.anchor_left = 0.5; timer_panel.anchor_right = 0.5
	timer_panel.offset_left = -54; timer_panel.offset_right = 54
	timer_panel.offset_top = 168; timer_panel.offset_bottom = 218  # 提示下移，与 HUD 同档
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(1.0, 1.0, 1.0, 0.96)
	tsb.set_corner_radius_all(25)
	tsb.border_width_bottom = 4
	tsb.border_color = Color(0.45, 0.68, 0.48)
	timer_panel.add_theme_stylebox_override("panel", tsb)
	timer_panel.z_index = 10
	two_p_layer.add_child(timer_panel)
	two_p_timer_label = Label.new()
	two_p_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	two_p_timer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	two_p_timer_label.add_theme_font_override("font", _ui_font())
	two_p_timer_label.add_theme_font_size_override("font_size", 30)
	two_p_timer_label.add_theme_color_override("font_color", Color(0.16, 0.32, 0.3))
	timer_panel.add_child(two_p_timer_label)
	# 结算面板（先隐藏）
	two_p_result_panel = PanelContainer.new()
	two_p_result_panel.anchor_left = 0.5; two_p_result_panel.anchor_right = 0.5
	two_p_result_panel.anchor_top = 0.5; two_p_result_panel.anchor_bottom = 0.5
	two_p_result_panel.offset_left = -360; two_p_result_panel.offset_right = 360
	two_p_result_panel.offset_top = -250; two_p_result_panel.offset_bottom = 250
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 1.0, 1.0, 0.97)
	sb.set_corner_radius_all(28)
	sb.set_content_margin_all(36)
	two_p_result_panel.add_theme_stylebox_override("panel", sb)
	two_p_result_panel.visible = false
	two_p_layer.add_child(two_p_result_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 20)
	two_p_result_panel.add_child(vb)
	var title := Label.new()
	title.text = "双人结算"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", _ui_font())
	title.add_theme_font_size_override("font_size", 56)
	title.add_theme_color_override("font_color", Color(0.16, 0.36, 0.42))
	vb.add_child(title)
	two_p_result_body = Label.new()
	two_p_result_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	two_p_result_body.add_theme_font_override("font", _ui_font())
	two_p_result_body.add_theme_font_size_override("font_size", 36)
	two_p_result_body.add_theme_color_override("font_color", Color(0.3, 0.24, 0.16))
	vb.add_child(two_p_result_body)
	var hint := Label.new()
	hint.text = "回车再来一局 · Esc 回大厅"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_override("font", _ui_font())
	hint.add_theme_font_size_override("font_size", 28)
	hint.add_theme_color_override("font_color", Color(0.45, 0.55, 0.5))
	vb.add_child(hint)
	two_p_done = false
	two_p_t = 0.0
	two_p_result_t = 0.0
	state = "two_player"

func _process_two_player(delta: float) -> void:
	if two_p_done:
		two_p_result_t += delta
		if record2p and two_p_result_t > 2.6:
			get_tree().quit()
		return
	var limit := 15.5 if record2p else 90.0
	if two_p_players.size() == 2 and two_p_players[0].state == "play":
		two_p_t += delta
	two_p_timer_label.text = "%ds" % int(ceil(max(limit - two_p_t, 0.0)))
	var p1: Node = two_p_players[0]
	var p2: Node = two_p_players[1]
	if p1.lives <= 0 or p2.lives <= 0 or two_p_t >= limit:
		_finish_two_player()

func _finish_two_player() -> void:
	two_p_done = true
	two_p_result_t = 0.0
	var p1: Node = two_p_players[0]
	var p2: Node = two_p_players[1]
	for pl in two_p_players:
		if pl.state == "play":
			pl._enter_state("result")
	var winner := ""
	if p1.lives <= 0 and p2.lives > 0:
		winner = "P2 获胜！"
	elif p2.lives <= 0 and p1.lives > 0:
		winner = "P1 获胜！"
	elif p1.score != p2.score:
		winner = "P1 获胜！" if p1.score > p2.score else "P2 获胜！"
	elif int(p1.dist) != int(p2.dist):
		winner = "P1 获胜！" if p1.dist > p2.dist else "P2 获胜！"
	else:
		winner = "平局！"
	two_p_result_body.text = "%s\n\nP1  ★ %d   %dm   连击 x%d   %s\nP2  ★ %d   %dm   连击 x%d   %s" % [
		winner,
		p1.score, int(p1.dist), p1.max_combo, "♥".repeat(max(p1.lives, 0)),
		p2.score, int(p2.dist), p2.max_combo, "♥".repeat(max(p2.lives, 0))]
	two_p_result_panel.visible = true
	two_p_result_panel.pivot_offset = Vector2(360, 250)
	two_p_result_panel.scale = Vector2.ONE * 0.92
	var tw := create_tween()
	tw.tween_property(two_p_result_panel, "scale", Vector2.ONE, 0.45) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	play_sfx("milestone", 1.0, -6.0)

func _exit_two_player() -> void:
	if two_p_layer != null:
		two_p_layer.queue_free()
		two_p_layer = null
	two_p_players.clear()
	for ch in _hidden_children:
		if is_instance_valid(ch):
			ch.visible = true
	_hidden_children.clear()
	_enter_state("lobby")
