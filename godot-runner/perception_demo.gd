extends Node3D
## 感知联调场景：UDP 骨骼流驱动 Avatar 镜像，HUD 显示帧数与最近事件。
var avatar: Avatar
var client: Node
var hud: Label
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
	client = preload("res://perception_client.gd").new()
	add_child(client)
	client.attach(avatar)
	client.start_tcp()
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(24, 18)
	hud.add_theme_font_size_override("font_size", 30)
	hud.add_theme_color_override("font_color", Color(0.08, 0.16, 0.3))
	layer.add_child(hud)

func _process(delta: float) -> void:
	t += delta
	hud.text = "感知联调 UDP:9527  帧:%d  事件:%s" % [client.frames_received, client.last_event]
	if t > 7.0:
		print("DEMO DONE frames=", client.frames_received)
		get_tree().quit()
