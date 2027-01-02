extends Node3D
## 3D 跑酷小样：Avatar 背影 + 单跑道 + 六种障碍 + 自动演示
## 视图层拆分：场景生成/材质/障碍（基类，持有全部状态变量）
## 规则层（架构阶段2）：判定/计分/连击/生命/道具在 logic/run_session.gd
## 与 logic/judgement_system.gd 纯逻辑，本脚本只做表现并监听 session 信号。
const RunSessionScript := preload("res://logic/run_session.gd")
const JudgementSystemScript := preload("res://logic/judgement_system.gd")
var session := RunSessionScript.new()
var t := 0.0
var _cached_font: Font = null
var _cached_font_regular: Font = null
var play_seconds := 0.0
var _profile_recorded := false
var action_amp := 1.0
var amp_from_camera := false
var movers: Array = []
var _mover_wrap := PackedFloat32Array()  # 与 movers 平行缓存，热路径免 get_meta 哈希查找
var _mover_is_ob := PackedByteArray()
var rng := RandomNumberGenerator.new()  # 场景随机种子（阶段5）：--seed=N 复现路边景物
var obstacle_seed := 20261230  # 障碍序列种子（--seed 同步）：同种子同序列保证可过
var obstacle_seq: Array = []  # ObstacleGenerator 生成 [{kind,gap_m}]
var obstacle_cycle_m := 0.0  # 序列总长，障碍循环回收距离
var adaptive := AdaptiveQuality.new()  # 自适应画质监测
var _adaptive_last_ms := 0
var _batch_pending: Dictionary = {}  # material -> [{anchor,size,offset}]
var _batches: Array = []  # [{mm, anchors, bases, offsets}] 并行数组免热路径字典查找
var obstacles: Array = []
var star_spins: Array = []  # 金星旋转节点缓存（原每帧对 16 障碍 get_meta，缺失 meta 刷 ERROR）
var avatar: Avatar
var perception: PerceptionClient
var input_router  # InputRouter 实例（约定 API，动态调用兼容同事并行实现）
var _router_session := -1
var gesture: GestureNav
var cam: Camera3D
var sun: DirectionalLight3D
var env_ref: Environment = null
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
var _sm := StateMachine.runner()  # 枚举状态机+转换表（阶段4）
var state: String:
	get: return _sm.name()
	set(v): _sm.go(v)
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
# 角色数据见 data/runner_data.gd（阶段4）
const MODELS := RunnerData.MODELS
const MODEL_PATHS := RunnerData.MODEL_PATHS
const MODEL_NOTES := RunnerData.MODEL_NOTES
const MODEL_SCALES := RunnerData.MODEL_SCALES
const MODEL_OUTLINE := RunnerData.MODEL_OUTLINE
const MODEL_HIPS_SCALE := RunnerData.MODEL_HIPS_SCALE
const MODEL_NATIVE := RunnerData.MODEL_NATIVE
const MODEL_Y_OFFSET := RunnerData.MODEL_Y_OFFSET
const MODEL_ANKLE_Y := RunnerData.MODEL_ANKLE_Y
const Q_IDX := RunnerData.Q_IDX
const MODEL_ANIMS := RunnerData.MODEL_ANIMS
var sel2_idx := -1  # 双人 P2 角色，-1=自动取下一人物
const SFX := {"success": "res://assets/audio/success.ogg",
	"fail": "res://assets/audio/fail.ogg", "hit": "res://assets/audio/hit.ogg",
	"punch": "res://assets/audio/punch.ogg", "coin": "res://assets/audio/coin.ogg",
	"jump": "res://assets/audio/jump.ogg", "squat": "res://assets/audio/squat.ogg",
	"star": "res://assets/audio/star.ogg", "combo": "res://assets/audio/combo.ogg",
	"milestone": "res://assets/audio/milestone.ogg"}
var freeze_pose := ""
var freeze_z := -6.0
var freeze_frames := 0
var debug_arm := 999.0
var debug_elbow := 999.0
var debug_axis := 0
var debug_side := false
var debug_vec := Vector3(999,0,0)
const SPEED := RunnerData.SPEED
const KINDS := RunnerData.KINDS
const LABELS := RunnerData.LABELS
const BADGES := RunnerData.BADGES
const EVENTS := RunnerData.EVENTS
const KIND_COLORS := RunnerData.KIND_COLORS
## 全局色板（16 色）集中在 data/runner_data.gd（架构阶段5，单一来源）；
## 表现层只读不改，新增颜色先入板。
const PALETTE := RunnerData.PALETTE
# 程序化表面（tools/make_surface_textures.py 生成）：噪点 albedo + 法线 + 粗糙度
const SURFACES := {
	"grass": {"uv": Vector2(26, 34), "normal": 0.55, "spec": 0.06},
	"dirt": {"uv": Vector2(1.7, 2.2), "normal": 0.8, "spec": 0.10},
	"mud": {"uv": Vector2(2.2, 2.2), "normal": 0.9, "spec": 0.45},
	"water": {"uv": Vector2(2.4, 2.4), "normal": 0.65, "spec": 1.0},
	"slate": {"uv": Vector2(1.7, 2.2), "normal": 0.85, "spec": 0.5},
	"brick": {"uv": Vector2(2.2, 1.7), "normal": 0.7, "spec": 0.22}}
# Kenney 青绿 -> 奶油色系（按材质名校正），映射表集中在 data/runner_data.gd
const KENNEY_RECOLOR := RunnerData.KENNEY_RECOLOR
const TOON := preload("res://assets/shaders/toon.gdshader")
const TOON_ALPHA := preload("res://assets/shaders/toon_transparent.gdshader")
const TOON_CULLOFF := preload("res://assets/shaders/toon_culloff.gdshader")
const OUTLINE := preload("res://assets/shaders/outline.gdshader")
# 远景裁剪距离：雾终点 105m + 余量，超出后在雾里不可见
const VIEW_RANGE := 88.0  # 雾终点内裁剪：88m 外雾已 ~80%，省远景 draw call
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
# 双人分屏：MatchController 持有两份 RunnerView（左右 SubViewport 独立 World3D）
var split_view := false  # 分屏视图（MatchController 创建），单人 false
var player_id := 0
var peer: Node = null
var mode_2p := false
var record2p := false
var match_ctrl: MatchController = null  # 双人协调器（阶段3），单人 null
var _hidden_children: Array = []  # 双人开始时被隐藏的宿主节点，退出时按原状恢复
var two_p_layer: CanvasLayer:
	get: return match_ctrl.layer if match_ctrl else null
var two_p_players: Array:
	get: return match_ctrl.players if match_ctrl else []
var two_p_done: bool:
	get: return match_ctrl.done if match_ctrl else false
# 道具系统
const ITEM_NAMES := RunnerData.ITEM_NAMES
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
var cam_frame: PanelContainer  # 画面区：仅摄像头已连接时展开，未连接折叠成状态胶囊
var foot_blobs: Array = []
var ground_offset := 0.0
var ground_clamp := 0.12
var shadow_alpha_scale := 1.0  # 接触阴影强度系数（未来夜景 0.35）
var _strike_phase := 0
# 关卡主题：pastoral 田园 / future 未来赛道（科幻霓虹）。static 跨场景重载保留，
# 大厅按 T 切换后 reload_current_scene 重建；双人 split_view 实例共用同一选择。
var theme_choice: String:
	get: return GameSettings.theme_choice
	set(v): GameSettings.theme_choice = v
var theme := "pastoral"
# 开发慢速开关：默认关；大厅 F9 或命令行 --slow 开启，static 跨主题重载保留。
# 用 Engine.time_scale 统一缩放 delta，障碍/动画/粒子/UI 同步 0.5x，不改判定数值。
var dev_slow: bool:
	get: return GameSettings.dev_slow
	set(v): GameSettings.dev_slow = v
# 画质档（毛边修复）：高=MSAA4+FXAA+1.25x超采样 / 中=MSAA2+FXAA / 低=关AA+0.85x
# 默认中档（N100 核显 1080p 建议中档）；F10 切换，static 跨主题重载保留
var quality: int:
	get: return GameSettings.quality
	set(v): GameSettings.quality = v
const QUALITY_NAMES := ["低", "中", "高"]
# 设置/暂停/新手引导（v20）：设置跨主题重载与双人实例共享，存 user://settings.json
var music_volume: int:
	get: return GameSettings.music_volume
	set(v): GameSettings.music_volume = v
var sfx_volume: int:
	get: return GameSettings.sfx_volume
	set(v): GameSettings.sfx_volume = v
var tutorial_done: bool:
	get: return GameSettings.tutorial_done
	set(v): GameSettings.tutorial_done = v
var settings_reopen: bool:
	get: return GameSettings.settings_reopen
	set(v): GameSettings.settings_reopen = v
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
const TUTORIAL_KINDS := RunnerData.TUTORIAL_KINDS
const TUTORIAL_KEYS := RunnerData.TUTORIAL_KEYS
const TUTORIAL_TIPS := RunnerData.TUTORIAL_TIPS
var tutorial_idx := 0
var tutorial_wait := 0.0
var tutorial_msg := ""
var tutorial_panel: PanelContainer
var tutorial_body: Label
var record_v20 := false
var v20_stage := 0
# 游戏选择（v22）：大厅 G 切换跑酷/律动跟练，static 跨场景保留选择
var game_choice: String:
	get: return GameSettings.game_choice
	set(v): GameSettings.game_choice = v
var record_v22 := false
var v22_stage := 0
var v20_t := 0.0
var v20_last_ms := 0

func _apply_quality() -> void:
	if split_view:
		return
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
	_apply_shadow_quality()

func _apply_shadow_quality() -> void:
	# 阴影档位：高=4 级联/60m、中=2 级联/45m、低=2 级联/35m
	if sun == null:
		return
	match adaptive.effective:
		2:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_max_distance = 60.0
		1:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_max_distance = 45.0
		0:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_max_distance = 35.0
	RenderingServer.directional_shadow_atlas_set_size(4096 if adaptive.effective >= 2 else 2048, false)
	# 六技柔和阴影：blur 随档位，法线偏移加大防法线贴图地面痤疮
	sun.shadow_blur = [0.8, 1.3, 1.8][adaptive.effective]
	sun.shadow_bias = 0.18
	sun.shadow_normal_bias = 0.9
	# 低画质档：关阴影贴图（保留 toon 轮廓/颜色与自发光语义），并关辉光
	sun.shadow_enabled = (not record2p) and adaptive.effective > 0
	if env_ref != null:
		env_ref.glow_enabled = (not split_view) and adaptive.effective > 0

func _is_future() -> bool:
	return theme == "future"

func _kind_color(kind: String) -> Color:
	# 未来主题的泥坑是品红能量坑：与蓝色水洼/蓝色能量墙拉开，语义仍是「跳」
	if _is_future() and kind == "mudpit":
		return RunnerData.PALETTE["punch_purple"]
	return KIND_COLORS[kind]

func _shadow_tint_for(c: Color) -> Color:
	# 阴影色随材质类别走：绿叶偏青蓝、暖色物体暖阴影、冷色/灰保持蓝紫
	if c.g > c.r and c.g >= c.b:
		return RunnerData.PALETTE["sky"]
	if c.r > c.b + 0.08:
		return RunnerData.PALETTE["dirt"]
	return RunnerData.PALETTE["punch_purple"]

func mat(c: Color, outline := 0.0, emission := Color(0, 0, 0), tex: Texture2D = null, alpha_cutoff := 0.0, surface := "") -> ShaderMaterial:
	# toon 色阶材质（带缓存，路段/道具共用）；outline>0 时加反转外壳描边
	# alpha_cutoff>0 为叶卡 alpha 镂空（双面渲染，不描边否则变实心团）
	# 缓存跨实例共享（双人两个 split_view 实例省一半材质/shader variant），
	# key 带 split_view 标志：分屏实例不建描边 next_pass，不能共用主实例的材质
	var key := "%s|%.3f|%s|%s|%.2f|%s|%s" % [c, outline, emission,
		tex.resource_path if tex else "", alpha_cutoff, "e" if split_view else "m", surface]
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
	if outline > 0.0 and not split_view:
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
					c = RunnerData.PALETTE["cream"]  # colormap/树皮/叶贴图暖色校正
				var nm := sm.resource_name
				var is_leaf: bool = nm.begins_with("Leaves") or nm.begins_with("Flowers") or nm == "Grass"
				var tex: Texture2D = sm.albedo_texture
				if nm == "Leaves_TwistedTree":
					tex = preload("res://assets/quaternius/leaves_green.png")  # 原贴图是红秋叶
				if is_leaf:
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.set_surface_override_material(i, mat(c,
					0.0 if is_leaf else outline, Color(0, 0, 0), tex,
					0.42 if is_leaf else 0.0))
		mi.visibility_range_end = VIEW_RANGE
		mi.visibility_range_end_margin = 12.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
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
	if outline > 0.0 and not split_view:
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
	if outline > 0.0 and not split_view:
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
	if outline > 0.0 and not split_view:
		mi.material_override = mat(c, 0.0, Color(0, 0, 0), null, 0.0, surface)
		mi.add_child(_outline_shell(s, outline))
	else:
		mi.material_override = mat(c, outline, Color(0, 0, 0), null, 0.0, surface)
	mi.position = pos
	parent.add_child(mi)
	return mi

func _ready() -> void:
	rng.seed = 20261230  # 默认固定种子，--seed 覆盖（解析在下方参数循环，场景构建在其后）
	# 规则层信号 -> 表现反馈（飘字/粒子/音效/震屏），规则不反向依赖表现
	session.milestone_reached.connect(Callable(self, "_on_milestone_reached"))
	session.obstacle_resolved.connect(Callable(self, "_on_obstacle_resolved"))
	session.item_granted.connect(Callable(self, "_on_item_granted"))
	session.item_used.connect(Callable(self, "_on_item_used"))
	call("_load_settings")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pose="):
			freeze_pose = arg.trim_prefix("--pose=")
		elif arg.begins_with("--freeze-z="):
			freeze_z = float(arg.trim_prefix("--freeze-z="))
		elif arg.begins_with("--arm="):
			debug_arm = float(arg.trim_prefix("--arm="))
		elif arg.begins_with("--elbow="):
			debug_elbow = float(arg.trim_prefix("--elbow="))
		elif arg.begins_with("--axis="):
			debug_axis = clampi(int(arg.trim_prefix("--axis=")), 0, 2)
		elif arg.begins_with("--vec="):
			var parts = arg.trim_prefix("--vec=").split(",")
			if parts.size() == 3:
				debug_vec = Vector3(float(parts[0]), float(parts[1]), float(parts[2]))
		elif arg == "--sidecam":
			debug_side = true
		elif arg.begins_with("--model="):
			if not split_view:  # 分屏实例角色由协调器指定，勿被命令行覆盖
				sel_idx = clamp(int(arg.trim_prefix("--model=")), 0, MODELS.size() - 1)
		elif arg.begins_with("--model2="):
			if not split_view:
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
		elif arg.begins_with("--seed="):
			rng.seed = int(arg.trim_prefix("--seed="))
			obstacle_seed = rng.seed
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
		elif arg == "--open-settings":
			settings_reopen = true  # 仅截图/调试：直接打开设置面板
		elif arg == "--record-v20":
			demo = true
			record_v20 = true
		elif arg == "--rhythm" and not split_view:
			game_choice = "rhythm"
			get_tree().change_scene_to_file.call_deferred("res://rhythm.tscn")
			return
		elif arg in ["--record-v22", "--record-v23", "--record-v24", "--record-v25", "--record-v26", "--record-v27"] and not split_view:
			demo = true  # 绕过首次引导；流程由 _v22_tick 驱动
			record_v22 = true
		elif arg.begins_with("--shot="):
			shot_path = arg.trim_prefix("--shot=")
		elif arg.begins_with("--shot-frame="):
			shot_frame = int(arg.trim_prefix("--shot-frame="))
		elif arg == "--perf":
			perf_log = true
	call("_apply_dev_slow")
	adaptive.reset(quality)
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
		sm.sky_top_color = RunnerData.PALETTE["slate"]
		sm.sky_horizon_color = RunnerData.PALETTE["slate"]
		sm.ground_bottom_color = RunnerData.PALETTE["slate"]
		sm.ground_horizon_color = RunnerData.PALETTE["slate"]
	else:
		sm.sky_top_color = PALETTE["sky"]
		sm.sky_horizon_color = PALETTE["horizon"]
		sm.ground_bottom_color = RunnerData.PALETTE["grass"]
		sm.ground_horizon_color = PALETTE["horizon"]
	sm.sun_angle_max = 30.0
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = RunnerData.PALETTE["sky"] if future else RunnerData.PALETTE["horizon"]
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
	env.fog_light_color = RunnerData.PALETTE["slate"] if future else PALETTE["horizon"]
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.15
	env.fog_density = 0.0
	env.fog_depth_begin = 42.0
	env.fog_depth_end = 92.0
	env.fog_depth_curve = 1.0
	env.fog_aerial_perspective = 0.35
	env.fog_sky_affect = 0.35
	# 受限版辉光：阈值压高，只有金星等自发光物体发光；低画质档关闭（保留轮廓与颜色）
	env.glow_enabled = (not split_view) and adaptive.effective > 0
	env.glow_intensity = 0.28
	env.glow_strength = 1.1
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 0.85 if future else 1.05  # 未来赛道辉光更强：能量墙/霓虹线发光
	env_ref = env
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -32, 0)
	sun.shadow_enabled = not record2p  # 录制软件渲染关阴影贴图，实机开
	sun.light_energy = 0.72 if future else 0.90
	sun.light_color = RunnerData.PALETTE["horizon"] if future else RunnerData.PALETTE["cream"]
	sun.shadow_opacity = 0.70  # 柔和阴影：不压死黑，保留地面纹理
	sun.shadow_bias = 0.3
	sun.shadow_normal_bias = 0.6
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 45.0 if split_view else 60.0
	sun.directional_shadow_split_1 = 0.08
	sun.directional_shadow_split_2 = 0.2
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	_apply_shadow_quality()
	cam = Camera3D.new()
	cam.position = _cam_play_pos()
	cam.rotation_degrees = Vector3(_cam_play_pitch(), 0, 0)
	cam.fov = 62 if split_view else 58
	# 近裁剪从默认 0.05 提到 0.2（相机离最近物体 2.7m 以上），24 位深度精度提升 4 倍；
	# 远裁剪收到 260m：场景最远道具 ~165m，深度精度再提一档，远处路缘/虚线不再 z-fighting
	cam.near = 0.2
	cam.far = 260.0
	add_child(cam)
	# --- 草地与土路分段 ---
	box(self, Vector3(140, 0.1, 180), Vector3(0, -0.08, -70),
		RunnerData.PALETTE["slate"] if future else PALETTE["grass"], 0.0,
		"slate" if future else "grass")
	for i in range(30 if split_view else 42):
		var seg := Node3D.new()
		seg.position.z = 6.0 - i * 4.0
		add_child(seg)
		if future:
			_batch_box(seg, Vector3(3.4, 0.09, 4.0), Vector3(0, -0.045, 0),  # 路面顶 y=0，与鞋底基准一致
				mat(PALETTE["slate"] if i % 2 == 0 else RunnerData.PALETTE["slate"], 0.0, Color(0,0,0), null, 0.0, "slate"))
			_batch_box(seg, Vector3(0.16, 0.1, 4.0), Vector3(-1.62, -0.05, 0), mat(RunnerData.PALETTE["star_gold"]))
			_batch_box(seg, Vector3(0.16, 0.1, 4.0), Vector3(1.62, -0.05, 0), mat(RunnerData.PALETTE["star_gold"]))
			var gm := mat(RunnerData.PALETTE["knee_blue"], 0.0, RunnerData.PALETTE["knee_blue"])
			_batch_box(seg, Vector3(0.07, 0.11, 4.0), Vector3(-1.86, -0.055, 0), gm)
			_batch_box(seg, Vector3(0.07, 0.11, 4.0), Vector3(1.86, -0.055, 0), gm)
			if i % 2 == 0:
				_batch_box(seg, Vector3(0.14, 0.1, 1.6), Vector3(0, -0.04, 0), mat(RunnerData.PALETTE["horizon"]))
		else:
			_batch_box(seg, Vector3(3.4, 0.09, 4.0), Vector3(0, -0.045, 0),  # 路面顶 y=0，与鞋底基准一致
				mat(PALETTE["dirt"] if i % 2 == 0 else PALETTE["dirt_dark"], 0.0, Color(0,0,0), null, 0.0, "dirt"))
			_batch_box(seg, Vector3(0.18, 0.1, 4.0), Vector3(-1.78, -0.05, 0),
				mat(PALETTE["cream"], 0.0, Color(0,0,0), null, 0.0, "dirt"))
			_batch_box(seg, Vector3(0.18, 0.1, 4.0), Vector3(1.78, -0.05, 0),
				mat(PALETTE["cream"], 0.0, Color(0,0,0), null, 0.0, "dirt"))
			if i % 2 == 0:
				_batch_box(seg, Vector3(0.16, 0.1, 1.6), Vector3(0, -0.04, 0), mat(RunnerData.PALETTE["cream"]))
		movers.append(seg)
	if split_view:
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
	for i in range(0 if future else (18 if split_view else 30)):
		for side in [-1, 1]:
			var tr := Node3D.new()
			var kind := (i + (0 if side < 0 else 2)) % 5
			var x: float = side * rng.randf_range(3.1, 5.2)
			if kind == 3:
				x = side * rng.randf_range(7.5, 10.5)
			tr.position = Vector3(x, 0, 4.0 - i * 5.6 - rng.randf_range(0, 2.5))
			add_child(tr)
			var put := func(name: String, sc: float, off := Vector3.ZERO, ry := 0.0) -> void:
				var inst: Node3D = prop_scenes[name].instantiate()
				inst.scale = Vector3.ONE * sc
				inst.position = off
				inst.rotation_degrees.y = ry
				_stylize(inst)
				if name in ["grass", "flower", "mushroom"]:
					# 小装饰不投阴影：阴影通道占 draw 33%/图元 40%（帧剖析），
					# 草花蘑菇的影子在地面纹理上不可见
					var stack: Array = [inst]
					while not stack.is_empty():
						var n: Node = stack.pop_back()
						if n is MeshInstance3D:
							(n as MeshInstance3D).cast_shadow = \
								GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						for ch in n.get_children():
							stack.append(ch)
				tr.add_child(inst)
			match kind:
				0:  # 阔叶树：原生高 7-9.4m，缩放至约 3.6-4.4m
					put.call(["tree1", "tree2", "tree3", "tree4"][i % 4],
						rng.randf_range(0.44, 0.54), Vector3.ZERO, rng.randf_range(0, 360))
					put.call("grass", 0.55, Vector3(-side * 1.1, 0, 0.8))
				1:  # 松树
					put.call("pine1" if i % 2 == 0 else "pine2",
						rng.randf_range(0.46, 0.56), Vector3.ZERO, rng.randf_range(0, 360))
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
						rng.randf_range(0.62, 0.85), Vector3.ZERO, rng.randf_range(0, 360))
					put.call("bush", 1.0, Vector3(1.1, 0, 0.5))
					put.call("grass", 0.55, Vector3(-0.9, 0, 0.7))
			movers.append(tr)
	# --- 远山与云 / 未来：城市剪影 + 星空 ---
	if future:
		_build_city_skyline()
	if not future:
		_build_hills_clouds()  # v29：三层剪影山 + 扁底云（替圆锥山/球云）
	_finalize_batches()  # 路面/绿化带/立柱合批（阶段5）
	# --- 障碍：种子序列生成（间距按动作切换时间保证可过，循环校验） ---
	obstacle_seq = ObstacleGenerator.generate(obstacle_seed, 16, SPEED)
	obstacle_cycle_m = float(ObstacleGenerator.validate(obstacle_seq, SPEED)["total_m"])
	var ob_z := -26.0
	for i in range(obstacle_seq.size()):
		if i > 0:
			ob_z -= float(obstacle_seq[i]["gap_m"])
		_spawn_obstacle(obstacle_seq[i]["kind"], ob_z)
		obstacles[obstacles.size() - 1].set_meta("wrap", obstacle_cycle_m)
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
	fill.light_color = RunnerData.PALETTE["horizon"] if future else RunnerData.PALETTE["cream"]  # 人物 rim/补光适配夜景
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
	grad.set_color(0, RunnerData.PALETTE["slate"])  # alpha 走材质 albedo_color，避免每帧改渐变纹理重传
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
	blob.position = Vector3(0, 0.015, 2.4)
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
	player_ring.position = Vector3(0, 0.025, 2.4)
	add_child(player_ring)
	# 双脚 AO 暗斑：跟随脚掌投影，脚越低越实——扎地感主要来源
	for fi in range(2):
		var fb := MeshInstance3D.new()
		var fpm := PlaneMesh.new()
		fpm.size = Vector2(0.42, 0.55)
		fb.mesh = fpm
		fb.material_override = bm.duplicate()
		fb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fb.position = Vector3(-0.18 + fi * 0.36, 0.02, 2.4)
		add_child(fb)
		foot_blobs.append(fb)
	glide_board = box(self, Vector3(0.85, 0.08, 1.75), Vector3(0, 0.04, 2.4),
		RunnerData.PALETTE["neon"], 0.02)
	glide_board.visible = false
	call("_build_dust")
	call("_build_ambient_particles")
	call("_build_hud")
	call("_init_audio")
	_load_best()
	call("_build_flow_ui")
	call("_build_settings_pause_ui")
	# 感知事件路由：摄像头事件与键盘走同一判定入口；Web 无 UDP 不绑，
	# 双人 split_view 实例不绑（主实例统一收，路由给 P1，避免多实例抢端口）
	if not split_view and not OS.has_feature("web"):
		perception = PerceptionClient.new()
		add_child(perception)
		perception.attach(avatar)  # 阶段0：骨骼流镜像（此前只收事件不驱动 Avatar）
		call("_bind_input_router")  # 定义在 runner3d.gd（子类），同 _enter_state 的 call 模式
		var glayer := CanvasLayer.new()
		glayer.layer = 40
		add_child(glayer)
		gesture = GestureNav.new()
		glayer.add_child(gesture)
		gesture.setup(perception)
		gesture.nav.connect(Callable(self, "_on_gesture_nav"))
	if split_view:
		call("_enter_state", "countdown")
		state_t = 2.65  # 分屏倒计时缩短：约 1 秒
		return
	call("_enter_state", "lobby")
	if settings_reopen:
		settings_reopen = false
		call("_open_settings", "lobby")
	elif record_v20:
		demo = false  # 演示由 _v20_tick 驱动，避免 demo 自动流程抢状态
		v20_last_ms = Time.get_ticks_msec()
		call("_open_settings", "lobby")
	elif not tutorial_done and not demo:
		call("_enter_state", "tutorial")  # 首次进入先教学，练完进选人
	if record2p:
		call("_start_two_player")
	elif demo_countdown:
		call("_enter_state", "countdown")
		state_t = 0.0
		t = 0.0
	elif record:
		call("_enter_state", "countdown")
		state_t = 3.55
		t = 0.0
	if fxshot:
		call("_enter_state", "countdown")
		call("_enter_state", "play")
		t = 0.0

func _cam_play_pos() -> Vector3:
	# 分屏半宽画面：镜头拉远 + FOV 加大，保证障碍与人物完整入画
	# 脚贴地修复：旧机位 (2.45,5.15) 人物 z=2.4 时脚底投影贴画面底边，
	# 前方路面遮住小腿以下（"脚在地面下面"）；后移上抬让脚底落在画面约 85% 高
	return Vector3(0, 2.75, 6.5) if split_view else Vector3(0, 2.60, 6.10)

func _cam_play_pitch() -> float:
	return -15.0

func _player_accent() -> Color:
	# P1 柔和蓝 / P2 柔和橙，与奶油色场景协调
	return RunnerData.PALETTE["sky"] if player_id == 0 else RunnerData.PALETTE["jump_orange"]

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
		RunnerData.PALETTE["cream"])
	box(self, Vector3(0.09, 0.09, 140), Vector3(inner * 2.42, 0.72, -62),
		RunnerData.PALETTE["dirt_dark"])
	box(self, Vector3(0.09, 0.09, 140), Vector3(inner * 2.42, 0.46, -62),
		RunnerData.PALETTE["dirt"])
	for i in range(33):
		var seg := Node3D.new()
		seg.position.z = 4.0 - i * 4.0
		seg.set_meta("wrap", 132.0)
		add_child(seg)
		_batch_box(seg, Vector3(0.62, 0.52, 3.92), Vector3(inner * 2.42, 0.27, 0),
			mat(RunnerData.PALETTE["grass"] if i % 2 == 0 else RunnerData.PALETTE["grass"]))
		_batch_box(seg, Vector3(0.5, 0.14, 3.92), Vector3(inner * 2.42, 0.58, 0),
			mat(RunnerData.PALETTE["grass"] if i % 2 == 0 else RunnerData.PALETTE["dirt_dark"]))
		if i % 4 == 0:
			# 彩旗杆：玩家区分色与奶油色交替
			_batch_box(seg, Vector3(0.07, 1.05, 0.07), Vector3(inner * 2.42, 0.85, 0),
				mat(RunnerData.PALETTE["cream"]))
			_batch_box(seg, Vector3(0.44, 0.27, 0.04),
				Vector3(inner * 2.42 - inner * 0.25, 1.22, 0),
				mat(accent if (i / 4) % 2 == 0 else RunnerData.PALETTE["cream"]))
		movers.append(seg)
	# 外侧路缘与木栏：双人时外缘此前是空草地，跑道只有内侧有边界（RULES §11 两侧护栏）
	var outer := -inner
	box(self, Vector3(0.3, 0.13, 140), Vector3(outer * 2.06, 0.02, -62),
		RunnerData.PALETTE["cream"])
	box(self, Vector3(0.09, 0.09, 140), Vector3(outer * 2.42, 0.72, -62),
		RunnerData.PALETTE["dirt_dark"])
	box(self, Vector3(0.09, 0.09, 140), Vector3(outer * 2.42, 0.46, -62),
		RunnerData.PALETTE["dirt"])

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
			RunnerData.PALETTE["knee_blue"])
		rail.material_override = mat(RunnerData.PALETTE["knee_blue"], 0.0, RunnerData.PALETTE["knee_blue"])
	# 能量墙立柱（分段感，概念图里的竖框）
	for i in range(16):
		var seg := Node3D.new()
		seg.position.z = 4.0 - i * 8.0
		seg.set_meta("wrap", 128.0)
		add_child(seg)
		_batch_box(seg, Vector3(0.09, 2.7, 0.09), Vector3(x, 1.45, 0),
			mat(RunnerData.PALETTE["horizon"], 0.0, RunnerData.PALETTE["knee_blue"]))
		movers.append(seg)

func _build_guardrail_side(side: float) -> void:
	# 发光护栏：双层横杆（上蓝光下黄）+ 立柱，沿赛道滚动
	for yy in [0.95, 0.55]:
		var rail := box(self, Vector3(0.08, 0.08, 128), Vector3(side * 2.35, yy, -68),
			RunnerData.PALETTE["knee_blue"] if yy > 0.7 else RunnerData.PALETTE["star_gold"])
		if yy > 0.7:
			rail.material_override = mat(RunnerData.PALETTE["knee_blue"], 0.0, RunnerData.PALETTE["knee_blue"])
	for i in range(24):
		var seg := Node3D.new()
		seg.position.z = 4.0 - i * 5.6
		seg.set_meta("wrap", 134.4)
		add_child(seg)
		_batch_box(seg, Vector3(0.09, 1.0, 0.09), Vector3(side * 2.35, 0.5, 0),
			mat(RunnerData.PALETTE["horizon"]))
		movers.append(seg)

func _build_guardrails() -> void:
	_build_guardrail_side(-1.0)
	_build_guardrail_side(1.0)

func _build_future_props() -> void:
	# 未来赛道路边：发光灯柱 / 全息广告牌 / 悬浮光环，替代树木房子
	for i in range(16 if split_view else 24):
		for side in [-1, 1]:
			var tr := Node3D.new()
			tr.position = Vector3(side * rng.randf_range(3.4, 4.6), 0,
				4.0 - i * 6.4 - rng.randf_range(0, 2.0))
			add_child(tr)
			match (i + (0 if side < 0 else 1)) % 3:
				0:  # 灯柱：灰柱 + 蓝光头
					box(tr, Vector3(0.16, 3.4, 0.16), Vector3(0, 1.7, 0),
						RunnerData.PALETTE["sky"])
					var head := box(tr, Vector3(0.5, 0.14, 0.24),
						Vector3(-side * 0.3, 3.45, 0), RunnerData.PALETTE["neon"])
					head.material_override = mat(RunnerData.PALETTE["neon"], 0.0,
						RunnerData.PALETTE["knee_blue"])
				1:  # 全息广告牌：能量墙材质小片
					box(tr, Vector3(0.12, 1.1, 0.12), Vector3(0, 0.55, 0),
						RunnerData.PALETTE["dirt_dark"])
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
					ring.material_override = mat(RunnerData.PALETTE["neon"], 0.0,
						RunnerData.PALETTE["knee_blue"])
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
		var bx := -78.0 + i * 6.4 + rng.randf_range(-1.5, 1.5)
		if abs(bx) < 9.0:
			continue
		var bh := rng.randf_range(7.0, 22.0)
		var bw := rng.randf_range(3.6, 5.6)
		var bz := rng.randf_range(-112, -96)
		bodies.append(Transform3D(Basis.from_scale(Vector3(bw, bh, 4.0)),
			Vector3(bx, bh * 0.5 - 0.5, bz)))
		for w in range(6):
			# 窗格贴在所属楼体的前表面（bz + 2.05），不再固定 -93.5 浮在楼前
			wins.append(Transform3D(Basis.IDENTITY,
				Vector3(bx + rng.randf_range(-bw * 0.35, bw * 0.35), rng.randf_range(1.5, bh - 1.0),
					bz + 2.05)))
	_add_multimesh(_unit_box(), bodies, mat(RunnerData.PALETTE["slate"]))
	var win_mesh := BoxMesh.new()
	win_mesh.size = Vector3(0.34, 0.34, 0.1)
	_add_multimesh(win_mesh, wins, mat(RunnerData.PALETTE["horizon"], 0.0, RunnerData.PALETTE["knee_blue"]))
	var stars: Array = []
	for i in range(90):  # 星空
		var sr := rng.randf_range(0.06, 0.16)
		stars.append(Transform3D(Basis.from_scale(Vector3.ONE * sr),
			Vector3(rng.randf_range(-85, 85), rng.randf_range(16, 46), rng.randf_range(-115, -95))))
	var star_mesh := SphereMesh.new()
	star_mesh.radius = 1.0
	star_mesh.height = 2.0
	star_mesh.radial_segments = 8
	star_mesh.rings = 4
	_add_multimesh(star_mesh, stars, mat(RunnerData.PALETTE["horizon"], 0.0, RunnerData.PALETTE["horizon"]))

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
# --- 合批（阶段5）：重复盒体（路面段/绿化带/立柱）按材质合并 MultiMesh ---
func _batch_box(anchor_node: Node3D, size: Vector3, offset: Vector3, material: Material) -> void:
	if not _batch_pending.has(material):
		_batch_pending[material] = []
	_batch_pending[material].append({"anchor": anchor_node, "basis": Basis.from_scale(size), "offset": offset})

func _finalize_batches() -> void:
	for material in _batch_pending:
		var items: Array = _batch_pending[material]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _unit_box()
		mm.instance_count = items.size()
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = material
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		var anchors: Array = []
		var bases: Array = []
		var offsets: Array = []
		for it in items:
			anchors.append(it["anchor"])
			bases.append(it["basis"])
			offsets.append(it["offset"])
		_batches.append({"mm": mm, "anchors": anchors, "bases": bases, "offsets": offsets})
	_batch_pending.clear()
	_update_batches()

func _update_batches() -> void:
	for b in _batches:
		var mm: MultiMesh = b["mm"]
		var anchors: Array = b["anchors"]
		var bases: Array = b["bases"]
		var offsets: Array = b["offsets"]
		for i in range(anchors.size()):
			mm.set_instance_transform(i,
				Transform3D(bases[i], (anchors[i] as Node3D).position + offsets[i]))

func _house_detail(parent: Node3D, bname: String, brot: float) -> void:
	# Kenney 房子（1.2k-1.7k 面）加细节：烟囱/窗框暖光窗/门/屋檐，与房子同缩放同朝向
	var d := Node3D.new()
	d.scale = Vector3.ONE * 3.0
	d.rotation_degrees.y = brot
	parent.add_child(d)
	var roof_y: float = {"building-type-a": 0.8, "building-type-b": 1.08,
		"building-type-c": 0.98}[bname]
	box(d, Vector3(0.17, 0.42, 0.17), Vector3(0.34, roof_y + 0.1, -0.12),
		RunnerData.PALETTE["wood"], 0.008)  # 烟囱
	box(d, Vector3(0.23, 0.07, 0.23), Vector3(0.34, roof_y + 0.33, -0.12),
		RunnerData.PALETTE["wood"], 0.008)  # 烟囱帽
	for wx in [-0.34, 0.34]:  # 窗框 + 暖光玻璃
		box(d, Vector3(0.3, 0.36, 0.05), Vector3(wx, 0.46, 0.52),
			RunnerData.PALETTE["cream"], 0.006)
		box(d, Vector3(0.23, 0.29, 0.06), Vector3(wx, 0.46, 0.52),
			RunnerData.PALETTE["horizon"], 0.0)
		box(d, Vector3(0.34, 0.05, 0.1), Vector3(wx, 0.26, 0.54),
			RunnerData.PALETTE["wood"], 0.006)  # 窗台
	box(d, Vector3(0.28, 0.62, 0.05), Vector3(0, 0.31, 0.52),
		RunnerData.PALETTE["wood"], 0.008)  # 门
	ball(d, 0.035, Vector3(0.09, 0.31, 0.56), RunnerData.PALETTE["star_gold"])  # 门把手
	# 房子细节不单独投阴影（房体本身已投），省阴影通道 draw
	for ch in d.get_children():
		if ch is MeshInstance3D:
			(ch as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _build_hills_clouds() -> void:
	# 三层剪影山：远浅近深三排扁锥（压扁 z 做剪影感），颜色取色板蓝绿梯度
	var layers := [
		{"z": -118.0, "h": 17.0, "r": 30.0, "c": RunnerData.PALETTE["sky"], "n": 6, "x0": -78.0, "dx": 30.0},
		{"z": -102.0, "h": 13.0, "r": 24.0, "c": RunnerData.PALETTE["sky"], "n": 7, "x0": -72.0, "dx": 24.0},
		{"z": -88.0, "h": 9.0, "r": 18.0, "c": RunnerData.PALETTE["grass"], "n": 8, "x0": -66.0, "dx": 19.0}]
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
		cl.position = Vector3(-42.0 + i * 14.0 + rng.randf_range(-3, 3),
			rng.randf_range(15, 21), rng.randf_range(-92, -60))
		add_child(cl)
		var cw := RunnerData.PALETTE["cream"]
		var b1 := ball(cl, 2.6, Vector3.ZERO, cw)
		b1.scale.y = 0.45
		var b2 := ball(cl, 1.9, Vector3(2.4, -0.25, 0), cw)
		b2.scale.y = 0.45
		var b3 := ball(cl, 1.7, Vector3(-2.3, -0.3, 0), RunnerData.PALETTE["horizon"])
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
	sb.shadow_color = Color(RunnerData.PALETTE["slate"], 0.22)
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
	ob.set_meta("is_obstacle", true)
	ob.set_meta("done", false)
	ob.set_meta("triggered", false)
	ob.set_meta("cleared", false)
	add_child(ob)
	var fut := _is_future()
	match kind:
		"mudpit":  # 污泥坑：宽深棕泥+气泡，跳过去（区别于高抬腿浅水洼）；未来=品红能量坑
			var mud := cyl(ob, 1.55, 0.09, Vector3(0, -0.025, 0), RunnerData.PALETTE["slate"] if fut else RunnerData.PALETTE["wood"], 0.0, "mud")
			mud.scale = Vector3(1.25, 1, 1.05)
			var mud2 := cyl(ob, 1.15, 0.1, Vector3(0.15, -0.02, 0.1), RunnerData.PALETTE["punch_purple"] if fut else RunnerData.PALETTE["wood"], 0.0, "mud")
			mud2.scale = Vector3(1.2, 1, 0.95)
			for j in range(7):
				ball(ob, rng.randf_range(0.09, 0.2),
					Vector3(rng.randf_range(-1.4, 1.4), 0.03, rng.randf_range(-1.1, 1.1)),
					RunnerData.PALETTE["cream"] if fut else RunnerData.PALETTE["wood"])
			for j in range(10):  # 泥边石块
				var a := j * TAU / 10
				ball(ob, 0.16, Vector3(cos(a) * 1.95, 0.02, sin(a) * 1.6),
					RunnerData.PALETTE["dirt_dark"] if fut else RunnerData.PALETTE["wood"], 0.015)
			# 水光圈：环状放在泥坑外沿（不再叠在泥面上，避免半透明排序闪烁）
			var sheen := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 2.02
			tm.outer_radius = 2.24
			tm.rings = 20
			tm.ring_segments = 6
			sheen.mesh = tm
			sheen.material_override = mat(Color(RunnerData.PALETTE["punch_purple"], 0.55) if fut else Color(RunnerData.PALETTE["sky"], 0.5))
			sheen.position = Vector3(0, 0.025, 0)
			sheen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ob.add_child(sheen)
		"bar":
			var b := cyl(ob, 0.13, 3.0, Vector3(0, 1.86, 0),
				RunnerData.PALETTE["squat_red"] if fut else RunnerData.PALETTE["squat_red"], 0.02)
			if fut:  # 能量横杆：自发光
				b.material_override = mat(RunnerData.PALETTE["squat_red"], 0.0, RunnerData.PALETTE["squat_red"])
			b.rotation_degrees.z = 90
			for j in range(4):
				var ring := cyl(ob, 0.145, 0.32, Vector3(-1.05 + j * 0.7, 1.86, 0),
					RunnerData.PALETTE["cream"], 0.015)
				ring.rotation_degrees.z = 90
			cyl(ob, 0.09, 1.95, Vector3(-1.42, 0.97, 0), RunnerData.PALETTE["wood"], 0.015)
			cyl(ob, 0.09, 1.95, Vector3(1.42, 0.97, 0), RunnerData.PALETTE["wood"], 0.015)
		"brick":
			# 紫砖主体（v28 拳=紫，与跳=橙区分；编码色两主题一致 RULES §11），
			# 未来全息感靠自发光 + 蓝色网格线
			var wall_box := box(ob, Vector3(2.5, 1.95, 0.42), Vector3(0, 0.98, 0),
				PALETTE["punch_purple"], 0.025, "brick")
			if fut:
				wall_box.material_override = mat(PALETTE["punch_purple"], 0.0,
					RunnerData.PALETTE["punch_purple"], null, 0.0, "brick")
			for r in range(4):
				box(ob, Vector3(2.52, 0.09, 0.44), Vector3(0, 0.28 + r * 0.48, 0),
					RunnerData.PALETTE["sky"] if fut else RunnerData.PALETTE["punch_purple"])
			for r in range(4):
				for c in range(3):
					box(ob, Vector3(0.09, 0.4, 0.44),
						Vector3(-0.82 + c * 0.82 + (0.41 if r % 2 else 0.0), 0.52 + r * 0.48, 0),
						RunnerData.PALETTE["sky"] if fut else RunnerData.PALETTE["punch_purple"])
			var target := cyl(ob, 0.34, 0.06, Vector3(0, 1.05, 0.24), RunnerData.PALETTE["cream"])
			target.rotation_degrees.x = 90
			var dot := cyl(ob, 0.16, 0.07, Vector3(0, 1.05, 0.24), PALETTE["star_gold"], 0.012)
			dot.rotation_degrees.x = 90
		"star_left", "star_right":
			var st := Node3D.new()
			st.position = Vector3(-0.85 if kind == "star_left" else 0.85, 2.05, 0)  # 手能摘到的高度/横距
			st.name = "StarSpin"
			ob.add_child(st)
			star_spins.append(st)  # 缓存引用，热路径不再 get_meta/get_node_or_null
			var core := ball(st, 0.42, Vector3.ZERO, RunnerData.PALETTE["star_gold"], 0.02, RunnerData.PALETTE["star_gold"])
			core.scale = Vector3(1, 1, 0.4)
			for j in range(5):
				var a := -PI / 2 + j * TAU / 5
				var spike := cone(st, 0.2, 0.62,
					Vector3(cos(a) * 0.52, sin(a) * 0.52, 0), RunnerData.PALETTE["star_gold"], 0.02, RunnerData.PALETTE["star_gold"])
				spike.rotation_degrees.z = rad_to_deg(a) - 90
				spike.scale.z = 0.4
		"beam":
			var beam_top := box(ob, Vector3(0.55, 0.14, 4.6), Vector3(0, 0.62, 0),
				RunnerData.PALETTE["balance_teal"] if fut else PALETTE["balance_teal"], 0.02, "dirt")
			if fut:
				beam_top.material_override = mat(RunnerData.PALETTE["balance_teal"], 0.0,
					RunnerData.PALETTE["balance_teal"])
			box(ob, Vector3(0.7, 0.55, 0.5), Vector3(0, 0.28, -1.9), RunnerData.PALETTE["grass"], 0.02)
			box(ob, Vector3(0.7, 0.55, 0.5), Vector3(0, 0.28, 1.9), RunnerData.PALETTE["grass"], 0.02)
			box(ob, Vector3(3.2, 0.06, 5.2), Vector3(0, -0.02, 0),
				Color(RunnerData.PALETTE["sky"], 0.75))
		"puddle":
			var p := cyl(ob, 1.35, 0.07, Vector3(0, -0.015, 0), Color(RunnerData.PALETTE["knee_blue"], 0.82), 0.0, "water")
			p.scale = Vector3(1.15, 1, 0.72)
			var p2 := cyl(ob, 0.7, 0.08, Vector3(-0.35, -0.01, 0.15), RunnerData.PALETTE["horizon"])
			p2.scale = Vector3(1.2, 1, 0.6)
	# 本体节点（色垫/徽章/标签之前）：结算后隐藏，避免砖墙/金星/平衡木穿过人物
	ob.set_meta("body_nodes", ob.get_children())
	# 地面动作色垫（v29）：障碍下方整块动作色，远处先读颜色再读形状
	var pad_len := 5.4 if kind == "beam" else 2.6
	var pad_x := -1.05 if kind == "star_left" else (1.05 if kind == "star_right" else 0.0)
	var pad_w := 1.7 if kind in ["star_left", "star_right"] else 3.3
	var pad := box(ob, Vector3(pad_w, 0.045, pad_len), Vector3(pad_x, -0.0175, 0),  # 色垫顶 y=0.005，脚踩过不沉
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
	lab.outline_modulate = RunnerData.PALETTE["slate"]
	lab.visible = false  # v30：正式跑酷不显示文字标签，教学时打开
	ob.add_child(lab)
	ob.set_meta("label", lab)
	# v30：指向箭头随标签一并去掉
	_set_view_range(ob)
	obstacles.append(ob)
	movers.append(ob)


# ---------- 粒子反馈（CPUParticles3D，Compatibility 兼容） ----------
func _load_avatar_model() -> void:
	avatar.outline_width = 0.0 if split_view else MODEL_OUTLINE[sel_idx]
	avatar.hips_scale = MODEL_HIPS_SCALE[sel_idx]
	avatar.head_scale = 1.9 if sel_idx == Q_IDX else 1.0
	avatar.limb_scale = 0.72 if sel_idx == Q_IDX else 1.0
	ground_clamp = 0.35 if sel_idx == Q_IDX else 0.12
	# Quaternius Casual 材质校正为运动配色（镜像文件材质色压暗）
	avatar.material_palette = {}
	if sel_idx in [2, 3]:
		avatar.material_palette = {"Skin": RunnerData.PALETTE["cream"],
			"Hair": RunnerData.PALETTE["slate"],
			"Shirt": RunnerData.PALETTE["squat_red"] if sel_idx == 2 else RunnerData.PALETTE["sky"],
			"Pants": RunnerData.PALETTE["slate"], "Belt": RunnerData.PALETTE["wood"]}
	avatar.load_model(MODEL_PATHS[sel_idx])
	avatar.scale = MODEL_SCALES[sel_idx]
	ground_offset = 0.0  # 触地修正逐角色独立，切换不串
	avatar.position.y = MODEL_Y_OFFSET[sel_idx]
	if avatar.clips.is_empty():
		avatar.load_clips("res://assets/anim_clips.json")
	avatar.sharpen_materials()

func _make_ui_font(path: String, weight: int) -> Font:
	# 嵌入子集字体（Web 版无系统字体，SystemFont 会变豆腐块）；系统字体仅作回退
	var f: FontFile = load(path)
	if f != null:
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Noto Sans CJK SC", "Noto Sans SC",
			"Microsoft YaHei", "PingFang SC", "sans-serif"])
		sys.font_weight = weight
		f.fallbacks = [sys]
		return f
	var sys2 := SystemFont.new()
	sys2.font_names = PackedStringArray(["Noto Sans CJK SC", "Noto Sans SC",
		"Microsoft YaHei", "PingFang SC", "sans-serif"])
	sys2.font_weight = weight
	return sys2

func _ui_font() -> Font:
	if _cached_font != null:
		return _cached_font
	_cached_font = _make_ui_font(UIStyle.FONT_BOLD_PATH, 700)
	return _cached_font

func _ui_font_regular() -> Font:
	if _cached_font_regular != null:
		return _cached_font_regular
	_cached_font_regular = _make_ui_font(UIStyle.FONT_REGULAR_PATH, 400)
	return _cached_font_regular

func _load_best() -> void:
	best = ProfileStore.best_runner()  # 当前档案最佳（多档案）

func _save_best() -> void:
	best = ProfileStore.save_best_runner(score, int(dist))

