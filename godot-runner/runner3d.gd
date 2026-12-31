class_name RunnerView
extends "res://view/runner_hud_fx.gd"
## 跑酷主脚本（视图层拆分后只做协调）：主循环/Avatar 动画/动作入口/输入/双人委托
## 场景生成 view/runner_scene.gd，菜单教学 view/runner_menus.gd，HUD特效 view/runner_hud_fx.gd

func _apply_dev_slow() -> void:
	Engine.time_scale = 0.5 if dev_slow else 1.0

func _toggle_dev_slow() -> void:
	dev_slow = not dev_slow
	_apply_dev_slow()
	if state == "lobby":
		_refresh_lobby_text()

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

func _pick_item_candidate() -> String:
	if demo and not demo_item_queue.is_empty():
		return demo_item_queue.pop_front()
	var keys := ITEM_NAMES.keys()
	return keys[rng.randi() % keys.size()]

func _grant_item() -> void:
	session.grant_item(_pick_item_candidate)

func _on_item_granted(result: Dictionary) -> void:
	if not result["granted"]:
		_show_popup("道具已满 +20")
		return
	_show_popup("得到道具：" + ITEM_NAMES[result["item"]])
	play_sfx("coin", 1.25, -8.0)
	if demo:
		item_use_t = 0.9  # 演示自动使用，展示道具互扔

func _use_item() -> void:
	if item == "" or state != "play":
		return
	item_use_t = -1.0
	session.use_item()

func _on_item_used(used: String) -> void:
	match used:
		"glide":
			glide_board.visible = true
			_show_popup("滑行路！加速")
			_burst(Vector3(0, 0.5, 2.4), Color(0.3, 0.85, 0.95), 26, 3.4, 0.03, 0.8)
			play_sfx("star", 1.3, -6.0)
		"attack":
			_show_popup("给对方加砖墙！")
			play_sfx("punch", 0.9, -4.0)
			if peer != null:
				peer.receive_attack()
		"shield":
			_show_popup("护盾开启")
			_burst(Vector3(0, 1.2, 2.4), Color(0.45, 0.8, 1.0), 24, 2.6, 0.03, 0.8)
			play_sfx("success", 1.2, -8.0)
		"double":
			_show_popup("双倍分 30 秒！")
			_fx_combo5()
			play_sfx("combo", 1.15, -6.0)

func _on_milestone_reached(meters: int) -> void:
	play_sfx_layered([["milestone", 1.0, -8.0], ["combo", 1.25, -12.0],
		["star", 1.5, -14.0]])
	_fx_milestone()
	_show_popup("%d 米！" % meters)

func _on_obstacle_resolved(result: Dictionary) -> void:
	if not result["success"]:
		if result["shield_blocked"]:
			_show_popup("护盾抵挡！")
			_burst(Vector3(0, 1.2, 2.4), Color(0.45, 0.8, 1.0), 30, 3.6, 0.032, 0.8)
			play_sfx("success", 0.8, -6.0)
		else:
			shake = 1.0
			flash = 1.0
			_show_popup("撞上了！")
			_fx_fail()
			play_sfx("hit", 0.9, -2.0)
			play_sfx("fail", 1.0, -8.0)
		return
	if result["grant_eligible"]:
		_grant_item()
	_show_popup("+%d" % int(result["gain"]))
	_fx_success(result["kind"], action_amp)
	if amp_from_camera:
		_show_popup(quality_text(action_amp))
	_pop(hud_panel, 1.1)
	play_sfx_layered([["success", 1.0 + combo * 0.04, -8.0],
		["coin", 1.0 + combo * 0.03, -12.0],
		["star", 2.0 + combo * 0.04, -18.0]])  # 主音+金币+高八度闪光三层
	if result["combo_milestone"]:
		play_sfx("combo", 1.0, -6.0)
		_fx_combo5()
		_show_popup("连击 x%d！" % combo)

func receive_attack() -> void:
	# 对方道具：在自己跑道前方加一块砖墙，避开现有障碍保证间距可通过
	var zs: Array = []
	for ob in obstacles:
		if not ob.get_meta("done"):
			zs.append(ob.position.z)
	var z := JudgementSystemScript.attack_z(zs)
	_spawn_obstacle("brick", z)
	obstacles[obstacles.size() - 1].set_meta("extra", true)
	_show_popup("对方加了砖墙！")
	play_sfx("hit", 1.1, -6.0)

func _item_hud_text() -> String:
	var key_hint := "空格" if player_id == 0 else "回车"
	var txt: String = "道具：" + (ITEM_NAMES[item] + " [" + key_hint + "]" if item != "" else "无")
	if shield:
		txt += " · 护盾"
	if double_t > 0:
		txt += " · 双倍%ds" % int(ceil(double_t))
	if glide_t > 0:
		txt += " · 滑行%ds" % int(ceil(glide_t))
	return txt

func _process(delta: float) -> void:
	if gesture != null:
		gesture.set_active(state in ["lobby", "select"] and not settings_open
			and not paused_game and two_p_layer == null)
	_sync_router_session()
	_adaptive_tick()
	# 镜像只在单人游玩/教学/倒计时覆盖程序姿态；大厅选人保持待机展示，
	# 双人主实例 Avatar 非 P1 本体，暂不镜像（双人骨骼分离待联调）
	if perception != null:
		perception.mirror_active = two_p_layer != null or state in ["play", "tutorial", "countdown"]
	_update_cam_window()
	DevHarness.dev_observe(self, delta)
	if record_v20 and not split_view:
		DevHarness.v20_tick(self)
	if record_v22 and not split_view and state == "lobby":
		# v22 录制：大厅展示游戏选择 -> 切到律动 -> 进入律动场景自动演示
		if v22_stage == 0 and state_t > 0.9:
			v22_stage = 1
			game_choice = "rhythm"
			_refresh_lobby_text()
		elif v22_stage == 1 and state_t > 1.8:
			v22_stage = 2
			get_tree().change_scene_to_file("res://rhythm.tscn")
			return
	if paused_game:
		return  # 时间已冻结（time_scale=0），只等菜单输入
	if two_p_layer != null:
		_process_two_player(delta)
		return
	if freeze_pose != "":
		if freeze_frames == 0:
			ui_panel.visible = false
		if freeze_frames == 0 and not debug_side:
			avatar.position.x = 0.0  # 冻结审计居中（大厅 x=1.15 让面板）
			avatar.rotation_degrees.y = 180.0
			cam.position = _cam_play_pos()
			cam.rotation_degrees = Vector3(_cam_play_pitch(), 0, 0)
			for i in range(obstacles.size()):
				obstacles[i].position.z = -30.0 - i * 13.0
			for ob in obstacles:  # 审计截图：同 kind 障碍摆到 freeze_z（默认 -6，--freeze-z 贴近人物）
				if ob.get_meta("kind") == freeze_pose:
					ob.position.z = freeze_z
					break
		if debug_side:
			avatar.rotation_degrees.y = 90.0
		t = 0.09
		if freeze_pose == "idle":
			avatar.rotation_degrees.y = 0.0
			cam.position = Vector3(0, 1.9, 6.4)
			cam.rotation_degrees = Vector3(-6, 0, 0)
			if MODEL_NATIVE[sel_idx]:
				avatar.play_native(_native_anim("idle"), 0.0)
				avatar.advance_native(0.4)
			else:
				_apply_idle_pose(0.0)
		else:
			if freeze_pose != "run":
				action_name = freeze_pose
				action_t = 0.425
			_update_avatar(0.0)
		if debug_vec.x < 900.0:
			avatar.set_pose({"leftUpperArm": debug_vec, "rightUpperArm": debug_vec,
				"leftLowerArm": Vector3.ZERO, "rightLowerArm": Vector3.ZERO})
		elif debug_arm < 900.0:
			var dp := {}
			var v := Vector3(78, 0, 0) if debug_axis != 0 else Vector3.ZERO
			v[debug_axis] = debug_arm
			dp["leftUpperArm"] = v
			dp["rightUpperArm"] = v
			if debug_elbow < 900.0:
				var ev := Vector3.ZERO
				ev[debug_axis] = debug_elbow
				dp["leftLowerArm"] = ev
				dp["rightLowerArm"] = ev
			avatar.set_pose(dp)
		hud_score.text = "★ 128"
		hud_lives.text = "♥♥♥   连击 x3"
		hud_sub.text = "86m · 道具：无"
		hud_next.text = "下一个：" + LABELS.get(freeze_pose, "—")
		freeze_frames += 1
		if freeze_frames > 12:
			get_tree().quit()
		return
	state_t += delta
	if state != "play":
		if dust != null:
			dust.emitting = false
		t += delta
		if state == "tutorial":
			if popup_t > 0:
				popup_t -= delta
				hud_popup.position.y -= delta * 55
				hud_popup.modulate.a = clamp(popup_t / 0.9, 0, 1)
			for st2 in star_spins:
				(st2 as Node3D).rotation.z += delta * 2.2
			if action_name != "":
				_update_avatar(delta)
			elif MODEL_NATIVE[sel_idx]:
				avatar.play_native(_native_anim("idle"))
				avatar.advance_native(delta)
				avatar.position.y = MODEL_Y_OFFSET[sel_idx]
				_ground_avatar(delta, true)
			else:
				_apply_idle_pose(delta)
			if tutorial_wait > 0.0:
				tutorial_wait -= delta
				if tutorial_wait <= 0.0:
					tutorial_idx += 1
					tutorial_msg = ""
					if tutorial_idx >= TUTORIAL_KINDS.size():
						_tutorial_refresh()
						_tutorial_finish()
					else:
						_tutorial_refresh()
			return
		# 非游戏状态：人物待机呼吸/轻摆，场景静止；下半身修正为自然站立
		if MODEL_NATIVE[sel_idx]:
			avatar.play_native(_native_anim("idle"))
			avatar.advance_native(delta)
			avatar.position.y = MODEL_Y_OFFSET[sel_idx]
			_ground_avatar(delta, true)
		else:
			_apply_idle_pose(delta)
		if state == "countdown":
			var n := 3 - int(state_t)
			var txt := str(n) if n > 0 else "GO!"
			if txt != last_count_text:
				last_count_text = txt
				ui_count.text = txt
				ui_count.pivot_offset = ui_count.size * 0.5
				ui_count.scale = Vector2.ONE * 1.7
				ui_count.modulate.a = 0.0
				var tw := create_tween().set_parallel(true)
				tw.tween_property(ui_count, "scale", Vector2.ONE, 0.42) \
					.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				tw.tween_property(ui_count, "modulate:a", 1.0, 0.18)
			if state_t >= 3.6:
				_enter_state("play")
		if demo and not split_view and not record_v22:
			if state == "lobby" and state_t > 2.2:
				_enter_state("select")
			elif state == "select" and state_t > 2.0:
				if mode_2p:
					_start_two_player()  # 演示流程也要走真实双人入口（原来 --demo2p 实际跑成单人）
				else:
					_enter_state("countdown")
			elif state == "result" and state_t > 3.5:
				get_tree().quit()
		return
	t += delta
	if session.tick_timers(delta):
		glide_board.visible = false
	if demo and item != "" and item_use_t > 0.0:
		item_use_t -= delta
		if item_use_t <= 0.0:
			_use_item()
	play_seconds += delta
	var speed_now: float = session.advance_distance(delta)
	if _mover_wrap.size() != movers.size():
		# 平行缓存重建（道具加障碍/重置移除后尺寸变化触发，平时零成本）
		_mover_wrap.resize(movers.size())
		_mover_is_ob.resize(movers.size())
		for i in range(movers.size()):
			_mover_wrap[i] = float(movers[i].get_meta("wrap", 168.0))
			_mover_is_ob[i] = 1 if movers[i].get_meta("is_obstacle", false) else 0
	var to_remove: Array = []
	for i in range(movers.size()):
		var m: Node3D = movers[i]
		m.position.z += speed_now * delta
		if m.position.z > 16.0:
			if m.get_meta("extra", false):
				to_remove.append(i)  # 道具加的障碍一次性，用完移除不循环
				continue
			m.position.z -= _mover_wrap[i]
			if _mover_is_ob[i] == 1:
				for bn in m.get_meta("body_nodes", []):
					(bn as Node3D).visible = true
				m.set_meta("done", false)
				m.set_meta("triggered", false)
				m.set_meta("cleared", false)
	_update_batches()
	for i in range(to_remove.size() - 1, -1, -1):
		var idx: int = to_remove[i]
		var m2: Node3D = movers[idx]
		movers.remove_at(idx)
		_mover_wrap.remove_at(idx)
		_mover_is_ob.remove_at(idx)
		obstacles.erase(m2)
		m2.queue_free()
	# 障碍判定与自动演示
	var next_ob: Node3D = null
	for ob in obstacles:  # 先定最近障碍，标签只留它一个（v29）
		if not ob.get_meta("done") and (next_ob == null or ob.position.z > next_ob.position.z):
			next_ob = ob
	for ob in obstacles:
		# 穿模修复：砖墙/金星/失败平衡木在贴近人物（z>2.0，人物 z=2.4）时消失，
		# 不穿过人物与镜头；平衡木成功则人物在木上通过不隐藏
		if ob.position.z > 2.0:
			var ob_kind: String = ob.get_meta("kind")
			if ob_kind in ["brick", "star_left", "star_right"] or \
					(ob_kind == "beam" and not ob.get_meta("cleared", false) and glide_t <= 0.0):
				for bn in ob.get_meta("body_nodes", []):
					(bn as Node3D).visible = false
		if ob.get_meta("done"):
			continue
		var z: float = ob.position.z
		if glide_t > 0.0 and JudgementSystemScript.glide_auto_clear(z):
			ob.set_meta("cleared", true)  # 滑行路期间自动通过
		if z > -2.7 and z < -1.9 and action_name == "" and not ob.get_meta("triggered"):
			ob.set_meta("triggered", true)
			resolved += 1
			if demo:
				var fail_set: Array = [4, 5, 6]
				if split_view:
					fail_set = [5] if player_id == 0 else [4, 6]
				var will_fail: bool = resolved in fail_set  # 演示失败改到出拳/单脚/高抬腿，下蹲成功展示
				ob.set_meta("will_fail", will_fail)
				if not will_fail and glide_t <= 0.0:
					_do_action(ob.get_meta("kind"))
			else:
				ob.set_meta("will_fail", not ob.get_meta("cleared", false))
		if z >= JudgementSystemScript.WINDOW_MAX_Z:
			ob.set_meta("done", true)
			session.resolve_obstacle(ob.get_meta("kind"),
				ob.get_meta("cleared", false), demo,
				ob.get_meta("will_fail", false), action_name != "")
	if next_ob != null and next_ob.get_meta("kind") != last_next_kind:
		hud_next_panel.visible = true
		hud_next.text = "下一个：" + LABELS[next_ob.get_meta("kind")]
		hud_next.add_theme_color_override("font_color",
			_kind_color(next_ob.get_meta("kind")).darkened(0.25))
		var next_w := hud_next_panel.get_minimum_size().x
		hud_next_panel.offset_left = -18.0 - next_w
		hud_next_panel.offset_right = -18.0
		if true:
			last_next_kind = next_ob.get_meta("kind")
			# 预告条淡入 + 轻弹（锚点布局下不再做像素位移）
			hud_next_panel.modulate.a = 0.0
			_pop(hud_next_panel, 1.06, 0.28)
			var tw := create_tween()
			tw.tween_property(hud_next_panel, "modulate:a", 1.0, 0.22)
	elif next_ob == null:
		# 没有下一个障碍时隐藏预告条（旧实现写「下一个：跑步」的兜底文案，语义为空）
		last_next_kind = ""
		if hud_next_panel.visible:
			hud_next_panel.visible = false
		if hud_next.text != "":
			hud_next.text = ""
	# HUD 仅变化时写文本/主题：每帧写 Label 会反复失效布局与文本整形
	var score_text := "★ %d" % score
	if hud_score.text != score_text:
		hud_score.text = score_text
	var lives_text := "%s   连击 x%d%s" % ["♥".repeat(max(lives, 0)), combo,
		" · 半速" if dev_slow else ""]
	if hud_lives.text != lives_text:
		hud_lives.text = lives_text
		hud_lives.add_theme_color_override("font_color",
			Color(0.9, 0.55, 0.05) if combo >= 5 else Color(0.85, 0.25, 0.3))
	var sub_text := "%dm · %s" % [int(dist), _item_hud_text()]
	if hud_sub.text != sub_text:
		hud_sub.text = sub_text
	if popup_t > 0:
		popup_t -= delta
		hud_popup.position.y -= delta * 55
		hud_popup.modulate.a = clamp(popup_t / 0.9, 0, 1)
	# 震屏与红闪
	shake = max(0.0, shake - delta * 2.4)
	flash = max(0.0, flash - delta * 2.8)
	var cb := _cam_play_pos()
	cam.position = Vector3(rng.randf_range(-1, 1) * 0.14 * shake,
		cb.y + rng.randf_range(-1, 1) * 0.1 * shake, cb.z)
	# 高连击时镜头轻微拉远（FOV 呼吸），给速度感
	var target_fov := (62.0 if split_view else 58.0) + (2.5 if combo >= 5 else 0.0)
	cam.fov = lerpf(cam.fov, target_fov, clampf(delta * 3.0, 0.0, 1.0))
	flash_rect.color.a = 0.32 * flash
	# 金星旋转（缓存节点列表，原每帧 16 次 get_meta 缺失刷 ERROR）
	for st in star_spins:
		(st as Node3D).rotation.z += delta * 2.2
	dust.emitting = false  # v17 改落脚相位触发，见 _ground_avatar
	if _prev_action == "mudpit" and action_name == "":
		_fx_land()
	_prev_action = action_name
	if fxshot:
		fx_frames += 1
		if fx_frames == 6:
			_fx_success("star_right")
			_fx_combo5()
			_fx_milestone()
			_fx_land()
			_show_popup("+105")
			_pop(hud_panel, 1.12)
		if fx_frames > 42:
			get_tree().quit()
	_update_avatar(delta)
	if lives <= 0:
		_enter_state("result")
	elif record and not split_view and t > 10.0:
		get_tree().quit()

func _adaptive_tick() -> void:
	# 自适应画质：真实帧率监测（半速 time_scale 不影响 Engine FPS 读数），
	# 演示/录制/分屏不参与（软件渲染帧率无参考价值）
	if split_view or demo or record or freeze_pose != "":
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
			quality, GameSettings.auto_quality):
		_apply_quality()
		GameLog.info("perf", "自适应画质 -> %s（上限 %s, fps=%d）" % [
			QUALITY_NAMES[adaptive.effective], QUALITY_NAMES[quality],
			Engine.get_frames_per_second()])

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


func _reset_run() -> void:
	play_seconds = 0.0
	_profile_recorded = false
	for ob in obstacles.duplicate():
		if ob.get_meta("extra", false):
			obstacles.erase(ob)
			movers.erase(ob)
			ob.queue_free()
	session.reset()
	last_next_kind = ""
	if hud_next_panel != null:
		hud_next_panel.visible = false
	if hud_next != null:
		hud_next.text = ""
	action_name = ""; item_use_t = -1.0
	if glide_board != null:
		glide_board.visible = false
	var ob_z := -18.0 if demo else -26.0
	for i in range(obstacles.size()):
		var ob: Node3D = obstacles[i]
		if i > 0 and i < obstacle_seq.size():
			ob_z -= float(obstacle_seq[i]["gap_m"]) * (0.68 if demo else 1.0)
		ob.position.z = ob_z
		ob.set_meta("done", false)
		ob.set_meta("triggered", false)
		ob.set_meta("cleared", false)
		for bn in ob.get_meta("body_nodes", []):
			(bn as Node3D).visible = true

func _do_action(kind: String, t_event_game := -1.0, amplitude := 1.0) -> void:
	action_name = kind
	action_t = 0.0
	action_amp = clampf(amplitude, 0.15, 1.0)
	amp_from_camera = t_event_game >= 0.0
	match kind:
		"mudpit": play_sfx("jump", 1.0, -10.0)
		"bar": play_sfx("squat", 1.0, -10.0)
		"star_left", "star_right": play_sfx("star", 1.0, -8.0)
		"brick": play_sfx("punch", 1.0, -4.0)
	# 判定按动作发生时刻的障碍位置（感知事件带 t_event_game，链路延迟 80~150ms
	# 不再吃判定窗）；键盘 t_event_game=-1 即当前帧，行为不变。
	# 障碍快照喂纯逻辑层，命中才回写 cleared 标记。
	var age := 0.0
	if t_event_game >= 0.0:
		age = clampf(Time.get_ticks_msec() / 1000.0 - t_event_game, 0.0, 0.6)
	var snapshot: Array = []
	for ob in obstacles:
		snapshot.append({"kind": ob.get_meta("kind"), "z": ob.position.z,
			"done": ob.get_meta("done"), "cleared": ob.get_meta("cleared", false)})
	var hit: int = session.try_clear(kind, snapshot, age)
	if hit >= 0:
		obstacles[hit].set_meta("cleared", true)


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
	var on := 1 if (state in ["play", "tutorial"] or two_p_layer != null) and not settings_open else 0
	if on != _router_session:
		_router_session = on
		input_router.set_session_active(on == 1)

func _on_perception_event(event_name: String, amplitude: float, t_event_game: float, player_id: int) -> void:
	# 大厅/选人手势导航优先（举手移动/双手确认/打叉返回），不进游戏判定
	if gesture != null and gesture.active:
		gesture.feed_event(event_name, player_id)
		return
	if event_name == "PAUSE":  # 双手胸前打叉暂停/继续
		if paused_game:
			_resume_game()
		elif state == "play" or two_p_layer != null:
			_pause_game()
		return
	var kind := InputRouter.perception_kind(event_name)
	if paused_game or settings_open or kind == "":
		return
	if match_ctrl != null and match_ctrl.is_active():
		match_ctrl.route_perception(player_id, kind, t_event_game)  # 协议 v2 player_id 路由
	elif state == "tutorial":
		_tutorial_action(kind)
	elif state == "play":
		_do_action(kind, t_event_game, amplitude)

func _on_gesture_nav(action: String) -> void:
	match state:
		"select":
			match action:
				"left":
					sel_idx = (sel_idx + MODELS.size() - 1) % MODELS.size()
					_load_avatar_model()
					_enter_state("select")
				"right":
					sel_idx = (sel_idx + 1) % MODELS.size()
					_load_avatar_model()
					_enter_state("select")
				"confirm":
					if mode_2p:
						_start_two_player()
					else:
						_enter_state("countdown")
				"back":
					_enter_state("lobby")
		"lobby":
			match action:
				"left", "right":
					mode_2p = not mode_2p
					_enter_state("lobby")
				"confirm":
					if game_choice == "rhythm":
						get_tree().change_scene_to_file("res://rhythm.tscn")
					else:
						_enter_state("select")
				"back":
					get_tree().change_scene_to_file("res://home.tscn")

func handle_key(keycode: int) -> void:
	# 输入路由（阶段3）：player_id 决定键位表，见 core/input_router.gd
	if state != "play":
		return
	var kind := InputRouter.key_action(player_id, keycode, split_view)
	if kind == "item":
		_use_item()
	elif kind != "":
		_do_action(kind)

func _unhandled_input(event: InputEvent) -> void:
	if split_view:
		return  # 分屏输入由协调器统一路由，避免双份触发
	# 鼠标：菜单状态左键 = 回车/选人左右半，右键 = Esc（转成同一条键盘处理路径）
	if event is InputEventMouseButton and event.pressed:
		var mk := 0
		if event.button_index == MOUSE_BUTTON_LEFT:
			mk = KEY_ENTER
			if state == "select":
				var mid := get_viewport().get_visible_rect().size.x * 0.5
				mk = KEY_LEFT if event.position.x < mid else KEY_RIGHT
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			mk = KEY_ESCAPE
		if mk != 0:
			var mev := InputEventKey.new()
			mev.keycode = mk
			mev.physical_keycode = mk
			mev.pressed = true
			_unhandled_input(mev)
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var kc: int = event.keycode
	# 设置菜单优先（大厅或暂停中打开）
	if settings_open:
		match kc:
			KEY_ESCAPE:
				_close_settings()
			KEY_UP, KEY_W:
				settings_idx = (settings_idx + 13) % 14
				_refresh_settings()
			KEY_DOWN, KEY_S:
				settings_idx = (settings_idx + 1) % 14
				_refresh_settings()
			KEY_LEFT, KEY_A:
				_settings_adjust(-1)
			KEY_RIGHT, KEY_D:
				_settings_adjust(1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_settings_activate()
		return
	# 暂停菜单
	if paused_game:
		match kc:
			KEY_ESCAPE:
				_resume_game()
			KEY_UP, KEY_W:
				pause_idx = (pause_idx + 3) % 4
				_refresh_pause()
			KEY_DOWN, KEY_S:
				pause_idx = (pause_idx + 1) % 4
				_refresh_pause()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_pause_activate()
		return
	if kc == KEY_F9:
		_toggle_dev_slow()  # 开发慢速：任意状态可切，默认关
		_save_settings()
		return
	if kc == KEY_F10:
		quality = (quality + 1) % 3
		adaptive.reset(quality)
		_apply_quality()
		_save_settings()
		if state == "lobby":
			_refresh_lobby_text()
		return
	if two_p_layer != null:
		if two_p_done:
			if kc in [KEY_ENTER, KEY_KP_ENTER]:
				_start_two_player()
			elif kc == KEY_ESCAPE:
				_exit_two_player()
		elif kc == KEY_ESCAPE:
			_pause_game()  # 双人同样 Esc 暂停，整局冻结
		else:
			match_ctrl.route_key(kc)
		return
	if state == "tutorial":
		if kc == KEY_ESCAPE:
			tutorial_done = true
			_save_settings()
			for ob in obstacles:
				ob.visible = true
			_enter_state("lobby")
			return
		var tkind := ""
		match kc:
			KEY_W, KEY_UP: tkind = "mudpit"
			KEY_S, KEY_DOWN: tkind = "bar"
			KEY_Q: tkind = "star_left"
			KEY_E: tkind = "star_right"
			KEY_F: tkind = "brick"
			KEY_R: tkind = "beam"
			KEY_T: tkind = "puddle"
		if tkind != "":
			_tutorial_action(tkind)
		return
	if state == "play":
		if kc == KEY_ESCAPE:
			_pause_game()
			return
		handle_key(kc)
		return
	if state == "lobby":
		match kc:
			KEY_ESCAPE:
				get_tree().change_scene_to_file("res://home.tscn")  # v31 Esc 回首页
				return
			KEY_G:
				game_choice = "rhythm" if game_choice == "runner" else "runner"
				_refresh_lobby_text()
				return
			KEY_1:
				mode_2p = false
				_enter_state("lobby")
				return
			KEY_2:
				mode_2p = true
				_enter_state("lobby")
				return
			KEY_TAB:
				mode_2p = not mode_2p
				_enter_state("lobby")
				return
			KEY_T:
				theme_choice = "pastoral" if theme_choice == "future" else "future"
				_save_settings()
				get_tree().reload_current_scene()  # 重建场景应用主题，static 保留选择
				return
			KEY_O:
				_open_settings("lobby")
				return
			KEY_H:
				_enter_state("tutorial")
				return
	if event.is_action_pressed("ui_accept"):
		match state:
			"lobby":
				if game_choice == "rhythm":
					get_tree().change_scene_to_file("res://rhythm.tscn")
				else:
					_enter_state("select")
			"select":
				if mode_2p:
					_start_two_player()
				else:
					_enter_state("countdown")
			"result": _enter_state("countdown")
	elif event.is_action_pressed("ui_cancel") and state == "result":
		_enter_state("lobby")
	elif state == "select" and event.is_action_pressed("ui_left"):
		sel_idx = (sel_idx + MODELS.size() - 1) % MODELS.size()
		_load_avatar_model()
		_enter_state("select")
	elif state == "select" and event.is_action_pressed("ui_right"):
		sel_idx = (sel_idx + 1) % MODELS.size()
		_load_avatar_model()
		_enter_state("select")

# ---------- 双人对局（委托 MatchController，阶段3） ----------
func _start_two_player() -> void:
	if _hidden_children.is_empty():
		for ch in get_children():
			if ch is Node3D or ch is CanvasLayer:
				if ch.visible:
					_hidden_children.append(ch)
				ch.visible = false
	if match_ctrl == null:
		match_ctrl = MatchController.new()
		add_child(match_ctrl)
	match_ctrl.start(self)
	if perception != null and match_ctrl.players.size() == 2:
		perception.expected_players = 2
		perception.attach(match_ctrl.players[0].avatar, 0)
		perception.attach(match_ctrl.players[1].avatar, 1)
	state = "two_player"

func _process_two_player(delta: float) -> void:
	if match_ctrl:
		match_ctrl.tick(delta)

func _exit_two_player() -> void:
	if match_ctrl:
		match_ctrl.stop()
	if perception != null:
		perception.expected_players = 1
		perception.attach(avatar, 0)
	for ch in _hidden_children:
		if is_instance_valid(ch):
			ch.visible = true
	_hidden_children.clear()
	_enter_state("lobby")

func state_name() -> String:
	return state

# amplitude 动作质量评价（不进计分）：摄像头幅度驱动，键盘默认满值不评价
static func quality_text(amp: float) -> String:
	if amp >= 0.8:
		return "完美动作！"
	if amp >= 0.5:
		return "不错，继续！"
	return "再深一点！"
