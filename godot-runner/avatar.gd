class_name Avatar
extends Node3D
## Avatar 骨骼镜像模块：加载 VRM 模型，提供 set_pose(骨骼角度字典) 接口。
## 角度为相对 T-pose 的欧拉角（度），键为标准骨骼名：
## hips/spine/chest/neck/head/leftUpperArm/rightUpperArm/leftLowerArm/rightLowerArm/
## leftUpperLeg/rightUpperLeg/leftLowerLeg/rightLowerLeg/leftHand/rightHand
## 另支持 "hips_y"（米，髋部高度偏移）。

var skeleton: Skeleton3D
var native_player: AnimationPlayer = null  # 非 VRM 模型自带动画（机器人/雪人）
var bone_idx := {}
var rest_pose := {}
var hips_rest_origin := Vector3.ZERO

const ALIASES := {
	"hips": ["Body", "hips", "Hips", "J_Bip_C_Hips"],
	"spine": ["spine", "Spine", "J_Bip_C_Spine", "Abdomen"],
	"chest": ["chest", "Chest", "J_Bip_C_Chest", "Torso"],
	"neck": ["neck", "Neck", "J_Bip_C_Neck"],
	"head": ["head", "Head", "J_Bip_C_Head"],
	"leftUpperArm": ["leftUpperArm", "LeftUpperArm", "J_Bip_L_UpperArm", "UpperArm.L", "upperarm.l"],
	"rightUpperArm": ["rightUpperArm", "RightUpperArm", "J_Bip_R_UpperArm", "UpperArm.R", "upperarm.r"],
	"leftLowerArm": ["leftLowerArm", "LeftLowerArm", "J_Bip_L_LowerArm", "LowerArm.L", "lowerarm.l"],
	"rightLowerArm": ["rightLowerArm", "RightLowerArm", "J_Bip_R_LowerArm", "LowerArm.R", "lowerarm.r"],
	"leftHand": ["leftHand", "LeftHand", "J_Bip_L_Hand", "Palm1.L", "Middle1.L", "hand.l", "Fist.L"],
	"rightHand": ["rightHand", "RightHand", "J_Bip_R_Hand", "Palm1.R", "Middle1.R", "hand.r", "Fist.R"],
	"leftUpperLeg": ["leftUpperLeg", "LeftUpperLeg", "J_Bip_L_UpperLeg", "UpperLeg.L", "upperleg.l"],
	"rightUpperLeg": ["rightUpperLeg", "RightUpperLeg", "J_Bip_R_UpperLeg", "UpperLeg.R", "upperleg.r"],
	"leftLowerLeg": ["leftLowerLeg", "LeftLowerLeg", "J_Bip_L_LowerLeg", "LowerLeg.L", "lowerleg.l"],
	"rightLowerLeg": ["rightLowerLeg", "RightLowerLeg", "J_Bip_R_LowerLeg", "LowerLeg.R", "lowerleg.r"],
	"leftFoot": ["leftFoot", "LeftFoot", "J_Bip_L_Foot", "Foot.L", "foot.l"],
	"rightFoot": ["rightFoot", "RightFoot", "J_Bip_R_Foot", "Foot.R", "foot.r"],
	"upperChest": ["upperChest", "UpperChest", "J_Bip_C_UpperChest"],
	"leftShoulder": ["leftShoulder", "LeftShoulder", "J_Bip_L_Shoulder", "Shoulder.L"],
	"rightShoulder": ["rightShoulder", "RightShoulder", "J_Bip_R_Shoulder", "Shoulder.R"],
	"leftToes": ["leftToes", "LeftToes", "J_Bip_L_ToeBase", "toes.l"],
	"rightToes": ["rightToes", "RightToes", "J_Bip_R_ToeBase", "toes.r"],
}

func load_model(path: String) -> bool:
	# 选人切换时清掉旧模型，避免两个角色叠在一起
	for c in get_children():
		remove_child(c)
		c.queue_free()
	skeleton = null
	native_player = null  # 旧模型已释放，绝不能留悬空引用
	_toon_cache.clear()
	bone_idx.clear()
	rest_pose.clear()
	var inst: Node = null
	var scene: PackedScene = load(path) if ResourceLoader.exists(path) else null
	if scene != null:
		inst = scene.instantiate()
	else:
		# 运行时 glTF 加载（VRM 本质是 glTF），绕过编辑器导入
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var err := doc.append_from_file(ProjectSettings.globalize_path(path), state)
		if err != OK:
			push_error("Avatar: glTF load failed %s" % err)
			return false
		inst = doc.generate_scene(state)
	if inst == null:
		push_error("Avatar: scene instantiate failed " + path)
		return false
	add_child(inst)
	_hide_weapons(inst)
	native_player = _find_anim_player(inst)
	if native_player != null:
		native_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		for anim_name in native_player.get_animation_list():
			var anim := native_player.get_animation(anim_name)
			if anim_name in ["Idle", "Running", "Run", "Walking", "Walk", "Running_A", "Running_B", "Cheer", "Victory", "Wave"]:
				anim.loop_mode = Animation.LOOP_LINEAR
		print("Avatar native anims: ", native_player.get_animation_list())
	skeleton = _find_skeleton(inst)
	if skeleton == null:
		push_error("Avatar: no Skeleton3D")
		remove_child(inst)
		inst.queue_free()
		native_player = null
		return false
	for std_name in ALIASES:
		for cand in ALIASES[std_name]:
			var i := skeleton.find_bone(cand)
			if i >= 0:
				bone_idx[std_name] = i
				rest_pose[std_name] = skeleton.get_bone_rest(i)
				break
	if bone_idx.has("hips"):
		hips_rest_origin = rest_pose["hips"].origin
	print("Avatar bones mapped: ", bone_idx.keys())
	var all_names: Array = []
	for i in range(skeleton.get_bone_count()):
		all_names.append(skeleton.get_bone_name(i))
	print("Avatar all bones (", all_names.size(), "): ", all_names)
	return true

## KayKit 武器/盾牌是独立节点，健身游戏藏掉（披风/头盔保留）
const HIDE_KEYS := ["Sword", "Shield", "Knife", "Crossbow", "Throwable"]
func _hide_weapons(n: Node) -> void:
	for key in HIDE_KEYS:
		if key in n.name and n is Node3D:
			(n as Node3D).visible = false
	for c in n.get_children():
		_hide_weapons(c)

func _find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var r = _find_anim_player(c)
		if r:
			return r
	return null

func play_native(anim_name: String, blend := 0.15) -> void:
	if native_player == null or not native_player.has_animation(anim_name):
		return
	if native_player.current_animation != anim_name:
		native_player.play(anim_name, blend)

func seek_native(t: float) -> void:
	if native_player != null and native_player.is_playing():
		native_player.seek(t, true)

func advance_native(delta: float) -> void:
	if native_player != null and native_player.is_playing():
		native_player.advance(delta)

func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var r = _find_skeleton(c)
		if r:
			return r
	return null

func set_pose(pose: Dictionary, hips_y_override := NAN) -> void:
	if skeleton == null:
		return
	var hips_y := hips_y_override
	if not is_finite(hips_y):
		var hy: Variant = pose.get("hips_y", 0.0)
		hips_y = float(hy) if (hy is int or hy is float) and is_finite(float(hy)) else 0.0
	for std_name in bone_idx:
		var i: int = bone_idx[std_name]
		var rest: Transform3D = rest_pose[std_name]
		var e_v: Variant = pose.get(std_name, Vector3.ZERO)
		var e: Vector3 = e_v if e_v is Vector3 and e_v.is_finite() else Vector3.ZERO
		var rot := Basis.from_euler(Vector3(
			deg_to_rad(clampf(e.x, -720.0, 720.0)),
			deg_to_rad(clampf(e.y, -720.0, 720.0)),
			deg_to_rad(clampf(e.z, -720.0, 720.0))))
		var origin := rest.origin
		if std_name == "hips":
			origin.y += clampf(hips_y, -1.5, 1.5) * hips_scale
		skeleton.set_bone_pose(i, Transform3D(rest.basis * rot, origin))

## 按目标方向摆骨骼（模型空间，+Z 为人物前方，+Y 上，左手边 +X）。
## dir 为肢体指向（骨骼 Y 轴方向）。在 set_pose 之后调用，父骨骼姿态会被考虑。
func set_bone_direction(std_name: String, dir: Vector3, child_std := "") -> void:
	if skeleton == null or not bone_idx.has(std_name) \
			or not dir.is_finite() or dir.length_squared() < 0.0001:
		return
	var i: int = bone_idx[std_name]
	var parent := skeleton.get_bone_parent(i)
	var parent_global := Transform3D.IDENTITY
	if parent >= 0:
		parent_global = skeleton.get_bone_global_pose(parent)
	var rest_global := skeleton.get_bone_global_rest(i)
	# 父骨骼当前姿态相对 rest 的旋转，作用到本骨骼 rest 上得到“未摆动”全局姿态
	var parent_rest_global := Transform3D.IDENTITY
	if parent >= 0:
		parent_rest_global = skeleton.get_bone_global_rest(parent)
	var delta := parent_global.basis * parent_rest_global.basis.inverse()
	var base_global_basis := delta * rest_global.basis
	# 肢体方向取「本骨骼 -> 子骨骼」rest 向量：KayKit/Quaternius 骨骼 Y 轴
	# 不是肢体方向，旧假设（basis.y）会让叠加动作歪到侧面
	var cur_dir := base_global_basis.y.normalized()
	if child_std != "" and bone_idx.has(child_std):
		var child_rest := skeleton.get_bone_global_rest(bone_idx[child_std]).origin
		var limb := child_rest - rest_global.origin
		if limb.length() > 0.001:
			cur_dir = (delta * limb).normalized()
	var target := dir.normalized()
	var q := Quaternion(cur_dir, target)
	var new_global_basis := Basis(q) * base_global_basis
	var local_basis := parent_global.basis.inverse() * new_global_basis
	skeleton.set_bone_pose(i, Transform3D(local_basis, rest_pose[std_name].origin))

func set_arm_directions(upper_l: Vector3, lower_l: Vector3,
		upper_r: Vector3, lower_r: Vector3) -> void:
	set_bone_direction("leftUpperArm", upper_l, "leftLowerArm")
	set_bone_direction("leftLowerArm", lower_l, "leftHand")
	set_bone_direction("rightUpperArm", upper_r, "rightLowerArm")
	set_bone_direction("rightLowerArm", lower_r, "rightHand")

# --- 动捕动画片段（离线重定向烘焙，见 tools/retarget_ual.py） ---
var clips := {}

func load_clips(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Avatar: clips not found " + path)
		return false
	if f.get_length() > 16 * 1024 * 1024:
		push_error("Avatar: clips file too large " + path)
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		push_error("Avatar: clips JSON invalid " + path)
		clips = {}
		return false
	# 预解析为 Quaternion/Vector3 数组：每帧 clip_pose 不再做 JSON 字典/数组索引与构造校验。
	var out := {}
	for clip_name in parsed:
		var clip: Variant = parsed[clip_name]
		if not (clip_name is String) or not (clip is Dictionary):
			continue
		var frames_in: Variant = clip.get("frames", [])
		var dur_v: Variant = clip.get("duration", 0.0)
		if not (frames_in is Array) or frames_in.size() < 2 \
				or not (dur_v is int or dur_v is float) or not is_finite(float(dur_v)) \
				or float(dur_v) <= 0.0:
			continue
		var frames: Array = []
		var valid := true
		for fr in frames_in:
			if not (fr is Dictionary) or not (fr.get("bones", {}) is Dictionary) \
					or not (fr.get("hips", []) is Array) or fr["hips"].size() != 3:
				valid = false
				break
			var bones := {}
			for std in fr["bones"]:
				var a: Variant = fr["bones"][std]
				if std is String and a is Array and a.size() == 4 \
						and a.all(func(v): return (v is int or v is float) and is_finite(float(v))):
					var q := Quaternion(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
					if q.length_squared() > 0.0001:
						bones[std] = q.normalized()
			var ha: Array = fr["hips"]
			if not ha.all(func(v): return (v is int or v is float) and is_finite(float(v))):
				valid = false
				break
			var t_v: Variant = fr.get("t", 0.0)
			frames.append({"t": float(t_v) if (t_v is int or t_v is float) and is_finite(float(t_v)) else 0.0,
				"bones": bones,
				"hips": Vector3(float(ha[0]), float(ha[1]), float(ha[2]))})
		if valid and frames.size() >= 2:
			out[clip_name] = {"duration": float(dur_v),
				"loop": clip.get("loop", false) == true, "frames": frames}
	clips = out
	print("Avatar clips loaded: ", clips.keys())
	return not clips.is_empty()

## 采样片段姿态: {bones: {std: Quaternion}, hips: Vector3 偏移}
func clip_pose(clip_name: String, time: float) -> Dictionary:
	var clip: Variant = clips.get(clip_name)
	if not (clip is Dictionary):
		return {"bones": {}, "hips": Vector3.ZERO}  # 缺片段不崩，调用方得到静止姿态
	var dur: float = clip["duration"]
	var safe_time := time if is_finite(time) else 0.0
	var tt: float = fmod(safe_time, dur) if clip["loop"] else clampf(safe_time, 0.0, dur)
	if tt < 0.0:
		tt += dur
	var frames: Array = clip["frames"]
	var i: int = clampi(int(tt * 30.0), 0, frames.size() - 2)
	var f0: Dictionary = frames[i]
	var f1: Dictionary = frames[i + 1]
	var span: float = maxf(0.001, float(f1["t"]) - float(f0["t"]))
	var k: float = clampf((tt - float(f0["t"])) / span, 0.0, 1.0)
	var bones := {}
	var bones1: Dictionary = f1["bones"]
	for std in f0["bones"]:
		var a: Quaternion = f0["bones"][std]
		var b: Quaternion = bones1.get(std, a)
		bones[std] = a.slerp(b, k)
	var hips: Vector3 = (f0["hips"] as Vector3).lerp(f1["hips"], k)
	return {"bones": bones, "hips": hips}

static func blend_poses(a: Dictionary, b: Dictionary, k: float) -> Dictionary:
	# 下肢/髋部用更高权重：跑步相位腿与蹲/跳姿态四元数差过大，
	# 等权重 slerp 会让腿翻转竖起/消失（用户反馈滑行丢腿真因）
	var bones := {}
	var a_bones: Dictionary = a.get("bones", {}) if a.get("bones", {}) is Dictionary else {}
	var b_bones: Dictionary = b.get("bones", {}) if b.get("bones", {}) is Dictionary else {}
	k = clampf(k, 0.0, 1.0) if is_finite(k) else 0.0
	for std in a_bones:
		var w: float = k
		if "Leg" in std or "Foot" in std or "Toes" in std or std == "hips":
			w = clampf(k * 1.9, 0.0, 1.0)
		bones[std] = (a_bones[std] as Quaternion).slerp(b_bones.get(std, a_bones[std]), w)
	var hips_w: float = clampf(k * 1.9, 0.0, 1.0)
	var ah: Vector3 = a.get("hips", Vector3.ZERO) if a.get("hips", Vector3.ZERO) is Vector3 else Vector3.ZERO
	var bh: Vector3 = b.get("hips", ah) if b.get("hips", ah) is Vector3 else ah
	return {"bones": bones, "hips": ah.lerp(bh, hips_w)}

func apply_clip_pose(pose: Dictionary) -> void:
	if skeleton == null:
		return
	var pose_bones: Dictionary = pose.get("bones", {}) if pose.get("bones", {}) is Dictionary else {}
	for std in pose_bones:
		if not bone_idx.has(std):
			continue
		var i: int = bone_idx[std]
		var origin: Vector3 = rest_pose[std].origin
		if std == "hips":
			origin += (pose.get("hips", Vector3.ZERO) as Vector3) * hips_scale if pose.get("hips", Vector3.ZERO) is Vector3 else Vector3.ZERO
		skeleton.set_bone_pose(i, Transform3D(rest_pose[std].basis * Basis(pose_bones[std]), origin))

## 分层混合：在当前姿态（通常是动捕片段）上叠加欧拉角姿态，weight 0..1。
## 举手/单脚/高抬腿/蹲不再整身切程序姿态（跳变/纸片感来源），
## 而是下肢保留跑步片段、只叠加上肢或目标肢体。
func overlay_euler(pose: Dictionary, weight: float) -> void:
	if skeleton == null or weight <= 0.001:
		return
	for std_name in pose:
		if not bone_idx.has(std_name):
			continue
		var i: int = bone_idx[std_name]
		var rest: Transform3D = rest_pose[std_name]
		var cur := skeleton.get_bone_pose(i)
		var cur_q := Quaternion(rest.basis.inverse() * cur.basis)
		var e_v: Variant = pose[std_name]
		if not (e_v is Vector3) or not (e_v as Vector3).is_finite():
			continue
		var e: Vector3 = e_v
		var tgt_q := Quaternion(Basis.from_euler(Vector3(
			deg_to_rad(e.x), deg_to_rad(e.y), deg_to_rad(e.z))))
		var q := cur_q.slerp(tgt_q, clampf(weight, 0.0, 1.0))
		skeleton.set_bone_pose(i, Transform3D(rest.basis * Basis(q), cur.origin))

## 脚踝世界坐标（触地校正/脚下 AO 定位用）
func foot_world_pos(side: String) -> Vector3:
	var std_name := "leftFoot" if side == "left" else "rightFoot"
	if skeleton == null or not bone_idx.has(std_name):
		return Vector3.ZERO
	var local := skeleton.get_bone_global_pose(bone_idx[std_name]).origin
	return skeleton.global_transform * local

## 人物立体感+清晰度：原模型 MToon 参数 _ShadeShift=-1、_ShadeColor=纯白、
## 无 rim，等于平涂无明暗（发虚/无立体感真因；贴图本身 2048 高清）。
## 这里开启真实明暗对比、rim 边缘光、加深加宽描边、关环境光洗白。
const TOON_SHADER := preload("res://assets/shaders/toon.gdshader")
const OUTLINE_SHADER := preload("res://assets/shaders/outline.gdshader")
## 非 VRM 模型描边宽度（模型本地单位；机器人网格是厘米级，需 0.00012）
var outline_width := 0.012
## 髋部位移换算：片段 hips 是米；机器人骨骼本地厘米级需 0.01，否则整身沉地/飞天
var hips_scale := 1.0
## Q版比例演示：头放大/四肢缩短（骨骼 pose scale，髋高靠触地校正适配）
var head_scale := 1.0
var limb_scale := 1.0

func apply_proportions() -> void:
	if skeleton == null or (head_scale == 1.0 and limb_scale == 1.0):
		return
	if bone_idx.has("head"):
		skeleton.set_bone_pose_scale(bone_idx["head"], Vector3.ONE * head_scale)
	for std_name in ["leftUpperArm", "rightUpperArm", "leftLowerArm", "rightLowerArm",
			"leftUpperLeg", "rightUpperLeg", "leftLowerLeg", "rightLowerLeg"]:
		if bone_idx.has(std_name):
			skeleton.set_bone_pose_scale(bone_idx[std_name], Vector3.ONE * limb_scale)
var _toon_cache := {}
## 材质名 -> 覆盖色（Quaternius Casual 镜像文件材质色压暗，接入时校正为运动配色）
var material_palette := {}
var _white_outline: GradientTexture2D = null

func _white_outline_tex() -> GradientTexture2D:
	if _white_outline == null:
		_white_outline = GradientTexture2D.new()
		var wg := Gradient.new()
		wg.set_color(0, Color.WHITE)
		wg.set_color(1, Color.WHITE)
		_white_outline.gradient = wg
	return _white_outline

var _hair_matcap: GradientTexture2D = null

func _hair_matcap_tex() -> GradientTexture2D:
	# 头发 matcap：顶部偏中的柔和径向高光（MToon _SphereAdd，UV 为视空间球面映射）
	if _hair_matcap == null:
		_hair_matcap = GradientTexture2D.new()
		_hair_matcap.fill = GradientTexture2D.FILL_RADIAL
		_hair_matcap.fill_from = Vector2(0.5, 0.40)
		_hair_matcap.fill_to = Vector2(0.5, 0.98)
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(0, 0, 0, 1))
		g.add_point(0.35, Color(0.45, 0.45, 0.45, 1))
		_hair_matcap.gradient = g
		_hair_matcap.width = 64
		_hair_matcap.height = 64
	return _hair_matcap

func _toonify(sm: StandardMaterial3D) -> ShaderMaterial:
	if _toon_cache.has(sm.get_instance_id()):
		return _toon_cache[sm.get_instance_id()]
	var m := ShaderMaterial.new()
	m.shader = TOON_SHADER
	m.set_shader_parameter("albedo_color",
		material_palette.get(sm.resource_name, sm.albedo_color))
	if sm.albedo_texture != null:
		m.set_shader_parameter("albedo_texture", sm.albedo_texture)
		m.set_shader_parameter("use_texture", 1.0)
	if sm.emission_enabled:
		m.set_shader_parameter("emission_color", sm.emission)
		m.set_shader_parameter("emission_energy", 1.2)
	if outline_width > 0.0:
		var om := ShaderMaterial.new()
		om.shader = OUTLINE_SHADER
		om.set_shader_parameter("outline_width", outline_width)
		m.next_pass = om
	_toon_cache[sm.get_instance_id()] = m
	return m

func sharpen_materials() -> void:
	var seen := {}
	var stack: Array = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			mi.layers = 3  # layer1 正常渲染 + layer2 人物专用补光
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			for i in range(mi.mesh.get_surface_count()):
				var m: Material = mi.get_surface_override_material(i)
				if m == null:
					m = mi.mesh.surface_get_material(i)
				if m is StandardMaterial3D:
					# 机器人/雪人：换 toon 色阶+描边，与场景/VRM 风格统一
					mi.set_surface_override_material(i, _toonify(m))
					continue
				if m is ShaderMaterial and not seen.has(m.get_instance_id()):
					seen[m.get_instance_id()] = true
					var sm := m as ShaderMaterial
					var mname := sm.resource_name
					var lname := mname.to_lower()
					# 材质分类：皮肤(含脸部 SKIN)、头发、衣物、脸部特征
					# 原来用 "face" in name 一刀切把 Face_00_SKIN 也跳过着色 →
					# 保持 VRM 原始 _ShadeShift=-0.9/_ShadeToony=0，脸几乎恒全亮（发白发平的直接原因）
					var is_skin := "skin" in lname
					var is_face_skin := is_skin and ("face" in lname)
					var is_hair := "hair" in lname
					var is_face_feature := not is_skin and (
						"eye" in lname or "face" in lname or "mouth" in lname or
						"glass" in lname or "emit" in lname or "logo" in lname)
					if not is_face_feature:
						if is_skin:
							# 皮肤：柔和色彩阶（脸部更浅、少收阴影，避免头发自阴影打脏脸）
							sm.set_shader_parameter("_ShadeShift", 0.12 if is_face_skin else 0.08)
							sm.set_shader_parameter("_ShadeToony", 0.85 if is_face_skin else 0.80)
							sm.set_shader_parameter("_ShadeColor",
								Color(0.87, 0.68, 0.66, 1.0) if is_face_skin else Color(0.80, 0.60, 0.58, 1.0))
							sm.set_shader_parameter("_RimColor", Color(0.30, 0.24, 0.22, 1.0))
							sm.set_shader_parameter("_RimFresnelPower", 3.6)
							sm.set_shader_parameter("_RimLift", 0.02)
							sm.set_shader_parameter("_RimLightingMix", 0.15)
							sm.set_shader_parameter("_IndirectLightIntensity", 1.0)
							sm.set_shader_parameter("_LightColorAttenuation", 0.4)
							sm.set_shader_parameter("_ReceiveShadowRate", 0.3 if is_face_skin else 0.8)
							sm.set_shader_parameter("_ShadingGradeRate", 1.0)
						else:
							# 头发 / 衣物：原有三档色阶
							sm.set_shader_parameter("_ShadeShift", 0.02)
							sm.set_shader_parameter("_ShadeToony", 0.74)
							var shade_c := Color(0.42, 0.4, 0.66, 1.0)
							if is_hair:
								shade_c = Color(0.45, 0.42, 0.62, 1.0)
							sm.set_shader_parameter("_ShadeColor", shade_c)
							sm.set_shader_parameter("_RimColor",
								Color(0.3, 0.34, 0.48, 1.0) if is_hair else Color(0.34, 0.29, 0.24, 1.0))
							sm.set_shader_parameter("_RimFresnelPower", 2.8 if is_hair else 3.4)
							sm.set_shader_parameter("_RimLift", 0.02)
							sm.set_shader_parameter("_RimLightingMix", 0.25)
							sm.set_shader_parameter("_IndirectLightIntensity", 1.0)
							if is_hair:
								# 头发 matcap 高光带（二次元发丝高光）：径向高光贴图 + 中性暖灰染色
								sm.set_shader_parameter("_SphereAdd", _hair_matcap_tex())
								sm.set_shader_parameter("_MatcapColor", Color(0.42, 0.38, 0.35, 1.0))
							if ("Tops" in mname or "Bottoms" in mname) and not mname.begins_with("F00"):
								# 深色服装提亮显褶皱：纯黑背心/长裤是塑料感主因
								sm.set_shader_parameter("_Color", Color(1.35, 1.38, 1.5, 1.0))
							elif "Tops" in mname and mname.begins_with("F00"):
								sm.set_shader_parameter("_Color", Color(0.98, 0.4, 0.36, 1.0))
							elif "Shoes" in mname:
								sm.set_shader_parameter("_Color", Color(0.25, 0.45, 0.95, 1.0))
							sm.set_shader_parameter("_LightColorAttenuation", 0.55)
							# 接收阴影拉满：自阴影/AO 感，衣褶暗部成立
							sm.set_shader_parameter("_ReceiveShadowRate", 1.0)
							sm.set_shader_parameter("_ShadingGradeRate", 1.0)
					var w = sm.get_shader_parameter("_OutlineWidth")
					if w != null:
						# 描边加深加宽一档；头发原宽 0 也补上（轮廓发虚主因）
						var nw: float = clamp(float(w) * 2.2, 0.42, 0.58)  # v17 描边收细：太粗像纸片剪贴
						if is_face_feature:
							nw = clamp(float(w) * 2.0, 0.28, 0.44)
						sm.set_shader_parameter("_OutlineWidth", nw)
						# 屏幕坐标描边：世界模式描边仅3-5mm，1080p下不足2px呈虚线点点
						sm.set_shader_parameter("_OutlineWidthMode", 2.0)
						sm.set_shader_parameter("_OutlineScaledMaxDistance", 1.0)
						sm.set_shader_parameter("_OutlineColor",
							Color(0.34, 0.27, 0.36, 1.0))
						sm.set_shader_parameter("_OutlineLightingMix", 0.55)  # 描边随光影变，不再纯黑贴纸边
						# 描边实际渲染在 next_pass 独立材质上，参数必须同步过去
						# （此前只设主材质，描边宽度/模式从未生效，是虚线点点主因）
						# 描边宽度贴图置纯白：原贴图明暗不均让描边断续成点点/虚线（共享一份，不再每材质新建）
						var white := _white_outline_tex()
						sm.set_shader_parameter("_OutlineWidthTexture", white)
						var om = sm.next_pass
						if om is ShaderMaterial:
							om.set_shader_parameter("_OutlineWidthTexture", white)
							om.set_shader_parameter("_OutlineWidth", nw)
							om.set_shader_parameter("_OutlineWidthMode", 2.0)
							om.set_shader_parameter("_OutlineScaledMaxDistance", 1.0)
							om.set_shader_parameter("_OutlineColor",
								Color(0.34, 0.27, 0.36, 1.0))
							om.set_shader_parameter("_OutlineLightingMix", 0.55)
	print("Avatar materials sharpened: ", seen.size())
