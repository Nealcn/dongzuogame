extends SceneTree
## 帧时间剖析（开发工具）：逻辑微基准 + 场景普查 + 渲染计数。
## 软件渲染帧时无参考价值：逻辑耗时用手动步进 _process 计时（中位数），
## 渲染只看 draw call / 图元 / 对象数（xvfb 下同样成立）。
## 运行: godot --headless --path . --script tools/dev/perf_profile.gd -- --mode=runner
##       xvfb-run godot --path . --script tools/dev/perf_profile.gd -- --mode=runner --render
## mode: runner | runner2p | rhythm | rhythm-leader；--frames=N 测量帧数（默认 600）

var _mode := "runner"
var _frames := 600
var _render := false


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			_mode = arg.trim_prefix("--mode=")
		elif arg.begins_with("--frames="):
			_frames = maxi(60, int(arg.trim_prefix("--frames=")))
		elif arg == "--render":
			_render = true
	_run.call_deferred()


func _median_us(samples: Array) -> float:
	var s := samples.duplicate()
	s.sort()
	return float(s[s.size() / 2])


func _bench(label: String, fn: Callable, n: int) -> float:
	# 逐帧计时取中位数（抗调度抖动）；返回中位微秒
	var samples: Array = []
	for i in range(n):
		var t0 := Time.get_ticks_usec()
		fn.call()
		samples.append(Time.get_ticks_usec() - t0)
	var med := _median_us(samples)
	var total := 0.0
	for v in samples:
		total += float(v)
	print("BENCH %-28s median=%8.1f us  mean=%8.1f us" % [label, med, total / n])
	return med


func _census(root_node: Node) -> void:
	var counts := {}
	var mesh_inst := 0
	var shadow_casters := 0
	var surfaces := 0
	var tris := 0
	var particles := 0
	var particle_amount := 0
	var labels := 0
	var stack: Array = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var cls := n.get_class()
		counts[cls] = int(counts.get(cls, 0)) + 1
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			mesh_inst += 1
			if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_casters += 1
			if mi.mesh != null:
				surfaces += mi.mesh.get_surface_count()
				for si in range(mi.mesh.get_surface_count()):
					var arr := mi.mesh.surface_get_arrays(si)
					if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] != null:
						tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
					elif arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
						tris += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		elif n is MultiMeshInstance3D:
			var mmi := n as MultiMeshInstance3D
			if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_casters += 1
			if mmi.multimesh != null:
				surfaces += mmi.multimesh.instance_count
				tris += mmi.multimesh.instance_count * 12
		elif n is CPUParticles3D:
			particles += 1
			particle_amount += (n as CPUParticles3D).amount
		elif n is Label or n is Label3D:
			labels += 1
		for ch in n.get_children():
			stack.append(ch)
	var keys := counts.keys()
	keys.sort_custom(func(a, b): return int(counts[a]) > int(counts[b]))
	var top: Array = []
	for k in keys.slice(0, 10):
		top.append("%s=%d" % [k, counts[k]])
	print("CENSUS nodes_top: ", " ".join(top))
	print("CENSUS mesh_inst=%d surfaces~%d tris~%d shadow_casters=%d particles=%d(amount=%d) labels=%d" % [
		mesh_inst, surfaces, tris, shadow_casters, particles, particle_amount, labels])


func _render_counters(label: String) -> void:
	if not _render:
		return
	# 等几帧真实渲染后读计数（软件渲染帧时不报，只报计数）
	for i in range(5):
		await process_frame
	print("RENDER %-10s draws=%d prims=%d objs=%d" % [label,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])


func _render_breakdown(host) -> void:
	# 逐项关停估算各部分 draw/prim 占比（仅 runner 单人）
	if not _render or _mode != "runner":
		return
	await _render_counters("base")
	host.sun.shadow_enabled = false
	await _render_counters("no-shadow")
	host.sun.shadow_enabled = true
	var stack: Array = [host]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CPUParticles3D:
			(n as CPUParticles3D).visible = false
		for ch in n.get_children():
			stack.append(ch)
	await _render_counters("no-particles")
	for ch in host.get_children():
		if ch is CanvasLayer:
			(ch as CanvasLayer).visible = false
	await _render_counters("no-hud")
	host.avatar.visible = false
	await _render_counters("no-avatar")


func _run() -> void:
	var delta := 1.0 / 60.0
	if _mode.begins_with("rhythm"):
		await _run_rhythm(delta)
	else:
		await _run_runner(delta)
	quit(0)


func _run_runner(delta: float) -> void:
	var scene: PackedScene = load("res://runner3d.tscn")
	var host = scene.instantiate()
	root.add_child(host)
	await process_frame
	await process_frame
	host.demo = true  # 自动动作，覆盖判定/粒子/音效路径
	host._enter_state("select")
	host._enter_state("countdown")
	host._enter_state("play")
	host.lives = 999
	if _mode == "runner2p":
		host._start_two_player()
		await process_frame
		for p in host.match_ctrl.players:
			p.demo = true
			p._enter_state("play")  # split_view _ready 已进 countdown
			p.lives = 999
	# 预热（材质/动画/粒子池）；双人玩家在 SubViewport 里由引擎驱动，
	# 手动步进直接调两份玩家 + 协调器 tick
	var step := func():
		if _mode == "runner2p":
			for p in host.match_ctrl.players:
				p._process(delta)
			host._process(delta)
		else:
			host._process(delta)
	for i in range(120):
		step.call()
	_census(host)
	await _render_breakdown(host)
	if _mode == "runner2p":
		await _render_counters(_mode)
	var full := _bench(_mode + " _process full", step, _frames)
	if _mode == "runner":
		var avatar_us := _bench("  _update_avatar", func(): host._update_avatar(delta), _frames)
		var batch_us := _bench("  _update_batches", func(): host._update_batches(), _frames)
		var cam_us := _bench("  _update_cam_window", func(): host._update_cam_window(), _frames)
		print("SHARE avatar=%.0f%% batches=%.0f%% camwin=%.0f%% rest=%.0f%% (movers/obstacles/HUD/FX)" % [
			avatar_us / full * 100.0, batch_us / full * 100.0, cam_us / full * 100.0,
			maxf(0.0, full - avatar_us - batch_us - cam_us) / full * 100.0])
		print("STATE movers=%d obstacles=%d batches=%d batch_items=%d" % [
			host.movers.size(), host.obstacles.size(), host._batches.size(),
			host._batches.reduce(func(a, b): return a + b["anchors"].size(), 0)])
	if _mode == "runner2p":
		for p in host.match_ctrl.players:
			print("STATE player%d state=%s movers=%d" % [p.player_id, p.state, p.movers.size()])
	print("LOGIC %s median_frame=%.3f ms (60fps budget 16.67ms, logic only)" % [_mode, full / 1000.0])


func _run_rhythm(delta: float) -> void:
	var scene: PackedScene = load("res://rhythm.tscn")
	var host = scene.instantiate()
	root.add_child(host)
	await process_frame
	await process_frame
	if _mode == "rhythm-leader":
		host.view_mode = "leader"
		host._apply_view_mode()
	host.demo = true
	host.diff_idx = 2  # 困难：最密谱面
	host._build_chart()
	host._enter_state("countin")
	host._enter_state("play")
	for i in range(120):
		host._process(delta)
	_census(host)
	await _render_counters(_mode)
	var full := _bench(_mode + " _process full", func(): host._process(delta), _frames)
	var notes_us := _bench("  _update_notes_ui", func(): host._update_notes_ui(), _frames)
	var leader_us := _bench("  _update_leader", func(): host._update_leader(delta, 120), _frames)
	var layout_us := _bench("  _layout_ui", func(): host._layout_ui(), _frames)
	print("SHARE notes=%.0f%% leader=%.0f%% layout=%.0f%% rest=%.0f%%" % [
		notes_us / full * 100.0, leader_us / full * 100.0, layout_us / full * 100.0,
		maxf(0.0, full - notes_us - leader_us - layout_us) / full * 100.0])
	print("STATE notes=%d song_t=%.1f" % [host.notes.size(), host.song_t])
	print("LOGIC %s median_frame=%.3f ms (60fps budget 16.67ms, logic only)" % [_mode, full / 1000.0])
