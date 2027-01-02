extends SceneTree
## 守护真进程崩溃测试：注入一个立即退出的假感知进程，
## 验证守护自动退避重启（真实 OS.create_process / is_process_running）。
## 运行: godot --headless --path . --script tools/supervisor_crash_test.gd

func _init() -> void:
	var py := "python3"
	var cands: Array = ["python3", "python", "py"]
	# 开发机兜底：项目同级 .tools/python311（感知端也是按这个顺序找的）
	for rel in ["res://../.tools/python311/python.exe", "res://../.tools/python311/bin/python3"]:
		cands.append(ProjectSettings.globalize_path(rel))
	for cand in cands:
		if OS.execute(cand, ["--version"], [], true, false) == 0:
			py = cand
			break
	PerceptionSupervisor.command_override = [py, "-c",
		"import sys; sys.exit(1)"]
	var sup := PerceptionSupervisor.new()
	root.add_child(sup)
	await process_frame
	sup.start()
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 4000:
		await process_frame
		if sup.restart_count >= 2:
			break
	var ok := sup.restart_count >= 2 and sup.state in ["restarting", "starting"]
	print("SUPERVISOR CRASH TEST restarts=%d state=%s %s" % [
		sup.restart_count, sup.state, "PASS" if ok else "FAIL"])
	sup.stop()
	quit(0 if ok else 1)
