extends SceneTree
## 守护真进程崩溃测试：注入一个立即退出的假感知进程，
## 验证守护自动退避重启（真实 OS.create_process / is_process_running）。
## 运行: godot --headless --path . --script tools/supervisor_crash_test.gd

func _init() -> void:
	PerceptionSupervisor.command_override = ["python3", "-c",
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
