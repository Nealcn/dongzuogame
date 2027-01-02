extends "res://view/runner_scene.gd"
## 视图层拆分：菜单/设置/暂停/教学/流程 UI

func _load_settings() -> void:
	GameSettings.load_all()

func _save_settings() -> void:
	GameSettings.save_all()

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
		"自适应画质　◀ %s ▶" % ("开" if GameSettings.auto_quality else "关"),
		"关卡主题　◀ %s ▶" % ("未来赛道" if theme_choice == "future" else "田园"),
		"开发半速　◀ %s ▶" % ("开" if dev_slow else "关"),
		"镜像上身　◀ %d%% ▶" % GameSettings.mirror_upper,
		"镜像下身　◀ %d%% ▶" % GameSettings.mirror_lower,
		"摄像头自动启动　◀ %s ▶" % ("开" if GameSettings.perception_autostart else "关"),
		"手势导航　◀ %s ▶" % ("开" if GameSettings.gesture_nav else "关"),
		"骨骼反馈　◀ %s ▶" % ("开" if GameSettings.skeleton_feedback else "关"),
		"延迟校准　回车进入（当前 %d ms）" % GameSettings.latency_offset_ms,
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
			call("play_sfx", "coin", 1.0, -10.0)
		2:
			quality = clampi(quality + dir, 0, 2)
			adaptive.reset(quality)
			call("_apply_quality")
		3:
			GameSettings.auto_quality = not GameSettings.auto_quality
			if not GameSettings.auto_quality:
				adaptive.reset(quality)
			call("_apply_quality")
		4:
			theme_choice = "pastoral" if theme_choice == "future" else "future"
			_save_settings()
			_refresh_settings()
			if settings_return == "lobby":
				settings_reopen = true
				get_tree().reload_current_scene()
			return  # 暂停中改主题：回大厅后生效，不打断本局
		5:
			dev_slow = not dev_slow
			if not paused_game:
				call("_apply_dev_slow")
		6:
			GameSettings.mirror_upper = clampi(GameSettings.mirror_upper + dir * 10, 0, 100)
		7:
			GameSettings.mirror_lower = clampi(GameSettings.mirror_lower + dir * 10, 0, 100)
		8:
			PerceptionSupervisor.ensure(get_tree()).set_enabled(not GameSettings.perception_autostart)
		9:
			GameSettings.gesture_nav = not GameSettings.gesture_nav
		10:
			GameSettings.skeleton_feedback = not GameSettings.skeleton_feedback
	_save_settings()
	_refresh_settings()

func _settings_activate() -> void:
	match settings_idx:
		11:
			get_tree().change_scene_to_file("res://latency_calib.tscn")
		12:
			settings_body.text = "单人/P1：W跳 S蹲 Q左手 E右手\nF出拳 R单脚 T高抬腿 空格道具\n双人P2：↑跳 ↓蹲 1左手 2右手\n3出拳 4单脚 5高抬腿 回车道具\nEsc暂停 · F9半速 · F10画质\n摄像头版：做对应动作即可\n\n按任意方向键返回设置"
			settings_idx = 12
		13:
			_close_settings()
			if paused_game:
				_resume_game()
			if two_p_layer != null:
				call("_exit_two_player")
			_enter_state("tutorial")
		14:
			_close_settings()
		_:
			_settings_adjust(1)

func _build_overlay_panel(title: String, w: float, h: float) -> Array:
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(RunnerData.PALETTE["slate"], 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -w * 0.5; panel.offset_right = w * 0.5
	panel.offset_top = -h * 0.5; panel.offset_bottom = h * 0.5
	var sb := UIKit.stylebox(Color(1.0, 1.0, 1.0, 0.98), 28, RunnerData.PALETTE["sky"], 0, 34, false, 6)
	panel.add_theme_stylebox_override("panel", sb)
	layer.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	panel.add_child(vb)
	var t := UIKit.make_label(title, UIStyle.SIZE_DISPLAY, RunnerData.PALETTE["slate"],
		HORIZONTAL_ALIGNMENT_CENTER, call("_ui_font"))
	vb.add_child(t)
	var body := UIKit.make_label("", UIStyle.SIZE_BODY, RunnerData.PALETTE["slate"],
		HORIZONTAL_ALIGNMENT_CENTER, call("_ui_font_regular"))
	vb.add_child(body)
	var hint := UIKit.make_label("↑↓选择 · ←→调整 · 回车确认 · Esc返回",
		UIStyle.SIZE_SECONDARY, RunnerData.PALETTE["grass"],
		HORIZONTAL_ALIGNMENT_CENTER, call("_ui_font_regular"))
	vb.add_child(hint)
	layer.visible = false
	return [layer, body]

func _build_settings_pause_ui() -> void:
	if split_view:
		return
	var s := _build_overlay_panel("设置", 700, 680)
	settings_panel = s[0]
	settings_body = s[1]
	settings_body.add_theme_font_size_override("font_size", UIStyle.SIZE_BODY)
	var p := _build_overlay_panel(UIStyle.PAUSE_TITLE, 560, 520)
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
	call("_apply_dev_slow")
	if bgm_player != null:
		bgm_player.stream_paused = false

func _pause_activate() -> void:
	match pause_idx:
		0:
			_resume_game()
		1:
			_resume_game()
			if two_p_layer != null:
				call("_start_two_player")
			else:
				_enter_state("countdown")
		2:
			if pause_panel != null:
				pause_panel.visible = false
			_open_settings("pause")
		3:
			_resume_game()
			if two_p_layer != null:
				call("_exit_two_player")
			else:
				_enter_state("lobby")
			if theme_choice != theme:
				get_tree().reload_current_scene()  # 暂停中改的主题回大厅生效

func _build_flow_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)
	ui_panel = PanelContainer.new()
	ui_panel.anchor_left = 0.5; ui_panel.anchor_right = 0.5
	ui_panel.anchor_top = 0.5; ui_panel.anchor_bottom = 0.5
	ui_panel.offset_left = -320; ui_panel.offset_right = 320
	ui_panel.offset_top = -280; ui_panel.offset_bottom = 280
	var sb: StyleBoxFlat = call("_white_card", call("_player_accent"), 28)  # v29 白卡一套化
	sb.set_content_margin_all(24)
	ui_panel.add_theme_stylebox_override("panel", sb)
	ui_layer.add_child(ui_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	ui_panel.add_child(vb)
	ui_title = UIKit.make_label("", UIStyle.SIZE_DISPLAY, RunnerData.PALETTE["slate"],
		HORIZONTAL_ALIGNMENT_CENTER, call("_ui_font"))
	vb.add_child(ui_title)
	ui_body = UIKit.make_label("", UIStyle.SIZE_BODY, RunnerData.PALETTE["slate"],
		HORIZONTAL_ALIGNMENT_CENTER, call("_ui_font_regular"))
	vb.add_child(ui_body)
	ui_hint = UIKit.make_label("", UIStyle.SIZE_SECONDARY, RunnerData.PALETTE["slate"],
		HORIZONTAL_ALIGNMENT_CENTER, call("_ui_font_regular"))
	vb.add_child(ui_hint)
	ui_count = UIKit.make_label("", 180, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER,
		call("_ui_font"), 24, RunnerData.PALETTE["slate"])
	ui_count.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ui_layer.add_child(ui_count)
	# 新手引导提示条：顶部居中，不挡人物与障碍
	tutorial_panel = PanelContainer.new()
	tutorial_panel.anchor_left = 0.5; tutorial_panel.anchor_right = 0.5
	tutorial_panel.offset_left = -430; tutorial_panel.offset_right = 430
	tutorial_panel.offset_top = 28; tutorial_panel.offset_bottom = 168
	var tsb: StyleBoxFlat = call("_white_card", RunnerData.PALETTE["sky"], 24)
	tsb.set_content_margin_all(20)
	tutorial_panel.add_theme_stylebox_override("panel", tsb)
	tutorial_panel.visible = false
	ui_layer.add_child(tutorial_panel)
	tutorial_body = Label.new()
	tutorial_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tutorial_body.add_theme_font_override("font", call("_ui_font"))
	tutorial_body.add_theme_font_size_override("font_size", UIStyle.SIZE_TITLE)
	tutorial_body.add_theme_color_override("font_color", RunnerData.PALETTE["slate"])
	tutorial_panel.add_child(tutorial_body)

func _refresh_lobby_text() -> void:
	# 大厅减法：主界面只留「游戏名 + 最佳成绩 + 开始」；
	# 画质/半速/主题/键位都在 O 设置与 H 新手引导里，不再堆在大厅卡片上。
	ui_title.text = "音乐律动跟练" if game_choice == "rhythm" else "体感跑酷"
	ui_body.text = "最佳成绩  ★ %d   %dm" % [int(best.get("score", 0)), int(best.get("dist", 0))]
	ui_hint.text = "回车开始 · 1 单人 · 2 双人 · O 设置"
	# 大厅内容少了，面板收成紧凑高度（不再留一大片空白）
	ui_panel.offset_top = -118.0
	ui_panel.offset_bottom = 118.0

func _layout_ui_panel(left_side: bool) -> void:
	# 大厅/选人：面板靠左，右侧留给 Avatar（原居中 0.94 不透明面板把人物整个挡住）；
	# 结算：仍是居中面板（盖住跑道无妨）
	if left_side:
		ui_panel.anchor_left = 0.0; ui_panel.anchor_right = 0.0
		ui_panel.anchor_top = 0.5; ui_panel.anchor_bottom = 0.5
		ui_panel.offset_left = 44.0; ui_panel.offset_right = 604.0
		# 顶部上移 20px：内容最小高约 580，面板底须停在手势导航条（y=662）以上
		ui_panel.offset_top = -300.0; ui_panel.offset_bottom = 280.0
	else:
		ui_panel.anchor_left = 0.5; ui_panel.anchor_right = 0.5
		ui_panel.anchor_top = 0.5; ui_panel.anchor_bottom = 0.5
		ui_panel.offset_left = -320.0; ui_panel.offset_right = 320.0
		ui_panel.offset_top = -280.0; ui_panel.offset_bottom = 280.0

func _enter_state(st: String) -> void:
	if not _sm.go(st):
		return  # 非法转换拒绝（阶段4）
	state_t = 0.0
	ui_panel.visible = not split_view and st in ["lobby", "select", "result"]
	if ui_panel.visible:
		var left_side := st in ["lobby", "select"]
		_layout_ui_panel(left_side)
		ui_panel.pivot_offset = Vector2(280, 280) if left_side else Vector2(320, 280)
		ui_panel.scale = Vector2.ONE * 0.92
		var tw := create_tween()
		tw.tween_property(ui_panel, "scale", Vector2.ONE, 0.45) \
			.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		call("_pop", ui_hint, 1.06, 0.5)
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
		cam.position = call("_cam_play_pos")
		cam.rotation_degrees = Vector3(_cam_play_pitch(), 0, 0)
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
		ui_panel.offset_top = -160.0
		ui_panel.offset_bottom = 160.0
	elif st == "countdown":
		avatar.position.x = 0.0
		avatar.rotation_degrees.y = 180.0
		cam.position = call("_cam_play_pos")
		cam.rotation_degrees = Vector3(_cam_play_pitch(), 0, 0)
		call("_reset_run")
		# 倒计时阶段 HUD 已显示；下一个障碍预告由 _process 在出现时展开
		hud_score.text = "★ 0"
		hud_lives.text = "♥♥♥   连击 x0"
		hud_sub.text = "0m · 道具：无"
	if blob_shadow != null and st in ["lobby", "select", "countdown", "tutorial"]:
		blob_shadow.position.x = avatar.position.x
	if st == "result":
		if split_view:
			if dust != null:
				dust.emitting = false
			return
		call("_save_best")
		if not demo and not _profile_recorded:
			_profile_recorded = true
			ProfileStore.record_session("runner", play_seconds, session.kcal())
		ui_title.text = "本局结算"
		ui_hint.text = "回车再来一局 · Esc 回大厅"
		call("play_sfx", "milestone", 1.0, -6.0)
		call("_fx_milestone")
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
	# 只展示当前教学障碍（同种只取第一个），放在人物前方
	var shown := false
	for ob in obstacles:
		ob.visible = ob.get_meta("kind") == kind and not shown
		if ob.visible:
			shown = true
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
		call("_show_popup", "成功！")
		call("_fx_success", kind)
		call("play_sfx", "success", 1.0, -8.0)
		call("play_sfx", "coin", 1.0, -12.0)
	else:
		tutorial_msg = "不对哦，再试一次"
		call("_show_popup", "再试一次")
		call("play_sfx", "fail", 1.0, -10.0)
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

