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
	var proto := _particle_mesh(0.034, Color(0.45, 0.75, 1.0, 0.30) if call("_is_future") else Color(0.92, 0.80, 0.60, 0.36))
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
	var c := Color(0.45, 0.85, 1.0, 0.75) if call("_is_future") else Color(0.62, 0.88, 0.42, 0.85)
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
		_burst(Vector3(x, 2.35, 2.2), Color(1.0, 0.82, 0.2), int(34 * (0.4 + 0.6 * q)), 3.6, 0.032, 0.85)
		_burst(Vector3(x * 0.6, 1.7, 2.35), Color(1.0, 0.92, 0.5), int(16 * (0.4 + 0.6 * q)), 1.4, 0.022,
			0.9, Vector3(0, 1.6, 0), 35.0, Vector3(0, 1, 0))
	else:
		_burst(Vector3(0, 1.35, 2.3), c, int(30 * (0.4 + 0.6 * q)), 3.4, 0.03, 0.75)
		_burst(Vector3(0, 1.35, 2.3), Color(1, 0.98, 0.9), int(12 * (0.4 + 0.6 * q)), 2.2, 0.02, 0.55)
		if not call("_is_future"):  # 田园命中扬起落叶
			_burst(Vector3(0, 0.4, 2.35), Color(0.55, 0.85, 0.38), int(12 * (0.4 + 0.6 * q)), 2.0, 0.045,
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
	panel.offset_left = 18.0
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
	hud_score.add_theme_color_override("font_color", Color(0.13, 0.22, 0.38))
	hud_score.add_theme_color_override("font_outline_color", Color(1, 1, 1))
	hud_score.add_theme_constant_override("outline_size", 0)
	vb.add_child(hud_score)
	hud_lives = Label.new()
	hud_lives.add_theme_font_override("font", call("_ui_font"))
	hud_lives.add_theme_font_size_override("font_size", UIStyle.SIZE_BODY)
	hud_lives.add_theme_color_override("font_color", Color(0.85, 0.25, 0.3))
	vb.add_child(hud_lives)
	hud_sub = Label.new()
	hud_sub.add_theme_font_override("font", call("_ui_font_regular"))
	hud_sub.add_theme_font_size_override("font_size", UIStyle.SIZE_SECONDARY)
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
	panel2.add_theme_stylebox_override("panel", call("_white_card", accent, 16))
	layer.add_child(panel2)
	hud_next_panel = panel2
	hud_next = Label.new()
	hud_next.add_theme_font_override("font", call("_ui_font"))
	hud_next.add_theme_font_size_override("font_size",
		UIStyle.SIZE_BODY if split_view else UIStyle.SIZE_TITLE)
	hud_next.add_theme_color_override("font_color", Color(0.35, 0.24, 0.14))
	panel2.add_child(hud_next)
	hud_popup = Label.new()
	hud_popup.add_theme_font_override("font", call("_ui_font"))
	hud_popup.add_theme_font_size_override("font_size", UIStyle.SIZE_DISPLAY)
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
	if split_view:
		return
	cam_panel = PanelContainer.new()
	cam_panel.anchor_left = 1.0
	cam_panel.anchor_right = 1.0
	cam_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cam_panel.offset_left = -18.0
	cam_panel.offset_right = -18.0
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
	cam_status.add_theme_color_override("font_color", Color(0.25, 0.35, 0.48))
	row.add_child(cam_status)
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(150, 84)
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color(0.08, 0.14, 0.26, 0.95)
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
	cam_panel.offset_left = -18.0 - cw
	cam_panel.offset_right = -18.0
	GameLog.info("perception", "摄像头状态：%s（%s）cw=%.1f rect=%s win=%s" % [text, state, cw,
		str(cam_panel.get_rect()), str(DisplayServer.window_get_size())])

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

