class_name PerceptionSupervisor
extends Node
## 感知进程守护：游戏拉起感知端（打包 exe 优先，开发期脚本回退），
## 心跳监控（帧新鲜度 + 进程存活），崩溃/假死退避重启（首重启 0.5s，
## 退避上限 4s，崩溃 5 秒内恢复），退出回收。单例挂根节点跨场景存活。
## 外部已手动启动感知（帧新鲜且非本守护拉起）时不重复拉起。
## 设置开关 GameSettings.perception_autostart；--no-perception 强制不拉。

const MAX_RESTARTS := 10        # 连续重启上限，超过判 failed 不再拉
const STARTUP_GRACE := 12.0     # 启动后等首帧宽限（MediaPipe 加载慢）
const HANG_TIMEOUT := 5.0       # 有过帧后断流超此时长判假死
const HEALTHY_RESET := 30.0     # 连续健康此时长后重启计数清零

static var _instance: PerceptionSupervisor
static var command_override: Array = []  # 自检注入：[exe, arg...]

var state := "idle"  # idle/disabled/not_found/external/starting/running/restarting/failed/stopped
var pid := 0
var restart_count := 0
var last_error := ""
var _next_restart_at := 0.0
var _started_at := 0.0
var _healthy_since := -1.0
var _saw_frame := false

static func ensure(tree: SceneTree) -> PerceptionSupervisor:
	if _instance != null and is_instance_valid(_instance):
		return _instance
	_instance = PerceptionSupervisor.new()
	_instance.name = "PerceptionSupervisor"
	tree.root.add_child.call_deferred(_instance)
	return _instance

static func status_override() -> String:
	## HUD 覆盖文案：守护异常时优先于摄像头状态；正常返回 ""
	if _instance == null or not is_instance_valid(_instance):
		return ""
	match _instance.state:
		"restarting", "starting":
			return "摄像头启动中…"
		"failed":
			return "摄像头进程异常 · 请重启游戏"
		"not_found":
			return "未找到摄像头程序"
	return ""

static func state_name() -> String:
	## 当前守护状态（idle/disabled/not_found/external/starting/running/restarting/failed/stopped）
	if _instance == null or not is_instance_valid(_instance):
		return "idle"
	return _instance.state

static func backoff_delay(restarts: int) -> float:
	return minf(0.5 * pow(2.0, float(maxi(restarts - 1, 0))), 4.0)

func _ready() -> void:
	GameSettings.load_all()
	if should_autostart():
		_deferred_start()
	else:
		# 只有用户在设置里关掉「摄像头自动启动」才显示「感知已关闭」；
		# 截图/录制/无头等临时不拉起感知的模式保持 idle（HUD 仍按连接状态提示）
		state = "idle" if GameSettings.perception_autostart else "disabled"

func _deferred_start() -> void:
	# 给 UDP 接收端几帧时间：外部手动启动的感知端可能已在发帧，
	# 但首包要等 PerceptionClient 处理一帧后才计入 frame_age；
	# 不等一下会把「外部已在跑」误判成「没启动」而再拉起一个（抢摄像头）。
	await get_tree().create_timer(0.6).timeout
	if not is_inside_tree() or state != "idle":
		return
	start()

func should_autostart() -> bool:
	if OS.has_feature("web") or not GameSettings.perception_autostart:
		return false
	if DisplayServer.get_name() == "headless":
		return false  # 自检/录制无头环境不拉真进程
	for a in OS.get_cmdline_user_args():
		if a == "--no-perception" or a.begins_with("--record") \
				or a.begins_with("--demo") or a.begins_with("--shot"):
			return false
	return true

func find_command() -> Array:
	## 返回 [exe, arg...]；找不到返回 []
	if not command_override.is_empty():
		return command_override.duplicate()
	var exe_dir := OS.get_executable_path().get_base_dir()
	var cam := ["--camera", str(GameSettings.perception_camera)]
	# 打包形态：游戏 exe 同目录 perception/perception.exe（one-folder）
	for cand in [exe_dir.path_join("perception/perception.exe"),
			exe_dir.path_join("perception/perception"),
			exe_dir.path_join("perception.exe"),
			exe_dir.path_join("perception")]:
		if FileAccess.file_exists(cand):
			return [cand] + cam
	# 开发形态：项目同级 fitness-platform/perception/mediapipe_source.py
	var script := ProjectSettings.globalize_path(
		"res://../fitness-platform/perception/mediapipe_source.py")
	if FileAccess.file_exists(script):
		var py := "python" if OS.has_feature("windows") else "python3"
		# 开发机自带运行时兜底：迁移包 .tools/python311（装了 mediapipe）。
		# 没有系统 python 的机器（本机就是）不必手动配 PATH 也能拉起感知。
		for rel in ["res://../.tools/python311/python.exe",
				"res://../.tools/python311/bin/python3"]:
			var cand := ProjectSettings.globalize_path(rel)
			if FileAccess.file_exists(cand):
				py = cand
				break
		return [py, script] + cam
	return []

func start() -> void:
	if pid > 0 and OS.is_process_running(pid):
		return
	# 外部已在发帧（手动启动的感知端）：不抢摄像头
	if PerceptionClient.frame_age() < 1.5:
		state = "external"
		return
	var cmd := find_command()
	if cmd.is_empty():
		state = "not_found"
		last_error = "perception exe/script not found"
		GameLog.warn("perception", "守护: " + last_error)
		return
	var args: Array = cmd.slice(1)
	pid = OS.create_process(cmd[0], args)
	if pid <= 0:
		state = "failed"
		last_error = "create_process failed: %s" % cmd[0]
		GameLog.error("perception", "守护: " + last_error)
		return
	state = "starting"
	_started_at = _now()
	_saw_frame = false
	_healthy_since = -1.0
	GameLog.info("perception", "守护拉起感知进程 pid=%d cmd=%s" % [pid, cmd[0]])

func stop() -> void:
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
		GameLog.info("perception", "守护回收感知进程 pid=%d" % pid)
	pid = 0
	state = "stopped"

func set_enabled(on: bool) -> void:
	GameSettings.perception_autostart = on
	GameSettings.save_all()
	if on:
		restart_count = 0
		start()
	else:
		stop()
		state = "disabled"

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

## 纯决策（可注入时钟/存活/帧龄模拟崩溃自检）：
## 返回 none / restart（进程已死，到退避时刻）/ kill_restart（假死）/ give_up
func decide(now: float, alive: bool, frame_age: float) -> String:
	if state in ["idle", "disabled", "not_found", "external", "failed", "stopped"]:
		return "none"
	if state == "restarting":
		if restart_count > MAX_RESTARTS:
			return "give_up"
		return "restart" if now >= _next_restart_at else "none"
	# starting / running
	if not alive:
		return "restart" if restart_count < MAX_RESTARTS else "give_up"
	if frame_age < 1.5:
		_saw_frame = true
		state = "running"
		if _healthy_since < 0.0:
			_healthy_since = now
		elif now - _healthy_since >= HEALTHY_RESET:
			restart_count = 0
		return "none"
	_healthy_since = -1.0
	var limit := HANG_TIMEOUT if _saw_frame else STARTUP_GRACE
	if now - _started_at > limit and frame_age > limit:
		return "kill_restart" if restart_count < MAX_RESTARTS else "give_up"
	return "none"

func _schedule_restart(now: float) -> void:
	restart_count += 1
	_next_restart_at = now + backoff_delay(restart_count)
	state = "restarting"
	pid = 0
	GameLog.warn("perception", "感知进程崩溃，第 %d 次重启 %.1fs 后" % [
		restart_count, backoff_delay(restart_count)])

func _process(_delta: float) -> void:
	if state == "external":
		# 外部手动感知进程退出后，守护重新接管拉起（旧实现 external 后永不复查）
		if PerceptionClient.frame_age() > 5.0 and should_autostart():
			state = "idle"
			start()
		return
	if state in ["idle", "disabled", "not_found", "failed", "stopped"]:
		return
	var now := _now()
	var alive := pid > 0 and OS.is_process_running(pid)
	match decide(now, alive, PerceptionClient.frame_age()):
		"restart":
			if state == "restarting":
				start()
			else:
				_schedule_restart(now)
		"kill_restart":
			GameLog.warn("perception", "感知进程假死断流，杀掉重启 pid=%d" % pid)
			if pid > 0:
				OS.kill(pid)
			_schedule_restart(now)
		"give_up":
			GameLog.error("perception", "感知进程重启 %d 次仍失败，放弃" % restart_count)
			if pid > 0 and OS.is_process_running(pid):
				OS.kill(pid)
			pid = 0
			state = "failed"

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		stop()
		if _instance == self:
			_instance = null  # 单例失效清理，防 ensure 返回垂死引用
