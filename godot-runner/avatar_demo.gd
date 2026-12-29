extends Node3D
## Avatar 镜像小样：模拟骨骼流驱动 VRM 模型。
## 时间线：站立 -> 举手挥手 -> 蹲 -> 扭腰 -> 跳 -> 站立
var avatar: Avatar
var t := 0.0

func _ready() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.3, 0.6, 0.95)
	sm.sky_horizon_color = Color(0.85, 0.92, 1.0)
	sm.ground_bottom_color = Color(0.4, 0.7, 0.4)
	sm.ground_horizon_color = Color(0.85, 0.92, 1.0)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -25, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(1.4, 1.5, 3.4)
	cam.fov = 42
	add_child(cam)
	cam.look_at(Vector3(0, 0.95, 0))
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.55, 0.82, 0.5)
	ground.material_override = gm
	add_child(ground)
	avatar = Avatar.new()
	add_child(avatar)
	avatar.load_model("res://assets/AvatarSample_A.vrm")
	# VRM 面向 +Z，旋转朝向镜头
	avatar.rotation_degrees.y = 0

func _process(delta: float) -> void:
	t += delta
	var pose := {}
	# 基础站立：手臂自然下垂（T-pose 旋转 Z）
	pose["leftUpperArm"] = Vector3(-72, 0, 0)
	pose["rightUpperArm"] = Vector3(-72, 0, 0)
	pose["leftLowerArm"] = Vector3(-8, 0, 0)
	pose["rightLowerArm"] = Vector3(-8, 0, 0)
	if t > 1.0 and t < 3.5:
		# 举右手挥手
		var k: float = min((t - 1.0) / 0.5, 1.0)
		pose["rightUpperArm"] = Vector3(lerpf(-72.0, -165.0, k), 0, 0)
		pose["rightLowerArm"] = Vector3(-8 + sin(t * 10.0) * 28.0 * k, 0, 0)
		pose["head"] = Vector3(0, sin(t * 2.0) * 10.0, 0)
	elif t >= 3.5 and t < 5.5:
		# 蹲下站起 x2
		var s: float = (sin((t - 3.5) * PI * 1.0) * 0.5 + 0.5)
		pose["hips_y"] = -0.42 * s
		pose["leftUpperLeg"] = Vector3(-95 * s, 0, 0)
		pose["rightUpperLeg"] = Vector3(-95 * s, 0, 0)
		pose["leftLowerLeg"] = Vector3(105 * s, 0, 0)
		pose["rightLowerLeg"] = Vector3(105 * s, 0, 0)
		pose["spine"] = Vector3(28 * s, 0, 0)
		pose["leftUpperArm"] = Vector3(-72 + 17 * s, 0, 0)
		pose["rightUpperArm"] = Vector3(-72 + 17 * s, 0, 0)
	elif t >= 5.5 and t < 7.5:
		# 扭腰 + 左右摆臂
		var w: float = sin((t - 5.5) * PI * 1.5)
		pose["spine"] = Vector3(0, w * 32, 0)
		pose["chest"] = Vector3(0, w * 18, 0)
		pose["leftUpperArm"] = Vector3(-72 + w * 45, 0, 0)
		pose["rightUpperArm"] = Vector3(-72 + w * 45, 0, 0)
	elif t >= 7.5 and t < 9.5:
		# 跳跃 x2：下蹲蓄力 -> 腾空举手
		var ph: float = fmod(t - 7.5, 1.0)
		if ph < 0.35:
			var s := ph / 0.35
			pose["hips_y"] = -0.3 * s
			pose["leftUpperLeg"] = Vector3(-70 * s, 0, 0)
			pose["rightUpperLeg"] = Vector3(-70 * s, 0, 0)
			pose["leftLowerLeg"] = Vector3(80 * s, 0, 0)
			pose["rightLowerLeg"] = Vector3(80 * s, 0, 0)
		else:
			var s := sin((ph - 0.35) / 0.65 * PI)
			pose["hips_y"] = 0.45 * s
			pose["leftUpperArm"] = Vector3(lerpf(-72.0, -165.0, s), 0, 0)
			pose["rightUpperArm"] = Vector3(lerpf(-72.0, -165.0, s), 0, 0)
			pose["leftLowerLeg"] = Vector3(35 * s, 0, 0)
			pose["rightLowerLeg"] = Vector3(35 * s, 0, 0)
	avatar.set_pose(pose)
	if t > 10.0:
		get_tree().quit()
