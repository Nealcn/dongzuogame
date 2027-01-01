extends Node3D
## 音乐律动跟练（v27 手部四方位）：2 首曲目 x 3 难度整首歌（v26），无拍手/扭腰，
## 第一视角无中央提示；手部左上/左下/右上/右下四方位目标圈，球音符飞入圈触碰判定，
## 脚下四方块踏步保留。默认第一视角霓虹隧道，V 键切领舞儿童模式。
## 复用三层架构：感知事件（PerceptionClient 信号）/ Avatar 领舞 / 本游戏层。
## 规则见 RULES-rhythm.md。键盘模拟与摄像头事件走同一 _do_action 入口。

## 规则层（架构阶段2）：谱面生成 logic/chart_generator.gd 纯函数，
## 判定/计分 logic/rhythm_session.gd + rhythm_judgement.gd 纯逻辑，
## 本脚本只做表现并监听 session 信号。
const RhythmSessionScript := preload("res://logic/rhythm_session.gd")
const ChartGeneratorScript := preload("res://logic/chart_generator.gd")
const CustomSongsScript := preload("res://logic/custom_songs.gd")
var session := RhythmSessionScript.new()
var chart_validation := {}  # 最近谱面感知约束校验报告（同动作/判定窗重叠）
const RhythmUIScript := preload("res://view/rhythm_ui.gd")
var ui = RhythmUIScript.new()  # 律动界面层（view/rhythm_ui.gd；只做表现，不参与判定）
const TOON := preload("res://assets/shaders/toon.gdshader")
const OUTLINE := preload("res://assets/shaders/outline.gdshader")
const ENERGY_WALL := preload("res://assets/shaders/energy_wall.gdshader")

const ACTIONS := RhythmData.ACTIONS
const EVENT_TO_ACTION := RhythmData.EVENT_TO_ACTION
const HAND_POS := RhythmData.HAND_POS
const PAD_X := RhythmData.PAD_X
## 曲目/难度表读 data/rhythm_songs.json（与 Python 音频生成脚本同源，改一处即改两处）
const SFX := {"success": "res://assets/audio/success.ogg",
	"coin": "res://assets/audio/coin.ogg", "combo": "res://assets/audio/combo.ogg",
	"milestone": "res://assets/audio/milestone.ogg", "star": "res://assets/audio/star.ogg",
	"jump": "res://assets/audio/jump.ogg", "punch": "res://assets/audio/punch.ogg"}

var _sm := StateMachine.rhythm()
var state: String:
	get: return _sm.name()
	set(v): _sm.go(v)
var state_t := 0.0
var demo := false
var song_idx := 0
var diff_idx := 1  # 默认普通
var songs: Array = []  # 内置曲目 + 自选歌曲包（_rebuild_songs 填充）
var custom_demo := false  # --record-custom：演示自选歌曲
var import_msg := ""  # 导入结果提示（选歌页显示）
var sections: Array = []  # 运行时段落 {name,kind,bpm,beats,spb,start}
var beat_times: Array = []  # 每拍起始时刻（拍点脉冲用，与音符解耦）
var notes: Array:  # {action,time,bpm,section,judged}，委托 session
	get: return session.notes
	set(v): session.load_chart(v)
var fp_pools := {}  # action -> Array[Node3D] 音符节点池（整首歌音符多，不逐个建节点）
var demo_stage := 0
var demo_seek := -1.0
var demo_played := 0
var song_t := 0.0
var song_dur := 0.0
var countin_beats := 4
var countin_t := 0.0
var last_count := -1
var last_beat := -1
var last_section := -1
var score: int:
	get: return session.score
	set(v): session.score = v
var combo: int:
	get: return session.combo
	set(v): session.combo = v
var max_combo: int:
	get: return session.max_combo
	set(v): session.max_combo = v
var n_perfect: int:
	get: return session.n_perfect
	set(v): session.n_perfect = v
var n_good: int:
	get: return session.n_good
	set(v): session.n_good = v
var n_miss: int:
	get: return session.n_miss
	set(v): session.n_miss = v
var best_all := {}  # {song_id: {diff_id: {score, stars}}}
var paused_game := false
var t := 0.0

var view_mode := "fp"  # fp 第一视角未来科幻（默认）/ leader 领舞儿童模式
var leader_root: Node3D
var fp_root: Node3D
var env_ref: Environment
var sky_mat: ProceduralSkyMaterial
var sun_ref: DirectionalLight3D
var fp_rings: Array = []
var fp_dashes: Array = []
var fp_pad_mats := {}
var fp_pad_flash := {}
var fp_hand_mats := {}
var fp_hand_flash := {}
var fp_hand_rings := {}  # action -> Node3D 四方位目标圈
var avatar: Avatar
var perception: PerceptionClient
var input_router  # InputRouter 实例（约定 API，动态调用兼容同事并行实现）
var _router_session := -1
var gesture: GestureNav
var cam: Camera3D
var arch: MeshInstance3D
var arch_mat: StandardMaterial3D
var backdrop_mats: Array = []
var edge_light_mats: Array = []
var floaters: Array = []
var burst: CPUParticles3D
const LEADER_X := -0.78
const LEADER_Y := 0.39  # 舞台内盘顶 0.225 + KayKit 脚底偏移 0.16（旧 0.34 脚沉内盘 4.5cm）
var leader_action := ""
var leader_t := 0.0
var leader_dur := 0.55
var leader_note_idx := -1

var bgm_player: AudioStreamPlayer
var sfx_pool: Array = []
var sfx_idx := 0
var adaptive := AdaptiveQuality.new()
var _adaptive_last_ms := 0
var music_volume := 80
var sfx_volume := 90

var shot_path := ""
var shot_frame := 210
var shot_frames := 0
var demo_fired := {}
var _section_idx := 0
var _beat_idx := -1
var _hud_bpm_text := ""
var _sfx_cache := {}

func _mat(c: Color, outline := 0.0, emission := Color(0, 0, 0)) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo_color", c)
	m.set_shader_parameter("shadow_tint", Palettes.RHYTHM["periwinkle"])
	if emission != Color(0, 0, 0):
		m.set_shader_parameter("emission_color", emission)
		m.set_shader_parameter("emission_energy", 1.4)
	if outline > 0.0:
		var om := ShaderMaterial.new()
		om.shader = OUTLINE
		om.set_shader_parameter("outline_width", outline)
		m.next_pass = om
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, c: Color, outline := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = _mat(c, outline)
	mi.position = pos
	parent.add_child(mi)
	return mi

func _ball(parent: Node3D, r: float, pos: Vector3, c: Color, emission := Color(0, 0, 0)) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2
	s.radial_segments = 16
	s.rings = 8
	mi.mesh = s
	mi.material_override = _mat(c, 0.0, emission)
	mi.position = pos
	parent.add_child(mi)
	return mi

func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := CylinderMesh.new()
	s.top_radius = r_top
	s.bottom_radius = r_bot
	s.height = h
	s.radial_segments = 36
	mi.mesh = s
	mi.material_override = _mat(c)
	mi.position = pos
	parent.add_child(mi)
	return mi

func _ready() -> void:
	session.note_hit.connect(_on_note_hit)
	session.note_missed.connect(_on_note_missed)
	var cli_skel := ""
	for arg in OS.get_cmdline_user_args():
		if arg in ["--record-v22", "--record-v23", "--record-v24", "--record-v25",
				"--record-v26", "--record-v27", "--demo-rhythm"]:
			demo = true
		elif arg == "--record-custom":
			demo = true
			custom_demo = true
		elif arg == "--leader":
			view_mode = "leader"
		elif arg == "--fp":
			view_mode = "fp"
		elif arg.begins_with("--song="):
			song_idx = int(arg.trim_prefix("--song="))
		elif arg.begins_with("--diff="):
			diff_idx = clampi(int(arg.trim_prefix("--diff=")), 0, RhythmData.difficulties().size() - 1)
		elif arg == "--skeleton-feedback":
			cli_skel = "on"
		elif arg == "--no-skeleton-feedback":
			cli_skel = "off"
		elif arg.begins_with("--shot="):
			shot_path = arg.trim_prefix("--shot=")
		elif arg.begins_with("--shot-frame="):
			shot_frame = int(arg.trim_prefix("--shot-frame="))
	if demo:
		# 录制软件渲染降内部分辨率（实机游玩不走 demo，不受影响）
		RenderingServer.viewport_set_scaling_3d_scale(
			get_viewport().get_viewport_rid(), 0.8)
	_load_settings_volumes()
	if cli_skel == "on":
		GameSettings.skeleton_feedback = true
	elif cli_skel == "off":
		GameSettings.skeleton_feedback = false
	adaptive.reset(GameSettings.quality)
	if not demo:
		_apply_adaptive_quality()
	_load_best()
	_rebuild_songs()
	if custom_demo:
		for i in range(songs.size()):
			if songs[i].get("custom", false):
				song_idx = i
				break
	song_idx = clampi(song_idx, 0, maxi(0, songs.size() - 1))
	_build_scene()
	_build_leader()
	ui.build(self, Callable(self, "_on_import_selected"))
	_init_audio()
	_ensure_pools()
	_build_chart()
	_apply_view_mode()
	# 感知事件路由（预留）：摄像头事件与键盘走同一入口；Web 无 UDP 不绑
	if not OS.has_feature("web"):
		perception = PerceptionClient.new()
		add_child(perception)
		perception.attach(avatar)  # 阶段0：骨骼镜像；fp 模式作左下真实动作预览，
		# leader 模式是示范者不镜像（_process 按 view_mode 开关 mirror_active）
		_bind_input_router()
		gesture = GestureNav.new()
		ui.ui_layer.add_child(gesture)
		gesture.setup(perception)
		gesture.nav.connect(_on_gesture_nav)
		var cam_status := CameraStatus.new()
		add_child(cam_status)
		cam_status.setup(perception, 1)
	_enter_state("ready")

func _load_settings_volumes() -> void:
	GameSettings.load_all()
	music_volume = GameSettings.music_volume
	sfx_volume = GameSettings.sfx_volume

func _apply_adaptive_quality() -> void:
	var vp := get_viewport()
	match adaptive.effective:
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
	if env_ref != null:
		env_ref.glow_enabled = adaptive.effective > 0
	if sun_ref != null:
		sun_ref.shadow_enabled = adaptive.effective > 0

func _adaptive_tick() -> void:
	if demo:
		return
	var now := Time.get_ticks_msec()
	if _adaptive_last_ms == 0:
		_adaptive_last_ms = now
		return
	var real_delta := float(now - _adaptive_last_ms) / 1000.0
	_adaptive_last_ms = now
	if real_delta <= 0.0 or real_delta > 0.5:
		return
	if adaptive.sample(float(Engine.get_frames_per_second()), real_delta,
			GameSettings.quality, GameSettings.auto_quality):
		_apply_adaptive_quality()
		GameLog.info("perf", "律动自适应画质 -> %d（fps=%d）" % [adaptive.effective, Engine.get_frames_per_second()])

func _load_best() -> void:
	best_all = ProfileStore.best_rhythm()  # 当前档案最佳（多档案）

func _best_for(si: int, di: int) -> Dictionary:
	var by_diff_v: Variant = best_all.get(songs[si]["id"], {})
	if not (by_diff_v is Dictionary):
		return {"score": 0, "stars": 0}
	var entry: Variant = by_diff_v.get(RhythmData.difficulties()[di]["id"], {"score": 0, "stars": 0})
	return entry if entry is Dictionary else {"score": 0, "stars": 0}

func _save_best(stars: int) -> void:
	var sid: String = songs[song_idx]["id"]
	var did: String = RhythmData.difficulties()[diff_idx]["id"]
	if score > int(_best_for(song_idx, diff_idx).get("score", 0)):
		if not best_all.has(sid):
			best_all[sid] = {}
		best_all[sid][did] = {"score": score, "stars": stars}
	ProfileStore.save_best_rhythm(best_all)

func _build_scene() -> void:
	leader_root = Node3D.new()
	add_child(leader_root)
	fp_root = Node3D.new()
	add_child(fp_root)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sky_mat = sm
	sm.sky_top_color = Palettes.RHYTHM["blue"]
	sm.sky_horizon_color = Palettes.RHYTHM["peach"]
	sm.ground_bottom_color = Palettes.RHYTHM["blue"]
	sm.ground_horizon_color = Palettes.RHYTHM["peach"]
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Palettes.RHYTHM["blue_pale"]
	env.ambient_light_energy = 0.22
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.adjustment_enabled = true
	env.adjustment_brightness = 0.95
	env.adjustment_saturation = 1.05
	env.glow_enabled = adaptive.effective > 0
	env.glow_intensity = 0.3
	env.glow_hdr_threshold = 0.95
	we.environment = env
	env_ref = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -28, 0)
	sun.light_energy = 0.95
	sun.light_color = Palettes.RHYTHM["cream"]
	sun.shadow_enabled = adaptive.effective > 0
	sun.shadow_opacity = 0.7
	sun_ref = sun
	add_child(sun)
	cam = Camera3D.new()
	cam.position = Vector3(-0.25, 1.62, 4.7)
	cam.rotation_degrees = Vector3(-7, 0, 0)
	cam.fov = 55
	cam.near = 0.2
	cam.far = 120.0
	add_child(cam)
	# 地面 + 舞台
	_box(leader_root, Vector3(40, 0.1, 30), Vector3(0, -0.06, -4), Palettes.RHYTHM["panel"])
	_cyl(leader_root, 1.38, 1.52, 0.18, Vector3(LEADER_X, 0.09, 0), Palettes.RHYTHM["peach"])
	_cyl(leader_root, 1.12, 1.12, 0.05, Vector3(LEADER_X, 0.20, 0), Palettes.RHYTHM["coral"])
	# 舞台边灯（每拍变色）
	for i in range(12):
		var a := TAU * float(i) / 12.0
		var p := Vector3(LEADER_X + cos(a) * 1.45, 0.16, sin(a) * 1.45)
		var b := _ball(leader_root, 0.07, p, Palettes.RHYTHM["amber"], Palettes.RHYTHM["amber"])
		edge_light_mats.append(b.material_override)
	# 背景律动背板（每拍轮换色相，材质独立不共享）
	var hues := [0.0, 0.09, 0.36, 0.55, 0.75, 0.9]
	for i in range(6):
		var c := Color.from_hsv(hues[i], 0.72, 0.92)
		var mi := _box(leader_root, Vector3(0.95, 3.6 - abs(i - 2.5) * 0.35, 0.18),
			Vector3(-3.4 + i * 1.12, 1.7, -2.6), c, 0.015)
		backdrop_mats.append(mi.material_override)
	# 领舞身后节拍环（每拍脉冲扩散）
	arch = MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 1.55
	tor.outer_radius = 1.68
	tor.rings = 48
	tor.ring_segments = 10
	arch.mesh = tor
	arch_mat = StandardMaterial3D.new()
	arch_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arch_mat.albedo_color = Color(Palettes.RHYTHM["amber"], 0.9)
	arch_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	arch.material_override = arch_mat
	arch.position = Vector3(LEADER_X, 1.45, -1.15)
	arch.rotation_degrees.x = 90.0  # Torus 默认环面水平，旋转后正对镜头
	arch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	leader_root.add_child(arch)
	# 两侧音箱
	for sx in [-3.15, 1.55]:
		_box(leader_root, Vector3(0.62, 1.15, 0.5), Vector3(sx, 0.58, -1.4), Palettes.RHYTHM["panel"], 0.015)
		_cyl(leader_root, 0.20, 0.20, 0.06, Vector3(sx, 0.82, -1.13), Palettes.RHYTHM["coral"]).rotation_degrees.x = 90
		_cyl(leader_root, 0.12, 0.12, 0.06, Vector3(sx, 0.36, -1.13), Palettes.RHYTHM["cyan_soft"]).rotation_degrees.x = 90
	# 漂浮星星/气球（律动上下浮）
	var float_colors := [Palettes.RHYTHM["amber"], Palettes.RHYTHM["pink"], Palettes.RHYTHM["cyan_soft"],
		Palettes.RHYTHM["green"], Palettes.RHYTHM["lavender"]]
	for i in range(10):
		var p := Vector3(-3.6 + i * 0.78, 3.1 + (i % 3) * 0.35, -1.9 - (i % 2) * 0.5)
		var b := _ball(leader_root, 0.13, p, float_colors[i % float_colors.size()],
			float_colors[i % float_colors.size()] * 0.7)
		floaters.append({"node": b, "base_y": p.y, "phase": float(i) * 0.7})
	# 命中粒子
	burst = CPUParticles3D.new()
	burst.amount = 26
	burst.lifetime = 0.7
	burst.one_shot = true
	burst.explosiveness = 0.9
	burst.direction = Vector3(0, 1, 0)
	burst.spread = 55.0
	burst.initial_velocity_min = 1.6
	burst.initial_velocity_max = 3.0
	burst.gravity = Vector3(0, -4.5, 0)
	burst.scale_amount_min = 0.035
	burst.scale_amount_max = 0.07
	burst.color = Palettes.RHYTHM["amber"]
	burst.position = Vector3(LEADER_X, 1.5, 0.4)
	burst.emitting = false
	add_child(burst)  # 粒子两模式共用，位置随模式切换
	# 人物补光
	var fill := OmniLight3D.new()
	fill.position = Vector3(LEADER_X - 0.6, 2.2, 3.2)
	fill.light_energy = 0.35
	fill.light_color = Palettes.RHYTHM["cream"]
	fill.omni_range = 6.0
	fill.shadow_enabled = false
	add_child(fill)
	_build_fp_scene()


func _glow(c: Color) -> ShaderMaterial:
	# albedo 压暗 + emission 原色，避免自发光叠加过曝成白色
	return _mat(c * 0.55, 0.0, c)

func _energy_plane(parent: Node3D, w: float, h: float, pos: Vector3,
		ry := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(w, h)
	pm.orientation = PlaneMesh.FACE_Z
	mi.mesh = pm
	var m := ShaderMaterial.new()
	m.shader = ENERGY_WALL
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.rotation_degrees.y = ry
	parent.add_child(mi)
	return mi

func _label3d(parent: Node3D, text: String, pos: Vector3, size := 128,
		color := Color.WHITE) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = ui._ui_font()
	l.font_size = size
	l.pixel_size = 0.0042
	l.modulate = color
	l.outline_size = 14
	l.outline_modulate = Color(Palettes.RHYTHM["panel"], 0.95)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = false
	l.position = pos
	parent.add_child(l)
	return l

func _build_fp_scene() -> void:
	# 第一视角大气霓虹隧道（v25）：纯黑底 + 大而疏的同心霓虹圆环（辉光晕）
	# + 两侧像素城市光点 + 底部四个大方块判定区（脚印滑入对应方块时踏下）
	# + 左青右粉四车道光带。左下真实动作预留区在 UI 层（见 _build_ui）。
	var cyan := Palettes.RHYTHM["cyan"]
	var pink := Palettes.RHYTHM["pink"]
	var ground := _box(fp_root, Vector3(120, 0.1, 190), Vector3(0, -0.12, -70), Color.BLACK)
	ground.material_override = _unshaded(Palettes.RHYTHM["void"])
	var track := _box(fp_root, Vector3(7.6, 0.09, 190), Vector3(0, -0.02, -70), Color.BLACK)
	track.material_override = _unshaded(Palettes.RHYTHM["void"])
	# 四车道光带：左青右粉，越靠外越亮，透视汇聚到隧道中心
	for spec in [[-3.24, cyan, 0.11], [-1.62, Palettes.RHYTHM["blue"], 0.07],
			[0.0, Palettes.RHYTHM["purple"], 0.06], [1.62, Palettes.RHYTHM["pink"], 0.07],
			[3.24, pink, 0.11]]:
		var strip := _box(fp_root, Vector3(spec[2], 0.06, 190),
			Vector3(spec[0], 0.03, -70), spec[1])
		strip.material_override = _glow(spec[1])
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 底部四个大方块判定区：深色大方块 + 粗霓虹边框 + 内框 + 大数字
	var pad_actions := ["step_1", "step_2", "step_3", "step_4"]
	for i in range(4):
		var px: float = PAD_X[pad_actions[i]]
		var edge_c: Color = _fp_color(pad_actions[i])
		var pad := _box(fp_root, Vector3(1.50, 0.12, 1.50), Vector3(px, 0.04, 2.05),
			Palettes.RHYTHM["void"])
		pad.material_override = _glow(Palettes.RHYTHM["void"])
		pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fp_pad_mats[pad_actions[i]] = pad.material_override
		fp_pad_flash[pad_actions[i]] = 0.0
		# 粗边框四边
		for spec in [[Vector3(px, 0.11, 2.78), Vector3(1.56, 0.06, 0.10)],
				[Vector3(px, 0.11, 1.32), Vector3(1.56, 0.06, 0.10)],
				[Vector3(px - 0.75, 0.11, 2.05), Vector3(0.10, 0.06, 1.50)],
				[Vector3(px + 0.75, 0.11, 2.05), Vector3(0.10, 0.06, 1.50)]]:
			var fr := _box(fp_root, spec[1], spec[0], edge_c)
			fr.material_override = _glow(edge_c)
			fr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# 内框（脚印落点参照）
		for spec in [[Vector3(px, 0.105, 2.48), Vector3(0.92, 0.04, 0.05)],
				[Vector3(px, 0.105, 1.62), Vector3(0.92, 0.04, 0.05)],
				[Vector3(px - 0.46, 0.105, 2.05), Vector3(0.05, 0.04, 0.90)],
				[Vector3(px + 0.46, 0.105, 2.05), Vector3(0.05, 0.04, 0.90)]]:
			var inner := _box(fp_root, spec[1], spec[0], edge_c)
			inner.material_override = _glow(edge_c * 0.55)
			inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# 方块编号 1-4 与方位字（左上/左下/右上/右下）均已按用户要求移除
	# 四方位手部目标圈已移除（用户要求）：左上/左下/右上/右下 常驻双环、辉光晕、
	# 方位字与对角刻度不再显示。球音符仍沿原路线飞向 HAND_POS 目标点（伸手位置不变）。
	# 大气圆环隧道：圆环更大（半径约 6.1m）、更疏（20 道，间距 6m）、管更粗，
	# 每道外加一圈半透明辉光晕；青->蓝->紫->品红渐变，呼吸缩放见 _process
	var ring_palette := [Palettes.RHYTHM["cyan"], Palettes.RHYTHM["blue"],
		Palettes.RHYTHM["purple"], Palettes.RHYTHM["magenta"], Palettes.RHYTHM["pink"],
		Palettes.RHYTHM["purple"]]
	for i in range(24):
		var rc: Color = ring_palette[i % ring_palette.size()]
		var mi := MeshInstance3D.new()
		var tor2 := TorusMesh.new()
		tor2.inner_radius = 5.88
		tor2.outer_radius = 6.32
		tor2.rings = 72
		tor2.ring_segments = 10
		mi.mesh = tor2
		mi.material_override = _glow(rc)
		mi.position = Vector3(0, 2.55, 6.0 - i * 5.5)
		mi.rotation_degrees.x = 90.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fp_root.add_child(mi)
		fp_rings.append(mi)
		var halo := MeshInstance3D.new()
		var ht := TorusMesh.new()
		ht.inner_radius = 6.42
		ht.outer_radius = 6.92
		ht.rings = 72
		ht.ring_segments = 8
		halo.mesh = ht
		var hm := StandardMaterial3D.new()
		hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hm.albedo_color = Color(rc.r, rc.g, rc.b, 0.22)
		halo.material_override = hm
		halo.position = mi.position
		halo.rotation_degrees.x = 90.0
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fp_root.add_child(halo)
		fp_rings.append(halo)
	# 隧道深处中心辉光（纵深汇聚点）
	var core := _ball(fp_root, 1.15, Vector3(0, 2.55, -104), Palettes.RHYTHM["purple"])
	core.material_override = _glow(Palettes.RHYTHM["purple"])
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 两侧像素城市光点：更远更散（MultiMesh 合批 + 实例色）
	var dot_xforms: Array = []
	var dot_colors: Array = []
	var dot_palette := [cyan, pink, Palettes.RHYTHM["purple"], Palettes.RHYTHM["blue_pale"],
		Palettes.RHYTHM["blue"]]
	for side in [-1.0, 1.0]:
		for col in range(26):
			var cx: float = side * (8.6 + fmod(col * 2.13, 5.5))
			var cz: float = -4.0 - col * 4.2 - fmod(col * 2.3, 2.5)
			var col_h: int = 6 + int(fmod(col * 7.0 + (3.0 if side > 0 else 0.0), 16.0))
			for row in range(col_h):
				if fmod(col * 3.1 + row * 1.7, 4.0) < 1.1:
					continue
				dot_xforms.append(Transform3D(Basis.IDENTITY,
					Vector3(cx + fmod(row * 0.43, 0.35) - 0.17, 0.4 + row * 0.52, cz)))
				var dc: Color = dot_palette[int(fmod(col + row * 2.0, 5.0))]
				dot_colors.append(dc * (0.55 + fmod(row * 0.29, 0.45)))
	var dot_mm := MultiMesh.new()
	dot_mm.transform_format = MultiMesh.TRANSFORM_3D
	dot_mm.use_colors = true
	var dot_mesh := BoxMesh.new()
	dot_mesh.size = Vector3(0.28, 0.28, 0.28)
	dot_mm.mesh = dot_mesh
	dot_mm.instance_count = dot_xforms.size()
	for i in range(dot_xforms.size()):
		dot_mm.set_instance_transform(i, dot_xforms[i])
		dot_mm.set_instance_color(i, dot_colors[i])
	var dot_mmi := MultiMeshInstance3D.new()
	dot_mmi.multimesh = dot_mm
	var dot_mat := StandardMaterial3D.new()
	dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_mat.vertex_color_use_as_albedo = true
	dot_mmi.material_override = dot_mat
	dot_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fp_root.add_child(dot_mmi)
	# 车道两侧漂浮像素菱形（更大更远）
	for i in range(16):
		var side2: float = -1.0 if i % 2 == 0 else 1.0
		var dia := _box(fp_root, Vector3(0.30, 0.30, 0.08),
			Vector3(side2 * (4.6 + fmod(i * 1.03, 1.6)), 0.8 + fmod(i * 1.37, 3.4),
				-4.0 - i * 6.0), cyan if side2 < 0 else pink)
		dia.material_override = _glow(cyan if side2 < 0 else pink)
		dia.rotation_degrees.z = 45.0
		dia.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m

func _fp_color(action: String) -> Color:
	# 第一视角颜色语义：左青右粉、上亮下深（踏步/手部同侧同色，空间对应不用换算）
	match action:
		"step_1", "hand_lu":
			return Palettes.RHYTHM["cyan"]
		"step_2", "hand_ld":
			return Palettes.RHYTHM["blue"]
		"step_3", "hand_rd":
			return Palettes.RHYTHM["pink"]
		"step_4", "hand_ru":
			return Palettes.RHYTHM["pink"]
	return ACTIONS[action]["color"]

func _fp_target(action: String) -> Vector3:
	if PAD_X.has(action):
		return Vector3(PAD_X[action], 0.20, 2.05)  # 方块片底 0.155 在边框顶 0.14 之上，不穿框
	if HAND_POS.has(action):
		return HAND_POS[action] + Vector3(0, 0, 0.18)  # 球停在目标圈前方，轨道环不穿圈面
	return Vector3(0, 1.5, 1.9)

func _build_fp_note(action: String) -> Node3D:
	var root := Node3D.new()
	var c := _fp_color(action)
	# 方块片上不再写数字 1-4，手部球上不再写方位字（均按用户要求移除）
	match action:
		"step_1", "step_2", "step_3", "step_4":
			# 方块脚印音符：发光方块片 + 脚印椭圆 + 大数字，沿车道滑入底部大方块
			var tile := _box(root, Vector3(1.08, 0.09, 1.08), Vector3.ZERO, c)
			tile.material_override = _glow(c)
			tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var sole := _cyl(root, 0.30, 0.34, 0.10, Vector3(0, 0.06, 0.10), Color.WHITE)
			sole.scale.z = 1.45
			sole.material_override = _glow(Color.WHITE)
			var toe := _cyl(root, 0.15, 0.15, 0.10, Vector3(0, 0.06, -0.48), Color.WHITE)
			toe.material_override = _glow(Color.WHITE)
		"hand_lu", "hand_ld", "hand_ru", "hand_rd":
			# 手部球音符（v27 重新设计）：发光球芯 + 白热内芯 + 双轨道环，
			# 沿隧道飞向对应方位目标圈，球心入圈时伸手触碰
			var core := _ball(root, 0.34, Vector3.ZERO, c)
			core.material_override = _glow(c)
			core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var inner := _ball(root, 0.18, Vector3(0, 0, 0.18), Color.WHITE)
			inner.material_override = _glow(Color.WHITE)
			inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for spec in [[0.50, 0.575, 90.0, 0.0], [0.62, 0.68, 90.0, 62.0]]:
				var orbit := MeshInstance3D.new()
				var ot := TorusMesh.new()
				ot.inner_radius = spec[0]
				ot.outer_radius = spec[1]
				ot.rings = 44
				ot.ring_segments = 8
				orbit.mesh = ot
				orbit.material_override = _glow(c if spec[3] == 0.0 else Color.WHITE)
				orbit.rotation_degrees = Vector3(spec[2], spec[3], 0)
				orbit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(orbit)
	root.visible = false
	fp_root.add_child(root)
	return root

func _apply_view_mode() -> void:
	var fp := view_mode == "fp"
	leader_root.visible = not fp
	fp_root.visible = fp
	if fp:
		cam.position = Vector3(0, 2.62, 6.3)
		cam.rotation_degrees = Vector3(-14, 0, 0)
		cam.fov = 68
		sky_mat.sky_top_color = Color.BLACK
		sky_mat.sky_horizon_color = Palettes.RHYTHM["void"]
		sky_mat.ground_bottom_color = Color.BLACK
		sky_mat.ground_horizon_color = Palettes.RHYTHM["void"]
		env_ref.ambient_light_color = Palettes.RHYTHM["blue"]
		env_ref.ambient_light_energy = 0.14
		env_ref.adjustment_saturation = 1.28
		env_ref.adjustment_contrast = 1.08
		env_ref.adjustment_brightness = 1.02
		env_ref.glow_intensity = 1.15
		env_ref.glow_strength = 1.25
		env_ref.glow_hdr_threshold = 0.38
		env_ref.fog_enabled = true
		env_ref.fog_mode = Environment.FOG_MODE_DEPTH
		env_ref.fog_light_color = Color.BLACK
		env_ref.fog_depth_begin = 48.0
		env_ref.fog_depth_end = 128.0
		sun_ref.light_energy = 0.35
		sun_ref.light_color = Palettes.RHYTHM["blue_pale"]
		burst.position = Vector3(0, 1.55, 2.3)
	else:
		cam.position = Vector3(-0.25, 1.62, 4.7)
		cam.rotation_degrees = Vector3(-7, 0, 0)
		cam.fov = 55
		sky_mat.sky_top_color = Palettes.RHYTHM["blue"]
		sky_mat.sky_horizon_color = Palettes.RHYTHM["peach"]
		sky_mat.ground_bottom_color = Palettes.RHYTHM["blue"]
		sky_mat.ground_horizon_color = Palettes.RHYTHM["peach"]
		env_ref.ambient_light_color = Palettes.RHYTHM["blue_pale"]
		env_ref.ambient_light_energy = 0.22
		env_ref.adjustment_saturation = 1.05
		env_ref.glow_intensity = 0.3
		env_ref.glow_hdr_threshold = 0.95
		env_ref.fog_enabled = false
		sun_ref.light_energy = 0.95
		sun_ref.light_color = Palettes.RHYTHM["cream"]
		burst.position = Vector3(LEADER_X, 1.5, 0.4)
	if avatar != null:
		avatar.visible = not fp  # 第一视角不用参考剪影，左下改真实动作预留区
	if ui.preview_panel != null:
		ui.preview_panel.visible = fp
	if ui.arrow_l != null:
		ui.arrow_l.visible = false  # v27 四方位圈即提示，左右大箭头退役
		ui.arrow_r.visible = false
		ui.arrow_l_label.visible = false
		ui.arrow_r_label.visible = false
	if ui.prompt_panel != null:
		ui.prompt_panel.add_theme_stylebox_override("panel",
			ui._panel_style(Color(Palettes.RHYTHM["void"], 0.88), 18, Palettes.RHYTHM["purple"], 3)
			if fp else ui._panel_style(Color(Palettes.RHYTHM["cream"], 0.97), 26,
				Palettes.RHYTHM["amber"], 5))
		ui.prompt_key.add_theme_color_override("font_color",
			Palettes.RHYTHM["blue_pale"] if fp else Palettes.RHYTHM["panel"])
	if ui.mode_label != null:
		ui.mode_label.text = "V 领舞儿童模式" if fp else "V 第一视角"
	ui.lane.visible = not fp and state in ["countin", "play"]
	ui.ring.visible = not fp and state in ["countin", "play"]
	if ui.prompt_panel != null:
		ui.prompt_panel.visible = not fp and state in ["countin", "play"]  # 第一视角无中央提示
	ui.ui_scale = 0.0
	ui._layout_ui()
	if state == "ready":
		ui.refresh_ready()

func _build_leader() -> void:
	avatar = Avatar.new()
	avatar.position = Vector3(LEADER_X, LEADER_Y, 0)
	avatar.rotation_degrees.y = 0.0  # 正面朝玩家，镜像示范
	add_child(avatar)
	avatar.outline_width = 0.018
	avatar.load_model("res://assets/characters/KayKit_Rogue.glb")
	avatar.scale = Vector3.ONE * 0.62
	avatar.sharpen_materials()

func _init_audio() -> void:
	for i in range(8):
		var pl := AudioStreamPlayer.new()
		pl.volume_db = -6.0
		add_child(pl)
		sfx_pool.append(pl)
	bgm_player = AudioStreamPlayer.new()
	bgm_player.volume_db = _vol_db(music_volume) - 4.0
	add_child(bgm_player)

func _vol_db(pct: int) -> float:
	return -40.0 if pct <= 0 else lerpf(-24.0, 0.0, float(pct) / 100.0)

func play_sfx_layered(layers: Array) -> void:
	for layer in layers:
		play_sfx(layer[0], float(layer[1]), float(layer[2]))

func play_sfx(name: String, pitch := 1.0, vol_db := -6.0) -> void:
	if sfx_pool.is_empty() or not SFX.has(name):
		return
	var pl: AudioStreamPlayer = sfx_pool[sfx_idx % sfx_pool.size()]
	sfx_idx += 1
	if not _sfx_cache.has(name):
		_sfx_cache[name] = load(SFX[name])
	pl.stream = _sfx_cache[name]
	pl.pitch_scale = pitch
	pl.volume_db = vol_db + _vol_db(sfx_volume)
	pl.play()

func _ensure_pools() -> void:
	if not fp_pools.is_empty():
		return
	for action in ACTIONS:
		var pool: Array = []
		for i in range(8):
			pool.append(_build_fp_note(action))
		fp_pools[action] = pool
	ui.ensure_lane_pool()

func _rebuild_songs() -> void:
	# 内置曲目 + user://custom_songs 自选歌曲包（tools/import_song.py 生成）
	songs = []
	for song in RhythmData.songs():
		songs.append(song)
	for entry in CustomSongsScript.scan():
		songs.append(entry)


func _on_import_selected(path: String) -> void:
	var result: Dictionary = CustomSongsScript.import_pack(path)
	if result.get("ok", false):
		_rebuild_songs()
		for i in range(songs.size()):
			if songs[i]["id"] == result["id"]:
				song_idx = i
				break
		import_msg = "导入成功，回车开始！"
		play_sfx("star", 1.3, -10.0)
	else:
		import_msg = String(result.get("message", "导入失败"))
	_build_chart()
	ui.refresh_ready()


func _build_chart() -> void:
	# 谱面生成纯函数在 logic/chart_generator.gd（种子确定性 + 感知约束校验），
	# 本层只接结果做呈现；validation 供验收/调试量化同动作与判定窗重叠。
	# 自选歌曲走歌曲包谱面（logic/custom_songs.gd），判定/计分不变。
	var chart: Dictionary
	if songs[song_idx].get("custom", false):
		chart = CustomSongsScript.build_chart(songs[song_idx],
			RhythmData.difficulties()[diff_idx]["id"])
	else:
		chart = ChartGeneratorScript.generate(
			songs[song_idx], RhythmData.difficulties()[diff_idx])
	sections = chart["sections"]
	beat_times = chart["beat_times"]
	notes = chart["notes"]
	song_dur = chart["song_dur"]
	chart_validation = chart["validation"]

func _enter_state(st: String) -> void:
	if not _sm.go(st):
		return
	state_t = 0.0
	_sync_router_session()
	ui.panel.visible = st in ["ready", "result"]
	ui.count_label.visible = st == "countin"
	ui.prompt_panel.visible = view_mode == "leader" and st in ["countin", "play"]
	ui.lane.visible = view_mode == "leader" and st in ["countin", "play"]
	ui.ring.visible = view_mode == "leader" and st in ["countin", "play"]
	ui.hud_bpm.visible = st in ["countin", "play"]
	if st == "ready":
		_build_chart()
		ui.refresh_ready()
		ui.set_prompt("选歌开始！",
			"←→ 选歌 · ↑↓ 选难度" if view_mode == "fp" else "跟着领舞一起动",
			Palettes.RHYTHM["panel"])
	elif st == "countin":
		ui.set_prompt("准备！", "《%s》· %s难度" % [songs[song_idx]["title"],
			RhythmData.difficulties()[diff_idx]["label"]], Palettes.RHYTHM["panel"])
		session.reset()
		_profile_recorded = false
		song_t = 0.0; last_beat = -1; last_section = -1; last_count = -1; _section_idx = 0; _beat_idx = -1; _hud_bpm_text = ""
		countin_t = 0.0
		leader_note_idx = -1
		demo_fired.clear()
		demo_played = 0
		_build_chart()
		if songs[song_idx].get("custom", false):
			bgm_player.stream = CustomSongsScript.load_audio_stream(
				songs[song_idx]["audio_path"])
		else:
			bgm_player.stream = load("res://assets/audio/rhythm_%s_%s.ogg" % [
				songs[song_idx]["id"], RhythmData.difficulties()[diff_idx]["id"]])
		ui.update_hud(score, combo)
	elif st == "play":
		if demo:
			# 演示从第一段副歌切入展示密集谱面（整首歌太长不全录）；
			# 自选歌曲无段落表，从全曲 35% 处第一个音符前 2 拍切入
			if songs[song_idx].get("custom", false):
				demo_seek = song_dur * 0.35
				for n in notes:
					if float(n["time"]) >= demo_seek:
						demo_seek = maxf(0.0, float(n["time"])
							- 120.0 / float(n["bpm"]))
						break
			else:
				demo_seek = float(sections[2]["start"]) - float(sections[2]["spb"]) * 2.0
			song_t = demo_seek
			session.mark_skip_before(demo_seek)
			bgm_player.play(demo_seek)
		else:
			bgm_player.play()
	elif st == "result":
		bgm_player.stop()
		var summary: Dictionary = session.result_summary()
		var stars: int = summary["stars"]
		_save_best(stars)
		if not demo and not _profile_recorded:
			_profile_recorded = true
			ProfileStore.record_session("rhythm", song_dur, float(summary["kcal"]))
		ui.panel_title.text = "太棒了！" if stars >= 2 else "完成啦！"
		ui.panel_body.text = "《%s》· %s难度\n%s\n分数  ★ %d\nPerfect %d · Good %d · Miss %d\n最高连击  x%d\n消耗约  %.1f 千卡\n\n最佳  ★ %d" % [
			songs[song_idx]["title"], RhythmData.difficulties()[diff_idx]["label"],
			"★".repeat(maxi(1, stars)), score, n_perfect, n_good, n_miss,
			max_combo, float(summary["kcal"]),
			int(_best_for(song_idx, diff_idx).get("score", 0))]
		ui.panel_hint.text = "回车再来一局 · V 切换模式 · Esc 选歌页"
		print("RHYTHM RESULT score=", score, " perfect=", n_perfect,
			" good=", n_good, " miss=", n_miss, " max_combo=", max_combo)
		play_sfx("milestone", 1.0, -6.0)
		burst.amount = int(24.0 * (0.4 + 0.6 * action_amp))
	burst.restart()
	if amp_from_camera:
		ui.show_popup("完美动作！" if action_amp >= 0.8 else ("不错，继续！" if action_amp >= 0.5 else "再深一点！"), UIStyle.feedback_color("perfect" if action_amp >= 0.8 else ("good" if action_amp >= 0.5 else "miss")))

func _section_at(time: float) -> Dictionary:
	if sections.is_empty():
		return {"name": "", "bpm": 90, "spb": 60.0 / 90.0, "start": 0.0}
	_section_idx = clampi(_section_idx, 0, sections.size() - 1)
	while _section_idx + 1 < sections.size() \
			and time >= float(sections[_section_idx + 1]["start"]):
		_section_idx += 1
	while _section_idx > 0 and time < float(sections[_section_idx]["start"]):
		_section_idx -= 1
	return sections[_section_idx]

func _current_bpm() -> int:
	return int(_section_at(song_t)["bpm"])

func _beat_phase() -> float:
	# 当前拍内相位 0..1（按所在段 BPM）
	var sec := _section_at(song_t)
	return fmod(song_t - float(sec["start"]), float(sec["spb"])) / float(sec["spb"])

func _next_note() -> Dictionary:
	return session.next_note()

var action_amp := 1.0
var amp_from_camera := false
var _profile_recorded := false

func _do_action(action: String, at_song_t := -1.0, amplitude := 1.0) -> void:
	action_amp = clampf(amplitude, 0.15, 1.0)
	amp_from_camera = at_song_t >= 0.0
	# 键盘与感知事件统一入口。错动作不消耗音符（儿童友好）。
	# 感知事件传 at_song_t=动作发生时刻的歌曲时间（延迟补偿），键盘 -1 用当前帧。
	# 判定在 RhythmSession，命中表现经 note_hit 信号处理。
	if state != "play" or paused_game:
		return
	var judge_t := song_t if at_song_t < 0.0 else at_song_t
	var result: Dictionary = session.judge(action, judge_t)
	if result["status"] == "wrong":
		var best_note: Dictionary = result["note"]
		if view_mode == "leader":
			var info: Dictionary = ACTIONS[best_note["action"]]
			ui.set_prompt(info["label"], "按 %s · 摄像头直接做" % info["key"], info["color"])
		ui.show_popup("看提示哦", Palettes.RHYTHM["coral"])
	# status none：窗口外动作只当热身，不判定；hit 由信号处理

func _on_note_hit(result: Dictionary) -> void:
	var action: String = result["action"]
	if result["perfect"]:
		ui.show_popup("Perfect 太棒了！", UIStyle.FEEDBACK_PERFECT)
		play_sfx_layered([["coin", 1.0 + combo * 0.02, -10.0],
			["star", 2.0 + combo * 0.02, -18.0]])  # Perfect 金币+高八度闪光
	else:
		ui.show_popup("Good 很好！", UIStyle.FEEDBACK_GOOD)
		play_sfx("success", 1.0, -10.0)
	if action in RhythmData.hand_actions():
		play_sfx("punch", 1.5, -12.0)
	elif PAD_X.has(action):
		play_sfx("punch", 0.9, -14.0)
	if result["combo_milestone"]:
		play_sfx_layered([["combo", 1.0, -8.0], ["milestone", 1.25, -14.0]])
		ui.show_popup("连击 x%d！" % combo, Palettes.RHYTHM["pink"])
	burst.color = _fp_color(action) if view_mode == "fp" else ACTIONS[action]["color"]
	if view_mode == "fp":
		burst.position = _fp_target(action) + Vector3(0, 0.15, 0.35)
		if fp_pad_mats.has(action):
			fp_pad_flash[action] = 1.0
			(fp_pad_mats[action] as ShaderMaterial).set_shader_parameter(
				"emission_energy", 3.4)
		if action in ["step_1", "step_2", "hand_lu", "hand_ld"]:
			ui.arrow_flash["left"] = 1.0
		elif action in ["step_3", "step_4", "hand_ru", "hand_rd"]:
			ui.arrow_flash["right"] = 1.0
		if fp_hand_mats.has(action):  # 目标圈命中闪光+扩散
			fp_hand_flash[action] = 1.0
			(fp_hand_mats[action] as ShaderMaterial).set_shader_parameter(
				"emission_energy", 3.6)
			var hring: Node3D = fp_hand_rings[action]
			hring.scale = Vector3.ONE * 0.98
			var htw := create_tween()
			htw.tween_property(hring, "scale", Vector3.ONE * 0.80, 0.30) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	burst.restart()
	ui.flash_ring(ACTIONS[action]["color"])
	ui.update_hud(score, combo)

func _on_note_missed(_note: Dictionary) -> void:
	ui.show_popup("没关系，继续！", UIStyle.FEEDBACK_MISS)
	ui.update_hud(score, combo)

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
	var on := 1 if state == "play" else 0
	if on != _router_session:
		_router_session = on
		input_router.set_session_active(on == 1)

func _on_perception_event(action_name: String, amplitude: float, t_event_game: float, _player_id: int) -> void:
	# 选歌/结算手势导航优先，不进音符判定
	if gesture != null and gesture.active:
		gesture.feed_event(action_name, _player_id)
		return
	if action_name == "PAUSE":  # 双手胸前打叉暂停（预留）
		if state == "play":
			_toggle_pause()
		return
	if EVENT_TO_ACTION.has(action_name):
		# 事件发生时刻的歌曲时间 = 当前歌曲时间 - 事件年龄（时钟已对齐）
		var age := clampf(Time.get_ticks_msec() / 1000.0 - t_event_game, 0.0, 0.6)
		_do_action(EVENT_TO_ACTION[action_name], song_t - age, amplitude)

func _on_gesture_nav(action: String) -> void:
	if state == "ready":
		match action:
			"left":
				song_idx = (song_idx + songs.size() - 1) % songs.size()
				_build_chart(); ui.refresh_ready(); play_sfx("star", 1.0, -12.0)
			"right":
				song_idx = (song_idx + 1) % songs.size()
				_build_chart(); ui.refresh_ready(); play_sfx("star", 1.15, -12.0)
			"confirm":
				_enter_state("countin")
			"back":
				get_tree().change_scene_to_file("res://home.tscn")
	elif state == "result":
		match action:
			"confirm":
				_enter_state("countin")
			"back":
				_enter_state("ready")

func _toggle_pause() -> void:
	paused_game = not paused_game
	ui.pause_label.visible = paused_game
	bgm_player.stream_paused = paused_game

func _unhandled_input(event: InputEvent) -> void:
	# 鼠标：菜单状态左键 = 回车、右键 = Esc；游戏进行中不参与判定
	if event is InputEventMouseButton and event.pressed and not ui.mouse_to_key(event, self):
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var kc: int = event.keycode
	if kc == KEY_V:
		view_mode = "leader" if view_mode == "fp" else "fp"
		_apply_view_mode()
		play_sfx("star", 1.1, -12.0)
		return
	if paused_game:
		if kc == KEY_ESCAPE or kc == KEY_ENTER or kc == KEY_KP_ENTER:
			_toggle_pause()
		elif kc == KEY_B:
			get_tree().change_scene_to_file("res://home.tscn")  # v31 Esc 回首页
		return
	match state:
		"ready":
			if kc in [KEY_LEFT, KEY_A]:
				song_idx = (song_idx + songs.size() - 1) % songs.size()
				_build_chart(); ui.refresh_ready(); play_sfx("star", 1.0, -12.0)
			elif kc in [KEY_RIGHT, KEY_D]:
				song_idx = (song_idx + 1) % songs.size()
				_build_chart(); ui.refresh_ready(); play_sfx("star", 1.15, -12.0)
			elif kc in [KEY_UP, KEY_W]:
				diff_idx = (diff_idx + RhythmData.difficulties().size() - 1) % RhythmData.difficulties().size()
				_build_chart(); ui.refresh_ready(); play_sfx("star", 0.9, -12.0)
			elif kc in [KEY_DOWN, KEY_S]:
				diff_idx = (diff_idx + 1) % RhythmData.difficulties().size()
				_build_chart(); ui.refresh_ready(); play_sfx("star", 1.05, -12.0)
			elif kc in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_enter_state("countin")
			elif kc == KEY_I:
				if OS.has_feature("web"):
					import_msg = "网页版暂不支持导入本地歌曲"
					ui.refresh_ready()
				else:
					ui.file_dialog.popup_centered_ratio(0.72)
			elif kc == KEY_ESCAPE:
				get_tree().change_scene_to_file("res://home.tscn")  # v31 Esc 回首页
		"result":
			if kc in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_enter_state("countin")
			elif kc == KEY_ESCAPE:
				_enter_state("ready")
		"play":
			if kc == KEY_ESCAPE:
				_toggle_pause()
				return
			var action := ""
			match kc:
				KEY_Q: action = "hand_lu"
				KEY_Z: action = "hand_ld"
				KEY_E: action = "hand_ru"
				KEY_C: action = "hand_rd"
				KEY_A, KEY_LEFT: action = "step_1"
				KEY_S, KEY_DOWN: action = "step_2"
				KEY_D: action = "step_3"
				KEY_F, KEY_RIGHT: action = "step_4"
			if action != "":
				_do_action(action)

func _process(delta: float) -> void:
	if gesture != null:
		gesture.set_active(state in ["ready", "result"] and not paused_game)
	_sync_router_session()
	_adaptive_tick()
	if perception != null:
		perception.mirror_active = view_mode == "fp"
	t += delta
	state_t += delta
	ui._layout_ui()
	ui.tick(delta)
	for f in floaters:
		var node: MeshInstance3D = f["node"]
		node.position.y = f["base_y"] + sin(t * 2.2 + f["phase"]) * 0.12
	if shot_path != "":
		shot_frames += 1
		if shot_frames >= shot_frame:
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.save_png(shot_path)
			print("SHOT saved ", shot_path)
			get_tree().quit()
			return
	if paused_game:
		# 暂停时不冻结左下动作预览：保持待机摆动（不播动作姿势）
		if view_mode == "fp":
			ui.update_preview()
		return
	if view_mode == "fp":
		var scroll_speed := 2.6
		if state == "play":
			scroll_speed = _current_bpm() / 60.0 * 5.2
		elif state == "countin":
			scroll_speed = 4.2
		var bob_phase := _beat_phase() if state == "play" else fmod(t * 1.5, 1.0)
		for ri in range(fp_rings.size()):
			var r: MeshInstance3D = fp_rings[ri]
			r.position.z += scroll_speed * delta
			if r.position.z > 7.0:
				r.position.z -= 132.0
			# 呼吸感：圆环随节拍相位+慢波轻微胀缩，越近越明显
			var breath := 1.0 + 0.018 * sin(t * 1.6 - r.position.z * 0.10) \
				+ 0.012 * sin(bob_phase * TAU)
			r.scale = Vector3(breath, breath, 1.0)
		for d in fp_dashes:
			d.position.z += scroll_speed * delta
			if d.position.z > 6.0:
				d.position.z -= 114.4
		cam.position.y = 2.62 + absf(sin(bob_phase * PI)) * 0.05 \
			+ sin(t * 0.9) * 0.03  # 镜头呼吸
		ui.update_fp_hud(delta)
	match state:
		"ready":
			_update_leader(delta, 90)
			if demo and custom_demo:
				if demo_stage == 0 and state_t > 2.4:
					demo_stage = 3
					_enter_state("countin")
			elif demo:
				if demo_stage == 0 and state_t > 1.0:
					demo_stage = 1
					song_idx = 1  # 演示切到星空漫步
					_build_chart(); ui.refresh_ready()
				elif demo_stage == 1 and state_t > 1.9:
					demo_stage = 2
					song_idx = 0
					diff_idx = 2  # 切回霓虹热身+困难
					_build_chart(); ui.refresh_ready()
				elif demo_stage == 2 and state_t > 2.8:
					demo_stage = 3
					_enter_state("countin")
		"countin":
			var spb := float(sections[0]["spb"])
			countin_t += delta
			var beat := int(countin_t / spb)
			if beat != last_count and beat < countin_beats:
				last_count = beat
				ui.count_label.text = str(countin_beats - beat)
				ui.count_label.pivot_offset = ui.count_label.size * 0.5
				ui.count_label.scale = Vector2.ONE * 1.5
				var tw := create_tween()
				tw.tween_property(ui.count_label, "scale", Vector2.ONE, 0.35) \
					.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				play_sfx("star", 0.9 + beat * 0.12, -12.0)
				_beat_pulse(beat)
			_update_leader(delta, int(sections[0]["bpm"]))
			_update_notes_ui()
			if countin_t >= spb * countin_beats:
				_enter_state("play")
		"play":
			song_t = _song_clock(delta)
			_update_play(delta)
		"result":
			_update_leader(delta, 90)
			if demo and state_t > 2.4:
				get_tree().quit()

func _song_clock(delta: float) -> float:
	# 歌曲时钟以音频播放位置为准（卡顿不永久偏移、与听到的节拍对齐），
	# delta 累加兜底（音频未起播/无声环境）。公式为 Godot 官方推荐的
	# 播放位置 + 距上次混音 - 输出延迟。
	if bgm_player != null and bgm_player.playing and not bgm_player.stream_paused:
		var audio_t := bgm_player.get_playback_position() \
			+ AudioServer.get_time_since_last_mix() \
			- AudioServer.get_output_latency()
		if audio_t > 0.0 and absf(audio_t - song_t) < 2.0:
			return maxf(audio_t, 0.0)
	return song_t + delta

func _update_play(delta: float) -> void:
	var sec_now := _section_at(song_t)
	var bpm := int(sec_now["bpm"])
	var bpm_text := "%s ♪%d BPM  %d:%02d/%d:%02d" % [sec_now["name"], bpm,
		int(song_t) / 60, int(song_t) % 60, int(song_dur) / 60, int(song_dur) % 60]
	if bpm_text != _hud_bpm_text:
		_hud_bpm_text = bpm_text
		ui.hud_bpm.text = bpm_text
	# 拍点脉冲：指针只向前推进（歌曲时间单调），不再每帧从头扫 240 拍
	while _beat_idx + 1 < beat_times.size() and song_t >= float(beat_times[_beat_idx + 1]):
		_beat_idx += 1
	var beat_idx := _beat_idx
	if beat_idx != last_beat and beat_idx >= 0:
		last_beat = beat_idx
		_beat_pulse(beat_idx)
	var sec_idx := _section_idx
	if sec_idx != last_section:
		ui.show_popup("%s！" % sec_now["name"], Palettes.RHYTHM["pink"])
		ui.flash_rect.color = Color(1, 1, 1, 0.30)
		var tw := create_tween()
		tw.tween_property(ui.flash_rect, "color:a", 0.0, 0.5)
		last_section = sec_idx
	# 领舞示范：提前 0.12s 起势做下一个音符动作
	var nn := _next_note()
	if not nn.is_empty():
		var idx := session.next_index()
		if idx != leader_note_idx and song_t >= float(nn["time"]) - 0.12:
			leader_note_idx = idx
			leader_action = nn["action"]
			leader_t = 0.0
			leader_dur = clampf(60.0 / float(nn["bpm"]) * 0.92, 0.42, 0.68)
		# 大提示提前 1 拍切换到下一个动作（仅领舞模式，第一视角无中央提示）
		var spb := 60.0 / float(nn["bpm"])
		if view_mode == "leader" and float(nn["time"]) - song_t <= spb:
			var info: Dictionary = ACTIONS[nn["action"]]
			if ui.prompt_label.text != info["label"]:
				ui.set_prompt(info["label"], "按 %s · 摄像头直接做" % info["key"], info["color"])
				ui.prompt_panel.pivot_offset = ui.prompt_panel.size * 0.5
				ui.prompt_panel.scale = Vector2.ONE * UIStyle.FEEDBACK_POP_SCALE
				var tw2 := create_tween()
				tw2.tween_property(ui.prompt_panel, "scale", Vector2.ONE, UIStyle.FEEDBACK_POP_TIME) \
					.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Miss 结算（规则层逐个结算，表现经 note_missed 信号）
	session.sweep_misses(song_t)
	# 演示自动输入：多数 Perfect、一个 Good、一个 Miss 展示反馈
	if demo:
		var rel := 0
		for i in range(notes.size()):
			if notes[i]["judged"] == "skip":
				continue
			if demo_fired.has(i) or notes[i]["judged"] != "":
				rel += 1
				continue
			if float(notes[i]["time"]) > song_t + 0.18:
				break  # 谱面按时间排序：首个未到期音符之后都不用扫（原每帧全表 225）
			if rel == 11:
				rel += 1
				continue  # 故意 Miss
			var off := 0.0
			if rel == 5 and i + 1 < notes.size() \
					and float(notes[i + 1]["time"]) - float(notes[i]["time"]) > 0.7:
				off = 0.18  # 故意 Good（间隔够大才延时，避免被下一音符抢判定）
			if song_t >= float(notes[i]["time"]) + off:
				demo_fired[i] = true
				demo_played += 1
				_do_action(notes[i]["action"])
			rel += 1
	_update_leader(delta, bpm)
	_update_notes_ui()
	if demo and (demo_played >= 24 or song_t >= demo_seek + 16.0):
		_enter_state("result")
	elif song_t >= song_dur + 0.8:
		_enter_state("result")

func _beat_pulse(beat: int) -> void:
	if view_mode == "fp":
		# 踏板/目标圈发光复位（隧道光环保持青/粉身份色，无中央判定圈）
		for key in fp_pad_mats:
			if float(fp_pad_flash.get(key, 0.0)) <= 0.0:
				(fp_pad_mats[key] as ShaderMaterial).set_shader_parameter(
					"emission_energy", 1.4)
		for key in fp_hand_mats:
			if float(fp_hand_flash.get(key, 0.0)) <= 0.0:
				(fp_hand_mats[key] as ShaderMaterial).set_shader_parameter(
					"emission_energy", 1.4)
		return
	# 节拍环脉冲 + 背景变色 + 边灯轮换
	arch.scale = Vector3.ONE * 1.07
	var tw := create_tween()
	tw.tween_property(arch, "scale", Vector3.ONE, 0.32)
	var hue := fmod(beat * 0.09, 1.0)
	arch_mat.albedo_color = Color.from_hsv(hue, 0.65, 1.0, 0.9)
	for i in range(backdrop_mats.size()):
		var m: ShaderMaterial = backdrop_mats[i]
		m.set_shader_parameter("albedo_color",
			Color.from_hsv(fmod(hue + i * 0.13, 1.0), 0.72, 0.92))
	for i in range(edge_light_mats.size()):
		var m2: ShaderMaterial = edge_light_mats[i]
		var c := Color.from_hsv(fmod(hue + i * 0.08, 1.0), 0.8, 1.0)
		m2.set_shader_parameter("albedo_color", c)
		m2.set_shader_parameter("emission_color", c)
	var sb := ui.ring.get_theme_stylebox("panel") as StyleBoxFlat
	sb.border_color = Color.from_hsv(hue, 0.6, 1.0)

func _update_notes_ui() -> void:
	if view_mode == "fp":
		for node in ui.lane_pool:
			(node as PanelContainer).visible = false
		var used := {}
		for action in fp_pools:
			used[action] = 0
			for node in fp_pools[action]:
				(node as Node3D).visible = false
		for ni in range(session.next_index(), notes.size()):
			var n: Dictionary = notes[ni]
			var dt: float = float(n["time"]) - song_t
			if dt > 2.0:
				break  # 最慢 90BPM 两拍=1.33s，2s 外的音符不必逐个算
			var lead := 60.0 / float(n["bpm"]) * 2.0  # 提前 2 拍从隧道深处飞来
			if state != "play" or dt > lead or dt < -0.35 or n["judged"] != "":
				continue
			var pool: Array = fp_pools[n["action"]]
			if int(used[n["action"]]) >= pool.size():
				continue
			var fp_node: Node3D = pool[int(used[n["action"]])]
			used[n["action"]] = int(used[n["action"]]) + 1
			fp_node.visible = true
			var k := clampf(dt / lead, 0.0, 1.0)
			var target := _fp_target(n["action"])
			fp_node.position = Vector3(target.x,
				target.y + (0.05 * sin(t * 6.0 + float(n["time"]) * 3.0)
					if not PAD_X.has(n["action"]) else 0.0),
				lerpf(target.z, -30.0, pow(k, 0.92)))
			# 脚印方块滑入时与底部大方块内框对齐（scale 1.0 时 1.08m 方块片）
			fp_node.scale = Vector3.ONE * lerpf(1.0, 0.80, k)
			if PAD_X.has(n["action"]) and dt <= 60.0 / float(n["bpm"]) * 0.5:
				(fp_pad_mats[n["action"]] as ShaderMaterial).set_shader_parameter(
					"emission_energy", 2.2)  # 方块预亮：马上踏这里
			fp_node.rotation = Vector3.ZERO
			if n["action"] in RhythmData.hand_actions():
				fp_node.rotation.z = t * 1.8  # 球轨道环自旋
				fp_node.rotation.y = sin(t * 3.0) * 0.30
		return
	for action in fp_pools:
		for node in fp_pools[action]:
			(node as Node3D).visible = false
	var vp := get_viewport().get_visible_rect().size
	var s := maxf(ui.ui_scale, 0.6)
	var lane_x := vp.x - 150.0 * s
	var ring_y := vp.y - 170.0 * s
	var top_y := 110.0 * s
	var lane_used := 0
	for node in ui.lane_pool:
		(node as PanelContainer).visible = false
	for ni in range(session.next_index(), notes.size()):
		var n: Dictionary = notes[ni]
		var dt: float = float(n["time"]) - song_t
		if dt > 2.0:
			break
		var spb := 60.0 / float(n["bpm"])
		var lead := spb * 2.0  # 提前 2 拍出现
		if state != "play" or dt > lead or dt < -0.35 or n["judged"] != "":
			continue
		if lane_used >= ui.lane_pool.size():
			break
		var node: PanelContainer = ui.lane_pool[lane_used]
		lane_used += 1
		var info: Dictionary = ACTIONS[n["action"]]
		(node.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = info["color"]
		(node.get_child(0) as Label).text = info["glyph"]
		node.visible = true
		var k := clampf(dt / lead, 0.0, 1.0)
		node.position = Vector2(lane_x - 42 * s, lerpf(ring_y, top_y, k) - 42 * s)
		node.scale = Vector2.ONE * lerpf(1.12, 0.82, k)
		node.modulate.a = clampf(1.0 - k * 0.35, 0.6, 1.0)
	# 判定圈显示下一个动作字
	var nn := _next_note()
	ui.ring_label.text = ACTIONS[nn["action"]]["glyph"] if not nn.is_empty() else "♪"

func _update_leader(delta: float, bpm: int) -> void:
	# 领舞：Idle 底 + 动作叠加；无动作时随节拍律动。左右为镜像示范。
	var phase := _beat_phase() if state == "play" else fmod(t * bpm / 60.0, 1.0)
	var bob := absf(sin(phase * PI)) * 0.055
	var x_off := 0.0
	var y_off := bob
	var yaw := 0.0
	var k := 0.0
	var action := ""
	if leader_action != "":
		leader_t += delta
		var u := clampf(leader_t / leader_dur, 0.0, 1.0)
		k = pow(sin(u * PI), 0.8)
		action = leader_action
		if leader_t >= leader_dur:
			leader_action = ""
			action = ""
	avatar.play_native("Idle", 0.15)
	avatar.advance_native(delta * (0.85 + bpm / 300.0))
	var down_l := Vector3(0.24, -1.0, 0.05)
	var down_r := Vector3(-0.24, -1.0, 0.05)
	var sway := sin(phase * TAU) * 0.16
	var arm_ul := Vector3(0.24, -1.0, sway)
	var arm_ur := Vector3(-0.24, -1.0, -sway)
	var arm_ll := Vector3(0.20, -0.75, 0.45)
	var arm_lr := Vector3(-0.20, -0.75, 0.45)
	match action:
		"hand_lu", "hand_ld":
			# 镜像：玩家左手伸左上/左下，领舞伸屏幕左侧的手（其右手，-X 侧）
			var up := action == "hand_lu"
			arm_ur = down_r.lerp(Vector3(-0.78, 0.88, 0.12) if up
				else Vector3(-0.92, -0.42, 0.25), k)
			arm_lr = Vector3(-0.70, 0.92, 0.15) if up else Vector3(-0.95, -0.30, 0.35)
		"hand_ru", "hand_rd":
			var up2 := action == "hand_ru"
			arm_ul = down_l.lerp(Vector3(0.78, 0.88, 0.12) if up2
				else Vector3(0.92, -0.42, 0.25), k)
			arm_ll = Vector3(0.70, 0.92, 0.15) if up2 else Vector3(0.95, -0.30, 0.35)
		"step_1", "step_2":
			# 镜像：玩家踏左侧方块，领舞向屏幕左侧踏（其右腿）
			x_off = (-0.52 if action == "step_1" else -0.28) * k
			arm_ul = down_l.lerp(Vector3(0.85, -0.35, 0.10), k)
			arm_ur = down_r.lerp(Vector3(-0.45, -0.85, 0.30), k)
			avatar.set_bone_direction("rightUpperLeg",
				Vector3(-0.12, -1.0, 0.0).lerp(Vector3(-0.58, -0.82, 0.08), k), "rightLowerLeg")
			avatar.set_bone_direction("rightLowerLeg",
				Vector3(-0.05, -1.0, 0.0).lerp(Vector3(-0.30, -1.0, -0.10), k), "rightFoot")
		"step_3", "step_4":
			x_off = (0.28 if action == "step_3" else 0.52) * k
			arm_ur = down_r.lerp(Vector3(-0.85, -0.35, 0.10), k)
			arm_ul = down_l.lerp(Vector3(0.45, -0.85, 0.30), k)
			avatar.set_bone_direction("leftUpperLeg",
				Vector3(0.12, -1.0, 0.0).lerp(Vector3(0.58, -0.82, 0.08), k), "leftLowerLeg")
			avatar.set_bone_direction("leftLowerLeg",
				Vector3(0.05, -1.0, 0.0).lerp(Vector3(0.30, -1.0, -0.10), k), "leftFoot")
	avatar.set_arm_directions(arm_ul, arm_ll, arm_ur, arm_lr)
	avatar.scale = Vector3.ONE * 0.62
	avatar.position = Vector3(LEADER_X + x_off, LEADER_Y + y_off, 0)
	avatar.rotation_degrees.y = rad_to_deg(yaw)
