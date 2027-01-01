extends "res://view/runner_menus.gd"
## 视图层拆分：HUD/摄像头小窗/粒子特效/音频/飘字
var _cam_ui_key := ""
var _cam_ui_at_ms := 0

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
	p.amount = clampi(amount, 1, 64)  # 粒子预算上限，防异常参数拖垮 CPU 粒子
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
	var proto := _particle_mesh(size, c)
	p.mesh = proto.mesh
	p.material_override = proto.material_override
	proto.free()  # 原型节点不入树：旧写法每次爆发泄漏 2 个孤儿 MeshInstance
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
	var proto := _particle_mesh(0.034, Color(RunnerData.PALETTE["sky"], 0.30) if call("_is_future") else Color(RunnerData.PALETTE["cream"], 0.36))
	dust.mesh = proto.mesh
	dust.material_override = proto.material_override
	proto.free()
	dust.position = Vector3(0, 0.1, 2.55)
	dust.emitting = false
	add_child(dust)

func _build_ambient_particles() -> void:
	# 六技粒子增强：环境漂浮层——田园落叶/花粉，未来霓虹微尘。
	# 单个 CPUParticles 36 粒环绕玩家前方，低成本氛围层（分屏减半）
	var p := CPUParticles3D.new()
	p.amount = 18 if split_view else 36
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
	var c := Color(RunnerData.PALETTE["sky"], 0.75) if call("_is_future") else Color(RunnerData.PALETTE["dirt"], 0.85)
	var proto := _particle_mesh(0.045 if call("_is_future") else 0.055, c)
	p.mesh = proto.mesh
	p.material_override = proto.material_override
	proto.free()
	p.position = Vector3(0, 3.4, -11.0)
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)

func _fx_success(kind: String, amp := 1.0) -> void:
	var q := clampf(amp, 0.15, 1.0)
	var c: Color = call("_kind_color", kind)
	if kind in ["star_left", "star_right"]:
		# 摘星：金色大爆发 + 上升拖尾
		var x := -1.05 if kind == "star_left" else 1.05
		_burst(Vector3(x, 2.35, 2.2), RunnerData.PALETTE["star_gold"], int(34 * (0.4 + 0.6 * q)), 3.6, 0.032, 0.85)
		_burst(Vector3(x * 0.6, 1.7, 2.35), RunnerData.PALETTE["cream"], int(16 * (0.4 + 0.6 * q)), 1.4, 0.022,
			0.9, Vector3(0, 1.6, 0), 35.0, Vector3(0, 1, 0))
	else:
		_burst(Vector3(0, 1.35, 2.3), c, int(30 * (0.4 + 0.6 * q)), 3.4, 0.03, 0.75)
		_burst(Vector3(0, 1.35, 2.3), RunnerData.PALETTE["cream"], int(12 * (0.4 + 0.6 * q)), 2.2, 0.02, 0.55)
		if not call("_is_future"):  # 田园命中扬起落叶
			_burst(Vector3(0, 0.4, 2.35), RunnerData.PALETTE["dirt"], int(12 * (0.4 + 0.6 * q)), 2.0, 0.045,
				1.0, Vector3(0, -2.2, 0), 70.0, Vector3(0, 1, 0.3))

func _fx_fail() -> void:
	_burst(Vector3(0, 1.1, 2.3), RunnerData.PALETTE["squat_red"], 26, 3.8, 0.03, 0.75)
	_burst(Vector3(0, 0.5, 2.4), RunnerData.PALETTE["wood"], 14, 2.4, 0.035, 0.65)

func _fx_combo5() -> void:
	# 连击满 5：三色彩带（红/金/青）从人物两侧喷
	for i in range(3):
		var c: Color = [RunnerData.PALETTE["squat_red"], RunnerData.PALETTE["star_gold"], RunnerData.PALETTE["balance_teal"]][i]
		_burst(Vector3(-0.7 + i * 0.7, 1.9, 2.35), c, 18, 4.4, 0.026, 1.0,
			Vector3(0, -6.5, 0), 38.0, Vector3(-0.35 + i * 0.35, 1, 0))

func _fx_milestone() -> void:
	# 里程碑小烟花：前方上空三连爆
	for i in range(3):
		var c: Color = [RunnerData.PALETTE["star_gold"], RunnerData.PALETTE["sky"], RunnerData.PALETTE["dirt"]][i]
		_burst(Vector3(-2.2 + i * 2.2, 4.6 + (i % 2) * 0.8, -7.0), c, 30, 4.2, 0.04,
			1.15, Vector3(0, -3.2, 0))

func _fx_land() -> void:
	# 跳跃落地尘圈：扁平环向外扩
	_burst(Vector3(0, 0.12, 2.45), Color(RunnerData.PALETTE["dirt"], 0.75), 22, 2.6, 0.04,
		0.6, Vector3(0, -0.4, 0), 180.0, Vector3(0, 0.12, 0), 0.22)

# ---------- UI 动效（Tween） ----------
func _pop(ctrl: Control, peak := UIStyle.FEEDBACK_POP_SCALE, dur := UIStyle.FEEDBACK_POP_TIME) -> void:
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
	if split_view:
		return
	var bgm := AudioStreamPlayer.new()
	bgm_player = bgm
	var stream: AudioStreamOggVorbis = load("res://assets/audio/bgm_loop.ogg")
	stream.loop = true  # 16 小节分段编曲无缝循环（tools/make_runner_bgm.py）
	bgm.stream = stream
	call("_apply_audio_settings")
	add_child(bgm)
	bgm.play()

# 音效分层：主音效 + 泛音/低频垫层同时触发，听感更厚（layers=[[名,音高,音量],...]）
func play_sfx_layered(layers: Array) -> void:
	for layer in layers:
		play_sfx(layer[0], float(layer[1]), float(layer[2]))

var _sfx_cache := {}

func play_sfx(name: String, pitch := 1.0, vol_db := -6.0) -> void:
	if sfx_pool.is_empty() or not SFX.has(name):
		return
	var pl: AudioStreamPlayer = sfx_pool[sfx_idx % sfx_pool.size()]
	sfx_idx += 1
	if not _sfx_cache.has(name):
		_sfx_cache[name] = load(SFX[name])  # 流缓存：不再每次播放走资源路径查找
	pl.stream = _sfx_cache[name]
	pl.pitch_scale = pitch
	pl.volume_db = vol_db + call("_vol_db", sfx_volume) - (3.0 if split_view else 0.0)  # 设置音量 + 双人降 3dB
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
	var accent: Color = call("_player_accent")
	var hud_y := 46.0 if split_view else 32.0  # 提示整体下移，不贴顶挡远景
	var panel := PanelContainer.new()
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = float(UIStyle.SAFE_MARGIN)
	panel.offset_top = hud_y
	# v29 UI 一套化：白色圆角卡 + 玩家色底边（P1 蓝 / P2 橙）
	panel.add_theme_stylebox_override("panel", call("_white_card", accent, 18))
	layer.add_child(panel)
	hud_panel = panel
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	panel.add_child(vb)
	hud_score = Label.new()
	hud_score.add_theme_font_override("font", call("_ui_font"))
	hud_score.add_theme_font_size_override("font_size",
		UIStyle.SIZE_TITLE if split_view else UIStyle.SIZE_DISPLAY)
	hud_score.add_theme_color_override("font_color", RunnerData.PALETTE["slate"])
	hud_score.add_theme_color_override("font_outline_color", Color(1, 1, 1))
	hud_score.add_theme_constant_override("outline_size", 0)
	vb.add_child(hud_score)
	hud_lives = Label.new()
	hud_lives.add_theme_font_override("font", call("_ui_font"))
	hud_lives.add_theme_font_size_override("font_size", UIStyle.SIZE_BODY)
	hud_lives.add_theme_color_override("font_color", RunnerData.PALETTE["squat_red"])
	vb.add_child(hud_lives)
	hud_sub = Label.new()
	hud_sub.add_theme_font_override("font", call("_ui_font_regular"))
	hud_sub.add_theme_font_size_override("font_size", UIStyle.SIZE_SECONDARY)
	hud_sub.add_theme_color_override("font_color", RunnerData.PALETTE["slate"])
	vb.add_child(hud_sub)
	var panel2 := PanelContainer.new()
	# 右上角锚点 + 向左生长：贴着右边缘，宽度随文字自适应
	panel2.anchor_left = 1.0
	panel2.anchor_right = 1.0
	panel2.anchor_top = 0.0
	panel2.anchor_bottom = 0.0
	panel2.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel2.offset_left = -float(UIStyle.SAFE_MARGIN)
	panel2.offset_right = -float(UIStyle.SAFE_MARGIN)
	panel2.offset_top = hud_y
	panel2.add_theme_stylebox_override("panel", call("_white_card", accent, 16))
	layer.add_child(panel2)
	hud_next_panel = panel2
	hud_next = Label.new()
	hud_next.add_theme_font_override("font", call("_ui_font"))
	hud_next.add_theme_font_size_override("font_size",
		UIStyle.SIZE_BODY if split_view else UIStyle.SIZE_TITLE)
	hud_next.add_theme_color_override("font_color", RunnerData.PALETTE["slate"])
	panel2.add_child(hud_next)
	hud_popup = Label.new()
	hud_popup.add_theme_font_override("font", call("_ui_font"))
	hud_popup.add_theme_font_size_override("font_size", UIStyle.SIZE_DISPLAY)
	hud_popup.add_theme_color_override("font_color", RunnerData.PALETTE["star_gold"])
	hud_popup.add_theme_color_override("font_outline_color", RunnerData.PALETTE["slate"])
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
	if split_view:
		return
	cam_panel = PanelContainer.new()
	cam_panel.anchor_left = 1.0
	cam_panel.anchor_right = 1.0
	cam_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cam_panel.offset_left = -float(UIStyle.SAFE_MARGIN)
	cam_panel.offset_right = -float(UIStyle.SAFE_MARGIN)
	cam_panel.offset_top = 118.0
	cam_panel.add_theme_stylebox_override("panel", call("_white_card", call("_player_accent"), 14))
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
	cam_status.add_theme_font_override("font", call("_ui_font_regular"))
	cam_status.add_theme_font_size_override("font_size", UIStyle.SIZE_SECONDARY)
	cam_status.add_theme_color_override("font_color", RunnerData.PALETTE["slate"])
	row.add_child(cam_status)
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(150, 84)
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color(RunnerData.PALETTE["slate"], 0.95)
	fsb.set_corner_radius_all(10)
	frame.add_theme_stylebox_override("panel", fsb)
	frame.visible = false  # 未连接时折叠成状态胶囊，连接后才展开画面区
	cam_frame = frame
	vb.add_child(frame)
	var stick := Label.new()
	stick.text = "真人画面预留"
	stick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stick.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stick.add_theme_font_override("font", call("_ui_font_regular"))
	stick.add_theme_font_size_override("font_size", UIStyle.SIZE_CAPTION)
	stick.add_theme_color_override("font_color", RunnerData.PALETTE["horizon"])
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
	# 状态小窗 4Hz 更新且仅变化时写 UI：旧实现每帧新建 StyleBox + 写文本，
	# 60fps 下是纯浪费的分配与布局失效。
	var now_ms := Time.get_ticks_msec()
	if now_ms - _cam_ui_at_ms < 250:
		return
	_cam_ui_at_ms = now_ms
	var state := "disconnected" if perception == null else perception.conn_state()
	var override := PerceptionSupervisor.status_override()
	var text: String = override if override != "" and state == "disconnected" else str(CameraStatus.TEXTS.get(state, state))
	if state == "calibrating" and perception != null:
		var p := 1.0
		for i in range(perception.expected_players):
			p = minf(p, perception.calib_progress(i))
		text = "%s %d%%" % [text, int(p * 100)]
	var key := state + "|" + text
	if key == _cam_ui_key:
		return
	_cam_ui_key = key
	_set_cam_dot(CameraStatus.COLORS.get(state, Color.GRAY))
	cam_status.text = text
	if cam_frame != null:
		cam_frame.visible = state == "tracking"  # 连接后才展开画面区
	# 面板宽度随文案（不同状态文案长度不同）：右锚定 + 左偏移按最小宽度，
	# 否则长文案（未检测到人…）会越过窗口右缘被裁掉
	var cw := cam_panel.get_minimum_size().x
	cam_panel.offset_left = -float(UIStyle.SAFE_MARGIN) - cw
	cam_panel.offset_right = -float(UIStyle.SAFE_MARGIN)
	GameLog.info("perception", "摄像头状态：%s（%s）cw=%.1f rect=%s win=%s" % [text, state, cw,
		str(cam_panel.get_rect()), str(DisplayServer.window_get_size())])

func _show_popup(text: String, color: Color = Color(0, 0, 0, 0)) -> void:
	if color.a > 0.0:  # 判定类飘字按 UIStyle.feedback_color 分档；其余沿用默认金色
		hud_popup.add_theme_color_override("font_color", color)
	hud_popup.text = text
	hud_popup.reset_size()
	var w := hud_popup.size.x
	# 锚点居中（anchor 0.5）：偏移围绕画面中线，不随窗口宽度跑偏
	hud_popup.offset_left = -w * 0.5
	hud_popup.offset_right = w * 0.5
	hud_popup.offset_top = 316.0
	hud_popup.offset_bottom = 316.0
	hud_popup.modulate.a = 1.0
	popup_t = UIStyle.FEEDBACK_POPUP_DURATION
	_pop(hud_popup, UIStyle.FEEDBACK_POPUP_SCALE_FROM, UIStyle.FEEDBACK_POPUP_SCALE_TIME)


## ---- 角色表现（从 runner3d.gd 拆入，OpenSpec improve-game-experience 1.3）----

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


func _action_envelope(u: float) -> float:
	# 平滑包络：进出都用 smoothstep，无导数突变（旧 sin 包络起止有顿挫跳变）
	return smoothstep(0.0, 0.2, u) * (1.0 - smoothstep(0.8, 1.0, u))

func _jump_lift(u: float) -> float:
	# native 角色（KayKit/Quaternius 等）跳跃动画多半是原地动作，没有根位移，
	# 只在原地屈膝抬手 → 看不出「跳」。这里补一条显式腾空弧：0.62m 峰值。
	# u 0..0.12 蓄力贴地，0.12..0.86 抛物线腾空，之后落地。
	if u < 0.12:
		return 0.0
	var k := clampf((u - 0.12) / 0.74, 0.0, 1.0)
	return 0.62 * 4.0 * k * (1.0 - k)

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
	var jump_lift := 0.0
	if action_name != "":
		action_t += delta
		var u: float = clampf(action_t / 0.95, 0.0, 1.0)
		k = _action_envelope(u) * (0.45 + 0.55 * action_amp)
		match action_name:
			"mudpit":
				avatar.play_native(_native_anim("jump"))
				speed = 1.6
				jump_lift = _jump_lift(u)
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
	for fb in foot_blobs:
		fb.visible = true
	_ground_avatar(delta, true)  # native 动画自带地面，只防穿地不拉回腾空
	avatar.position.y += jump_lift  # 显式腾空弧（自带动画无根位移时补足「跳」的可见性）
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
		var k := _action_envelope(u) * (0.45 + 0.55 * action_amp)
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

func _ground_avatar(delta: float, anti_penetration_only := false) -> void:
	# 触地校正（IK-lite）：最低脚踝对齐该角色鞋底贴地时的脚踝高度
	# （MODEL_ANKLE_Y 逐角色实测，路面顶 y=0），防穿地/漂浮；
	# 双脚 AO 跟随脚掌、接触阴影随腾空高度变淡变小（扎实感）。
	# ground_offset 是相对 MODEL_Y_OFFSET 的修正量——旧版直接写
	# avatar.position.y = ground_offset 把模型偏移覆盖掉，KayKit 沉 0.16m。
	if avatar == null or avatar.skeleton == null:
		return
	var fl: Vector3 = avatar.foot_world_pos("left")
	var fr: Vector3 = avatar.foot_world_pos("right")
	var min_y := minf(fl.y, fr.y)
	var ankle: float = MODEL_ANKLE_Y[sel_idx]
	var target := ground_offset
	if anti_penetration_only or action_name == "mudpit":
		# native 动画/跳跃只防穿地，不把腾空拉回来；无穿地时回落到基准
		target = ground_offset + (ankle - min_y) if min_y < ankle else 0.0
	else:
		target = ground_offset + clampf(ankle - min_y, -ground_clamp, ground_clamp)
	target = clampf(target, -0.2, ground_clamp + 0.05)
	ground_offset = lerpf(ground_offset, target, clampf(delta * 14.0, 0.0, 1.0)) if delta > 0.0 else target
	# 平衡木/滑行板承托：人物站到木顶（0.69）/板面（0.08）上，不穿身不沉脚
	var lift := 0.08 if glide_t > 0.0 else 0.0
	for ob in obstacles:
		if ob.get_meta("kind") == "beam" and (ob.get_meta("cleared", false) or action_name == "beam"):
			var bz: float = ob.position.z
			if bz > -1.4 and bz < 6.0:
				var up := smoothstep(-1.4, 0.3, bz)
				var down := 1.0 - smoothstep(4.9, 6.0, bz)
				lift = maxf(lift, 0.69 * minf(up, down))
	avatar.position.y = MODEL_Y_OFFSET[sel_idx] + ground_offset + lift
	# 接触阴影：腾空越高越淡越大（物理直觉），落地最实
	var air: float = clampf((min_y - ankle) / 0.55, 0.0, 1.0)
	if player_ring != null:
		player_ring.position.x = avatar.position.x
	if blob_shadow != null:
		blob_shadow.position.x = avatar.position.x
		var rp: float = 1.0 + sin(t * 4.2) * 0.045  # 呼吸脉冲
		player_ring.scale = Vector3(rp, 1.0, rp)
	if blob_shadow != null:
		var bs: float = 1.0 + air * 0.45
		blob_shadow.scale = Vector3(bs, 1.0, bs)
		var bm := blob_shadow.material_override as StandardMaterial3D
		if bm != null:
			bm.albedo_color.a = lerpf(0.48, 0.20, air) * shadow_alpha_scale
	for i in range(foot_blobs.size()):
		var fp := fl if i == 0 else fr
		var fb := foot_blobs[i] as MeshInstance3D
		fb.position = Vector3(fp.x, 0.02, fp.z)
		var fh: float = clampf((fp.y - ankle) / 0.4, 0.0, 1.0)
		var fs: float = 1.0 + fh * 0.8
		fb.scale = Vector3(fs, 1.0, fs)
		var fm := fb.material_override as StandardMaterial3D
		if fm != null:
			fm.albedo_color.a = lerpf(0.42, 0.10, fh) * shadow_alpha_scale
	# 落脚扬尘与步频同相位：每半周期一次（旧版持续喷，像拖烟）
	if dust != null and state == "play":
		var phase := int(t * 1.42 * 2.0)
		if phase != _strike_phase:
			_strike_phase = phase
			if action_name in ["", "puddle"] or glide_t > 0.0:
				dust.restart()
