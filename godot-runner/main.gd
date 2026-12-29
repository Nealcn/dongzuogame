extends Node3D
var t := 0.0
var movers: Array = []
var player: Node3D
var arm_l: Node3D
var arm_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var body: Node3D
var jump_t := -1.0
var squat_t := -1.0

func mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m

func box(parent: Node3D, size: Vector3, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat(c)
	mi.position = pos
	parent.add_child(mi)
	return mi

func ball(parent: Node3D, r: float, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2
	mi.mesh = s
	mi.material_override = mat(c)
	mi.position = pos
	parent.add_child(mi)
	return mi

func cone(parent: Node3D, r: float, h: float, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := CylinderMesh.new()
	s.top_radius = 0.0
	s.bottom_radius = r
	s.height = h
	mi.mesh = s
	mi.material_override = mat(c)
	mi.position = pos
	parent.add_child(mi)
	return mi

func _ready() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.25, 0.55, 0.95)
	sm.sky_horizon_color = Color(0.75, 0.88, 1.0)
	sm.ground_bottom_color = Color(0.35, 0.65, 0.35)
	sm.ground_horizon_color = Color(0.75, 0.88, 1.0)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.ambient_light_energy = 0.45
	env.background_energy_multiplier = 0.85
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.2
	add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 3.4, 7.5)
	cam.rotation_degrees = Vector3(-14, 0, 0)
	cam.fov = 60
	add_child(cam)
	# 地面与道路
	box(self, Vector3(120, 0.1, 160), Vector3(0, -0.06, -60), Color(0.42, 0.78, 0.38))
	for i in range(40):
		var seg := Node3D.new()
		seg.position.z = -i * 4.0
		add_child(seg)
		box(seg, Vector3(3.6, 0.08, 4.0), Vector3(0, 0.0, 0),
			Color(0.93, 0.82, 0.62) if i % 2 == 0 else Color(0.88, 0.76, 0.55))
		movers.append(seg)
	# 路边树木/旗帜
	for i in range(28):
		for side in [-1, 1]:
			var tr := Node3D.new()
			tr.position = Vector3(side * randf_range(3.2, 6.5), 0, -i * 6.0 - randf_range(0, 3))
			add_child(tr)
			if i % 3 == 2:
				box(tr, Vector3(0.08, 2.6, 0.08), Vector3(0, 1.3, 0), Color(0.6, 0.6, 0.65))
				box(tr, Vector3(0.9, 0.35, 0.04), Vector3(0.45 * -side, 2.35, 0),
					[Color(0.95, 0.4, 0.35), Color(0.98, 0.8, 0.3), Color(0.35, 0.7, 0.95)][i % 3])
			elif i % 2 == 0:
				box(tr, Vector3(0.28, 1.2, 0.28), Vector3(0, 0.6, 0), Color(0.5, 0.35, 0.22))
				ball(tr, 1.05, Vector3(0, 2.0, 0), Color(0.25, 0.68, 0.32))
				ball(tr, 0.7, Vector3(0.6, 1.5, 0.2), Color(0.32, 0.75, 0.36))
			else:
				box(tr, Vector3(0.24, 0.8, 0.24), Vector3(0, 0.4, 0), Color(0.45, 0.32, 0.2))
				cone(tr, 1.0, 2.6, Vector3(0, 2.0, 0), Color(0.16, 0.55, 0.38))
			movers.append(tr)
	# 远山
	for i in range(7):
		cone(self, randf_range(14, 24), randf_range(10, 18),
			Vector3(-55 + i * 18, 4, -95), Color(0.45, 0.68, 0.78))
	# 障碍：跨栏/横杆/砖墙/金星
	var kinds := ["hurdle", "bar", "brick", "star", "hurdle", "bar"]
	for i in range(kinds.size()):
		var ob := Node3D.new()
		ob.position.z = -22.0 - i * 20.0
		add_child(ob)
		match kinds[i]:
			"hurdle":
				box(ob, Vector3(2.6, 0.18, 0.18), Vector3(0, 0.95, 0), Color(0.95, 0.45, 0.2))
				box(ob, Vector3(0.14, 0.95, 0.14), Vector3(-1.15, 0.48, 0), Color(0.9, 0.9, 0.92))
				box(ob, Vector3(0.14, 0.95, 0.14), Vector3(1.15, 0.48, 0), Color(0.9, 0.9, 0.92))
			"bar":
				box(ob, Vector3(2.8, 0.22, 0.22), Vector3(0, 1.75, 0), Color(0.9, 0.3, 0.25))
				box(ob, Vector3(0.16, 1.9, 0.16), Vector3(-1.3, 0.95, 0), Color(0.55, 0.4, 0.28))
				box(ob, Vector3(0.16, 1.9, 0.16), Vector3(1.3, 0.95, 0), Color(0.55, 0.4, 0.28))
			"brick":
				box(ob, Vector3(2.4, 1.9, 0.4), Vector3(0, 0.95, 0), Color(0.75, 0.36, 0.28))
				box(ob, Vector3(2.4, 0.12, 0.44), Vector3(0, 0.65, 0), Color(0.6, 0.28, 0.22))
				box(ob, Vector3(2.4, 0.12, 0.44), Vector3(0, 1.25, 0), Color(0.6, 0.28, 0.22))
			"star":
				var st := ball(ob, 0.55, Vector3(0, 2.3, 0), Color(1.0, 0.82, 0.2))
				st.scale = Vector3(1, 1, 0.35)
		movers.append(ob)
	_build_player()

func _build_player() -> void:
	player = Node3D.new()
	player.position = Vector3(0, 0, 2.2)
	add_child(player)
	body = Node3D.new()
	player.add_child(body)
	# 躯干/头/帽（背影）
	box(body, Vector3(0.62, 0.75, 0.38), Vector3(0, 1.25, 0), Color(0.98, 0.52, 0.12))
	box(body, Vector3(0.56, 0.42, 0.36), Vector3(0, 0.72, 0), Color(0.15, 0.15, 0.2))
	ball(body, 0.34, Vector3(0, 1.98, 0), Color(0.98, 0.8, 0.64))
	var cap := ball(body, 0.37, Vector3(0, 2.08, 0.03), Color(0.9, 0.16, 0.14))
	cap.scale = Vector3(1, 0.72, 1)
	box(body, Vector3(0.5, 0.07, 0.42), Vector3(0, 2.02, 0.42), Color(0.9, 0.16, 0.14))
	arm_l = Node3D.new(); arm_l.position = Vector3(-0.4, 1.55, 0); body.add_child(arm_l)
	arm_r = Node3D.new(); arm_r.position = Vector3(0.4, 1.55, 0); body.add_child(arm_r)
	box(arm_l, Vector3(0.2, 0.68, 0.2), Vector3(0, -0.32, 0), Color(0.98, 0.8, 0.64))
	box(arm_r, Vector3(0.2, 0.68, 0.2), Vector3(0, -0.32, 0), Color(0.98, 0.8, 0.64))
	leg_l = Node3D.new(); leg_l.position = Vector3(-0.18, 0.55, 0); body.add_child(leg_l)
	leg_r = Node3D.new(); leg_r.position = Vector3(0.18, 0.55, 0); body.add_child(leg_r)
	box(leg_l, Vector3(0.24, 0.62, 0.24), Vector3(0, -0.3, 0), Color(0.98, 0.8, 0.64))
	box(leg_r, Vector3(0.24, 0.62, 0.24), Vector3(0, -0.3, 0), Color(0.98, 0.8, 0.64))
	box(leg_l, Vector3(0.26, 0.14, 0.42), Vector3(0, -0.58, -0.06), Color(0.95, 0.95, 0.97))
	box(leg_r, Vector3(0.26, 0.14, 0.42), Vector3(0, -0.58, -0.06), Color(0.95, 0.95, 0.97))

func _process(delta: float) -> void:
	t += delta
	var speed := 8.0
	for m in movers:
		m.position.z += speed * delta
		if m.position.z > 14:
			m.position.z -= 160.0
	# 自动演示：周期跳/蹲
	var cyc := fmod(t, 6.0)
	if cyc > 2.2 and cyc < 2.3 and jump_t < 0:
		jump_t = 0.0
	if cyc > 5.2 and cyc < 5.3 and squat_t < 0:
		squat_t = 0.0
	var y: float = abs(sin(t * 9.0)) * 0.09
	if jump_t >= 0:
		jump_t += delta
		y += sin(min(jump_t / 0.75, 1.0) * PI) * 1.15
		if jump_t > 0.75:
			jump_t = -1.0
	var squash := 1.0
	if squat_t >= 0:
		squat_t += delta
		squash = 1.0 - sin(min(squat_t / 0.8, 1.0) * PI) * 0.32
		if squat_t > 0.8:
			squat_t = -1.0
	player.position.y = y
	body.scale.y = squash
	var swing := sin(t * 9.0) * 0.85
	arm_l.rotation.x = swing
	arm_r.rotation.x = -swing
	leg_l.rotation.x = -swing
	leg_r.rotation.x = swing
	body.rotation.z = sin(t * 9.0) * 0.05
	if t > 13.0:
		get_tree().quit()
