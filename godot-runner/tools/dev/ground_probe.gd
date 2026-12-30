extends SceneTree
## 逐角色脚踝高度探针：idle/run 采样最低脚踝世界 y（avatar.position.y=MODEL_Y_OFFSET 时）
## 用法: godot --headless --path . --script res://tools/dev/ground_probe.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	_run()
	return true

func _run() -> void:
	for idx in range(RunnerData.MODELS.size()):
		var av := Avatar.new()
		root.add_child(av)
		av.outline_width = RunnerData.MODEL_OUTLINE[idx]
		av.hips_scale = RunnerData.MODEL_HIPS_SCALE[idx]
		av.head_scale = 1.9 if idx == RunnerData.Q_IDX else 1.0
		av.limb_scale = 0.72 if idx == RunnerData.Q_IDX else 1.0
		av.load_model(RunnerData.MODEL_PATHS[idx])
		av.scale = RunnerData.MODEL_SCALES[idx]
		av.position = Vector3(0, RunnerData.MODEL_Y_OFFSET[idx], 2.4)
		av.rotation_degrees.y = 180.0
		if av.clips.is_empty():
			av.load_clips("res://assets/anim_clips.json")
		var idle_min := 99.0
		var run_min := 99.0
		var run_max_low := -99.0
		if RunnerData.MODEL_NATIVE[idx]:
			var anims: Dictionary = RunnerData.MODEL_ANIMS[idx]
			av.play_native(str(anims.get("idle", "Idle")), 0.0)
			for i in range(41):
				av.seek_native(float(i) * 0.05)
				idle_min = minf(idle_min, minf(av.foot_world_pos("left").y, av.foot_world_pos("right").y))
			av.play_native(str(anims.get("run", "Run")), 0.0)
			for i in range(81):
				av.seek_native(float(i) * 0.025)
				var low := minf(av.foot_world_pos("left").y, av.foot_world_pos("right").y)
				run_min = minf(run_min, low)
				run_max_low = maxf(run_max_low, low)
		else:
			# VRM: idle/run 动捕片段（与游戏 _apply_idle_pose/_update_avatar 基础层一致近似）
			for i in range(41):
				var pose: Dictionary = av.clip_pose("idle", float(i) * 0.05)
				av.apply_clip_pose(pose)
				av.apply_proportions()
				idle_min = minf(idle_min, minf(av.foot_world_pos("left").y, av.foot_world_pos("right").y))
			for i in range(81):
				var pose2: Dictionary = av.clip_pose("jog", float(i) * 0.025)
				av.apply_clip_pose(pose2)
				av.apply_proportions()
				var low2 := minf(av.foot_world_pos("left").y, av.foot_world_pos("right").y)
				run_min = minf(run_min, low2)
				run_max_low = maxf(run_max_low, low2)
		print("PROBE %d %s offset=%.3f idle_ankle_min=%.3f run_ankle_min=%.3f run_low_max=%.3f" % [
			idx, RunnerData.MODELS[idx], RunnerData.MODEL_Y_OFFSET[idx], idle_min, run_min, run_max_low])
		root.remove_child(av)
		av.free()
