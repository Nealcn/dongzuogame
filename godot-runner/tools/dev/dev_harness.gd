class_name DevHarness
extends RefCounted
## 演示/调试脚本外置（架构阶段5）：录制流程与观测工具不进游戏逻辑。
## 通过 host（RunnerView）公开状态驱动，模拟输入走游戏正常入口。

static func v20_tick(host) -> void:
	# v20 录制脚本：设置 -> 引导逐动作 -> 正式游戏 -> 暂停 -> 继续
	# 按录制帧步进驱动（--fixed-fps 30）：软件渲染真实耗时远大于帧时长，
	# 用真实时钟会跳过设置/暂停画面；暂停时 delta=0 也能推进演示
	host.v20_t += 1.0 / 30.0
	match host.v20_stage:
		0:
			if host.v20_t > 0.7 and host.settings_idx == 0:
				host.settings_idx = 1
				host._settings_adjust(-1)
			elif host.v20_t > 1.4 and host.settings_idx == 1:
				host.settings_idx = 2
				host._refresh_settings()
			elif host.v20_t > 2.1:
				host._close_settings()
				host._enter_state("tutorial")
				host.v20_stage = 1
				host.v20_t = 0.0
		1:
			if host.state == "select":
				host.v20_stage = 2
				host.v20_t = 0.0
			elif host.v20_t > 1.3 and host.tutorial_idx < host.TUTORIAL_KINDS.size():
				host._tutorial_action(host.TUTORIAL_KINDS[host.tutorial_idx])
				host.v20_t = 0.0
		2:
			if host.v20_t > 0.8:
				host._enter_state("countdown")
				host.state_t = 3.0
				host.v20_stage = 3
				host.v20_t = 0.0
		3:
			if host.state == "play" and host.v20_t > 2.4:
				host._pause_game()
				host.v20_stage = 4
				host.v20_t = 0.0
		4:
			if host.v20_t > 0.8 and host.pause_idx == 0:
				host.pause_idx = 2
				host._refresh_pause()
			elif host.v20_t > 1.7:
				host.pause_idx = 0
				host._resume_game()
				host.v20_stage = 5
				host.v20_t = 0.0
		5:
			if host.v20_t > 1.4:
				host.get_tree().quit()

static func dev_observe(host, delta: float) -> void:
	# 阶段 0 基线工具：--perf 打 draw call/帧时间，--shot 截一帧后退出
	if host.perf_log and not host.split_view:
		host.perf_frames += 1
		host.perf_accum += delta
		if host.perf_frames % 60 == 0:
			print("PERF draws=%d prims=%d objs=%d frame_ms=%.2f fps=%.1f" % [
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				host.perf_accum / 60.0 * 1000.0, 60.0 / maxf(host.perf_accum, 0.0001)])
			host.perf_accum = 0.0
	if host.shot_path != "" and not host.shot_taken:
		host.shot_frames += 1
		if host.shot_frames >= host.shot_frame:
			host.shot_taken = true
			take_shot(host)

static func take_shot(host) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = host.get_viewport().get_texture().get_image()
	if img != null:
		img.save_png(host.shot_path)
		print("SHOT ", host.shot_path, " ", img.get_size())
	host.get_tree().quit()

