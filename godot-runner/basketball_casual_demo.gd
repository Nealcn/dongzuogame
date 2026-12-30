extends Node3D
## 临时小样：Quaternius Casual 休闲男孩换篮球衣配色，原地运球 + 交叉换手可读性验证。
## 不改动 v21 主线；独立场景 basketball_casual_demo.tscn。
## 录制：godot --path . res://basketball_casual_demo.tscn --write-movie out.png --fixed-fps 30
## 截图：-- --shot=/abs/path.png --shot-t=1.2

const AvatarScript := preload("res://avatar.gd")
const SCALE := 0.487  # 与 runner3d MODEL_SCALES[3] 一致（休闲男孩）
const DUR := 8.4
const PERIOD := 0.6  # 一次拍球周期（秒）
const BALL_R := 0.155  # 大一号篮球
const SIDE_X := 0.52
const SIDE_Z := 0.30
const APEX := 0.62  # 球心最高点

var avatar: Node3D
var ball: Node3D
var ball_shadow: MeshInstance3D
var number_label: Label3D
var headband: MeshInstance3D
var wrist_l: MeshInstance3D
var wrist_r: MeshInstance3D
var shoe_l: Node3D
var shoe_r: Node3D
var t := 0.0
var shot_path := ""
var shot_t := -1.0
var debug_printed := false


func _mat(c: Color, rough := 0.85, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var col := c
	col.a = alpha
	m.albedo_color = col
	m.roughness = rough
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _box(parent: Node, size: Vector3, pos: Vector3, c: Color, rough := 0.85) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _mat(c, rough)
	parent.add_child(mi)
	return mi


func _cyl(parent: Node, r_top: float, r_bot: float, h: float, pos: Vector3, c: Color, alpha := 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = 40
	mi.mesh = cm
	mi.position = pos
	mi.material_override = _mat(c, 0.8, alpha)
	parent.add_child(mi)
	return mi


func _torus(parent: Node, ring_r: float, tube: float, pos: Vector3, c: Color, rough := 0.7) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = ring_r - tube
	tm.outer_radius = ring_r + tube
	tm.rings = 48
	tm.ring_segments = 12
	mi.mesh = tm
	mi.position = pos
	mi.material_override = _mat(c, rough)
	parent.add_child(mi)
	return mi


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot_path = arg.trim_prefix("--shot=")
		elif arg.begins_with("--shot-t="):
			shot_t = float(arg.trim_prefix("--shot-t="))
	_build_environment()
	_build_court()
	_build_hoop()
	_build_character()
	_build_ball()
	_build_attachments()
	if shot_path != "":
		_pose(maxf(shot_t, 0.0))
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot_path)
		print("SHOT ", shot_path, " ", img.get_size())
		get_tree().quit()


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.76, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.82, 1.0)
	env.ambient_light_energy = 0.26
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.adjustment_enabled = true
	env.adjustment_brightness = 0.94
	env.adjustment_saturation = 1.05
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 0.78
	sun.light_color = Color(1.0, 0.96, 0.89)
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.55
	sun.directional_shadow_max_distance = 30.0
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-25, 55, 0)
	fill.light_energy = 0.20
	fill.light_color = Color(0.85, 0.9, 1.0)
	add_child(fill)
	# 正面偏侧约 30° 机位
	var cam := Camera3D.new()
	cam.position = Vector3(1.48, 1.36, 2.56)
	cam.fov = 42.0
	add_child(cam)
	cam.look_at(Vector3(0, 0.74, 0.05), Vector3.UP)
	cam.current = true


func _build_court() -> void:
	# 木地板
	_box(self, Vector3(16, 0.1, 12), Vector3(0, -0.05, -1), Color(0.71, 0.47, 0.27), 0.9)
	for i in range(-7, 8):
		_box(self, Vector3(0.025, 0.004, 12), Vector3(i * 0.95, 0.002, -1), Color(0.66, 0.45, 0.26), 0.9)
	# 三秒区（蓝）+ 白边线
	_box(self, Vector3(2.7, 0.012, 3.4), Vector3(0, 0.006, -0.55), Color(0.13, 0.30, 0.52), 0.9)
	_box(self, Vector3(2.82, 0.014, 0.07), Vector3(0, 0.007, 1.18), Color.WHITE)
	_box(self, Vector3(0.07, 0.014, 3.4), Vector3(-1.38, 0.007, -0.55), Color.WHITE)
	_box(self, Vector3(0.07, 0.014, 3.4), Vector3(1.38, 0.007, -0.55), Color.WHITE)
	# 罚球圈
	var circle := _torus(self, 0.92, 0.035, Vector3(0, 0.012, 1.18), Color.WHITE)
	circle.scale.y = 0.18
	# 背景墙
	_box(self, Vector3(16, 5.5, 0.2), Vector3(0, 2.75, -4.6), Color(0.46, 0.60, 0.76), 0.95)
	_box(self, Vector3(16, 0.5, 0.22), Vector3(0, 0.25, -4.58), Color(0.16, 0.34, 0.56), 0.95)


func _build_hoop() -> void:
	var hoop := Node3D.new()
	hoop.position = Vector3(-2.35, -0.28, -2.9)
	add_child(hoop)
	_cyl(hoop, 0.07, 0.09, 3.1, Vector3(0, 1.55, -0.55), Color(0.25, 0.28, 0.34), 0.6)
	_box(hoop, Vector3(0.09, 0.09, 0.62), Vector3(0, 3.02, -0.28), Color(0.25, 0.28, 0.34), 0.6)
	_box(hoop, Vector3(1.45, 0.92, 0.05), Vector3(0, 2.82, 0), Color(0.96, 0.97, 0.98), 0.5)
	# 篮板红框
	_box(hoop, Vector3(0.62, 0.05, 0.02), Vector3(0, 2.86, 0.04), Color(0.85, 0.16, 0.18))
	_box(hoop, Vector3(0.62, 0.05, 0.02), Vector3(0, 2.44, 0.04), Color(0.85, 0.16, 0.18))
	_box(hoop, Vector3(0.05, 0.47, 0.02), Vector3(-0.29, 2.65, 0.04), Color(0.85, 0.16, 0.18))
	_box(hoop, Vector3(0.05, 0.47, 0.02), Vector3(0.29, 2.65, 0.04), Color(0.85, 0.16, 0.18))
	# 篮筐 + 网
	_torus(hoop, 0.225, 0.018, Vector3(0, 2.42, 0.30), Color(0.92, 0.42, 0.10), 0.45)
	var net := _cyl(hoop, 0.215, 0.15, 0.36, Vector3(0, 2.23, 0.30), Color.WHITE, 0.32)
	(net.mesh as CylinderMesh).cap_top = false
	(net.mesh as CylinderMesh).cap_bottom = false


func _build_character() -> void:
	avatar = AvatarScript.new()
	add_child(avatar)
	# 球衣配色：Shirt 本身无袖（露臂）、Pants 已是短裤长度（露腿），换色即成背心+短裤
	avatar.outline_width = 0.022
	avatar.material_palette = {
		"Skin": Color(0.87, 0.54, 0.37),
		"Hair": Color(0.30, 0.19, 0.13),
		"Shirt": Color(0.86, 0.15, 0.18),
		"Pants": Color(0.78, 0.12, 0.16),
		"Belt": Color(0.97, 0.97, 0.97),
		"Face": Color(0.91, 0.63, 0.47),
	}
	avatar.load_model("res://assets/characters/Casual_Male.gltf")
	avatar.scale = Vector3.ONE * SCALE
	avatar.position.y = 0.01
	avatar.sharpen_materials()
	# 人物脚下柔和阴影
	var blob := _cyl(self, 0.52, 0.52, 0.006, Vector3(0, 0.016, 0.02), Color(0, 0, 0), 0.12)
	blob.scale.z = 0.72


func _build_ball() -> void:
	ball = Node3D.new()
	add_child(ball)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = BALL_R
	sm.height = BALL_R * 2.0
	sm.radial_segments = 48
	sm.rings = 32
	mi.mesh = sm
	mi.material_override = _mat(Color(0.94, 0.45, 0.08), 0.55)
	ball.add_child(mi)
	# 黑色球缝：赤道 + 两条子午线
	var seam_c := Color(0.16, 0.09, 0.05)
	_torus(ball, BALL_R + 0.001, 0.007, Vector3.ZERO, seam_c, 0.6)
	var m1 := _torus(ball, BALL_R + 0.001, 0.007, Vector3.ZERO, seam_c, 0.6)
	m1.rotation_degrees.z = 90
	var m2 := _torus(ball, BALL_R + 0.001, 0.007, Vector3.ZERO, seam_c, 0.6)
	m2.rotation_degrees.x = 90
	var m3 := _torus(ball, BALL_R * 0.72, 0.006, Vector3(0, BALL_R * 0.70, 0), seam_c, 0.6)
	var m4 := _torus(ball, BALL_R * 0.72, 0.006, Vector3(0, -BALL_R * 0.70, 0), seam_c, 0.6)
	ball_shadow = _cyl(self, 0.16, 0.16, 0.006, Vector3(SIDE_X, 0.018, SIDE_Z), Color(0, 0, 0), 0.35)


func _build_attachments() -> void:
	# 胸前号码
	number_label = Label3D.new()
	number_label.text = "23"
	number_label.font_size = 160
	number_label.pixel_size = 0.00105
	number_label.modulate = Color.WHITE
	number_label.outline_size = 14
	number_label.outline_modulate = Color(0.45, 0.05, 0.08)
	add_child(number_label)
	# 腕带
	wrist_l = _torus(self, 0.052, 0.020, Vector3.ZERO, Color(0.86, 0.15, 0.18), 0.8)
	wrist_r = _torus(self, 0.052, 0.020, Vector3.ZERO, Color(0.86, 0.15, 0.18), 0.8)
	# 球鞋（白鞋面+红鞋底）
	shoe_l = _make_shoe()
	shoe_r = _make_shoe()


func _make_shoe() -> Node3D:
	var shoe := Node3D.new()
	add_child(shoe)
	_box(shoe, Vector3(0.13, 0.07, 0.24), Vector3(0, 0.052, 0.02), Color(0.97, 0.97, 0.97), 0.6)
	_box(shoe, Vector3(0.14, 0.034, 0.26), Vector3(0, 0.017, 0.02), Color(0.86, 0.15, 0.18), 0.6)
	_box(shoe, Vector3(0.135, 0.042, 0.06), Vector3(0, 0.038, 0.125), Color(0.86, 0.15, 0.18), 0.6)
	return shoe


func _process(delta: float) -> void:
	if shot_path != "":
		return
	_pose(t)
	t += delta
	if t > DUR:
		get_tree().quit()


# 球的轨迹与左右手权重：左手运球 -> 交叉 -> 右手 -> 交叉 -> 左手
func _ball_state(tt: float) -> Dictionary:
	var p := fmod(tt, PERIOD) / PERIOD  # 0=球在最高点，0.5=触地
	var x := SIDE_X
	var z := SIDE_Z
	var apex := APEX
	var w_left := 1.0
	var w_right := 0.0
	# 交叉区间（各占一个拍球周期）：2.4-3.0 左->右，5.4-6.0 右->左
	var cross_start := -1.0
	var from_left := true
	if tt >= 2.4 and tt < 3.0:
		cross_start = 2.4
		from_left = true
	elif tt >= 3.0 and tt < 5.4:
		x = -SIDE_X
		w_left = 0.0
		w_right = 1.0
	elif tt >= 5.4 and tt < 6.0:
		cross_start = 5.4
		from_left = false
	if cross_start >= 0.0:
		var u := (tt - cross_start) / PERIOD
		var s := u * u * (3.0 - 2.0 * u)
		var dir := 1.0 if from_left else -1.0
		x = dir * SIDE_X * (1.0 - 2.0 * s)
		z = SIDE_Z + 0.30 * sin(PI * u)  # 交叉时球从身前低空穿过
		apex = APEX - 0.09 * sin(PI * u)
		var w_out := 1.0 - smoothstep(0.32, 0.62, u)
		var w_in := smoothstep(0.30, 0.72, u)
		if from_left:
			w_left = w_out
			w_right = w_in
		else:
			w_right = w_out
			w_left = w_in
	var h: float
	if p < 0.5:
		h = apex - (apex - BALL_R) * pow(2.0 * p, 2.0)
	else:
		h = BALL_R + (apex - BALL_R) * (1.0 - pow(2.0 - 2.0 * p, 2.0))
	return {"pos": Vector3(x, h, z), "p": p, "apex": apex,
		"w_left": w_left, "w_right": w_right}


func _bone_world(std_name: String) -> Vector3:
	var sk: Skeleton3D = avatar.skeleton
	var local := sk.get_bone_global_pose(avatar.bone_idx[std_name]).origin
	return sk.global_transform * local


func _ik(upper: String, lower: String, end_bone: String, target_world: Vector3, pole: Vector3, l2_override := -1.0) -> void:
	var sk: Skeleton3D = avatar.skeleton
	var target: Vector3 = sk.global_transform.affine_inverse() * target_world
	var s_pos := sk.get_bone_global_pose(avatar.bone_idx[upper]).origin
	var rest_u := sk.get_bone_global_rest(avatar.bone_idx[upper]).origin
	var rest_l := sk.get_bone_global_rest(avatar.bone_idx[lower]).origin
	var rest_e := sk.get_bone_global_rest(avatar.bone_idx[end_bone]).origin
	var l1 := rest_u.distance_to(rest_l)
	var l2 := l2_override if l2_override > 0.0 else rest_l.distance_to(rest_e)
	var to_t := target - s_pos
	var d := clampf(to_t.length(), 0.05, (l1 + l2) * 0.995)
	var dir := to_t.normalized()
	var a := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var perp := pole - dir * pole.dot(dir)
	if perp.length() < 0.001:
		perp = Vector3(0, 0, -1) - dir * Vector3(0, 0, -1).dot(dir)
	perp = perp.normalized()
	var elbow := s_pos + dir * a + perp * h
	avatar.set_bone_direction(upper, elbow - s_pos, lower)
	avatar.set_bone_direction(lower, target - elbow, end_bone)


func _pose(tt: float) -> void:
	var st := _ball_state(tt)
	var ball_pos: Vector3 = st["pos"]
	var p: float = st["p"]
	var side := clampf(ball_pos.x / SIDE_X, -1.0, 1.0)  # +1 球在左侧
	var dip := sin(PI * p)  # 球触地时身体微沉
	# 基础姿态：屈膝站架、上身前倾、躯干/头朝向球侧
	avatar.set_pose({
		"hips_y": -0.23 - 0.045 * dip,
		"hips": Vector3(4, 5.0 * side, 2.5 * side),
		"spine": Vector3(9, 4.0 * side, 0),
		"chest": Vector3(7, 6.0 * side, 0),
		"neck": Vector3(1, 6.0 * side, 0),
		"head": Vector3(2 - 2.0 * dip, 9.0 * side, 0),
	})
	avatar.skeleton.force_update_all_bone_transforms()
	# 双腿站架（左脚前、右脚后，膝盖朝前外）
	_ik("leftUpperLeg", "leftLowerLeg", "leftFoot",
		Vector3(0.27, 0.10, 0.20), Vector3(0.45, 0.1, 1.0), 0.48)
	_ik("rightUpperLeg", "rightLowerLeg", "rightFoot",
		Vector3(-0.27, 0.10, -0.16), Vector3(-0.45, 0.1, 1.0), 0.48)
	_place_foot("leftFoot", Vector3(0.27, 0.055, 0.20))
	_place_foot("rightFoot", Vector3(-0.27, 0.055, -0.16))
	avatar.skeleton.force_update_all_bone_transforms()
	# 手掌目标：与球同相位下压（球最高点时手贴球顶，触地时手跟压到最低后回升迎球）
	var apex_top: float = st["apex"] + BALL_R
	var hand_y := apex_top - 0.21 * pow(sin(PI * p), 1.15)
	var ball_hand := Vector3(ball_pos.x, hand_y, ball_pos.z - 0.02)
	var guard_l := Vector3(0.25, 0.60 + 0.025 * sin(2.0 * PI * p + PI), 0.36)
	var guard_r := Vector3(-0.25, 0.60 + 0.025 * sin(2.0 * PI * p), 0.36)
	var target_l := guard_l.lerp(ball_hand, st["w_left"])
	var target_r := guard_r.lerp(ball_hand, st["w_right"])
	_ik("leftUpperArm", "leftLowerArm", "leftHand", target_l, Vector3(0.85, -0.55, -0.55))
	_ik("rightUpperArm", "rightLowerArm", "rightHand", target_r, Vector3(-0.85, -0.55, -0.55))
	avatar.skeleton.force_update_all_bone_transforms()
	# 球：位置、触地挤压、缓慢自转 + 交叉滚动
	var squash := exp(-pow((p - 0.5) / 0.05, 2.0))
	ball.position = ball_pos - Vector3(0, BALL_R * 0.10 * squash, 0)
	ball.scale = Vector3(1.0 + 0.07 * squash, 1.0 - 0.10 * squash, 1.0 + 0.07 * squash)
	ball.rotation = Vector3(tt * 1.1, 0.4, -ball_pos.x * 1.4)
	var h_frac := clampf((ball_pos.y - BALL_R) / (APEX - BALL_R), 0.0, 1.0)
	ball_shadow.position = Vector3(ball_pos.x, 0.018, ball_pos.z)
	var sh_s := lerpf(1.05, 0.72, h_frac)
	ball_shadow.scale = Vector3(sh_s, 1, sh_s)
	(ball_shadow.material_override as StandardMaterial3D).albedo_color.a = lerpf(0.24, 0.10, h_frac)
	_update_attachments(side)
	if not debug_printed and tt > 0.25:
		debug_printed = true
		print("DBG ball=", ball_pos, " handL=", _bone_world("leftHand"),
			" handR=", _bone_world("rightHand"),
			" shoulderL=", _bone_world("leftUpperArm"),
			" chest=", _bone_world("chest"), " head=", _bone_world("head"),
			" footL=", _bone_world("leftFoot"), " footR=", _bone_world("rightFoot"))


func _place_foot(std_name: String, target_world: Vector3) -> void:
	var sk: Skeleton3D = avatar.skeleton
	var idx: int = avatar.bone_idx[std_name]
	var rest_global := sk.get_bone_global_rest(idx)
	var desired := Transform3D(rest_global.basis,
		sk.global_transform.affine_inverse() * target_world)
	var parent := sk.get_bone_parent(idx)
	var parent_global := Transform3D.IDENTITY
	if parent >= 0:
		parent_global = sk.get_bone_global_pose(parent)
	sk.set_bone_pose(idx, parent_global.affine_inverse() * desired)


func _update_attachments(side: float) -> void:
	var chest := _bone_world("chest")
	var yaw := deg_to_rad(10.0 * side)
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	number_label.position = chest + fwd * 0.215 + Vector3(0, 0.10, 0)
	number_label.rotation_degrees = Vector3(13, rad_to_deg(yaw), 0)
	_place_wrist(wrist_l, "leftLowerArm", "leftHand")
	_place_wrist(wrist_r, "rightLowerArm", "rightHand")
	shoe_l.position = Vector3(0.27, 0, 0.20)
	shoe_l.rotation_degrees = Vector3(0, 9, 0)
	shoe_r.position = Vector3(-0.27, 0, -0.16)
	shoe_r.rotation_degrees = Vector3(0, -9, 0)


func _place_wrist(w: MeshInstance3D, lower: String, hand: String) -> void:
	var hp := _bone_world(hand)
	var ep := _bone_world(lower)
	w.position = hp.lerp(ep, 0.22)
	var dir := (hp - ep).normalized()
	if dir.length() > 0.01 and absf(dir.dot(Vector3.UP)) < 0.98:
		w.basis = Basis(Quaternion(Vector3.UP, dir))


func _place_shoe(shoe: Node3D, foot: String, yaw_deg: float) -> void:
	var fp := _bone_world(foot)
	shoe.position = Vector3(fp.x, 0.0, fp.z + 0.01)
	shoe.rotation_degrees = Vector3(0, yaw_deg, 0)
