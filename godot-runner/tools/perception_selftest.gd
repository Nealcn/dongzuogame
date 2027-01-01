extends SceneTree
## 无头自检：阶段0镜像 + ID去重 + 时钟对齐换算。
## 运行: godot --headless --path . --script tools/perception_selftest.gd
## 退出码 0 全过。合成帧直接喂 PerceptionClient._handle，不走 UDP。

var _events: Array = []
var _fails := 0

func _check(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (" " + detail if detail != "" else ""))
	if not ok:
		_fails += 1

func _init() -> void:
	var avatar := Avatar.new()
	root.add_child(avatar)
	var loaded := avatar.load_model("res://assets/characters/KayKit_Rogue.glb")
	_check("model load", loaded)
	var pc := PerceptionClient.new()
	root.add_child(pc)
	pc.attach(avatar)
	pc.action_event.connect(func(a: String, _amp: float, t_ev: float, pid: int) -> void:
		_events.append([a, t_ev, pid]))

	# 1. 镜像：一帧姿态后骨骼姿态变化
	var idx: int = avatar.bone_idx.get("rightUpperArm", -1)
	_check("bone mapped", idx >= 0)
	var before: Basis = avatar.skeleton.get_bone_pose(idx).basis
	var now := Time.get_ticks_msec() / 1000.0
	# 发送端时钟比游戏慢 100s（模拟两进程 monotonic 原点不同）
	pc._handle({"v": 1, "t": now - 100.0, "seq": 1,
		"pose": {"hips_y": -0.2, "bones": {"rightUpperArm": [-95.0, 0.0, 0.0]}},
		"events": []})
	var after: Basis = avatar.skeleton.get_bone_pose(idx).basis
	_check("mirror pose applied", pc.pose_applied >= 1 and not before.is_equal_approx(after))

	# 2. ID 去重：同一 event_id 重复 3 帧只触发一次
	for i in range(3):
		pc._handle({"v": 1, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": 2 + i,
			"pose": {}, "events": [{"action": "STEP_1", "amplitude": 0.8,
				"event_id": 1, "src_seq": 2, "t_event": Time.get_ticks_msec() / 1000.0 - 100.0}]})
	_check("id dedup repeat", _events.size() == 1, "got %d" % _events.size())

	# 3. 同动作不同 ID 间隔 0.1s（半拍连出）不被吞
	pc._handle({"v": 1, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": 5, "pose": {},
		"events": [{"action": "STEP_1", "amplitude": 0.8,
			"event_id": 2, "src_seq": 5, "t_event": Time.get_ticks_msec() / 1000.0 - 100.0}]})
	_check("same action fast repeat kept", _events.size() == 2, "got %d" % _events.size())

	# 4. 时钟换算：t_event 比发送帧早 0.12s（链路延迟），换算后事件年龄 ≈0.12s
	_events.clear()
	var send_t := Time.get_ticks_msec() / 1000.0
	pc._handle({"v": 1, "t": send_t - 100.0, "seq": 6, "pose": {},
		"events": [{"action": "HAND_LEFT_UP", "amplitude": 0.9,
			"event_id": 3, "src_seq": 6, "t_event": send_t - 100.0 - 0.12}]})
	var age := -1.0
	if _events.size() == 1:
		age = send_t - float(_events[0][1])
	_check("clock align event age ~0.12", age > 0.09 and age < 0.16, "age=%.3f" % age)

	# 5. 旧协议无 ID：时间窗去重兼容
	_events.clear()
	for i in range(3):
		pc._handle({"v": 1, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "pose": {},
			"events": [{"action": "SQUAT", "amplitude": 0.8}]})
	_check("legacy dedup", _events.size() == 1, "got %d" % _events.size())

	# 6. 协议 v2 双人：player_id 路由 + 状态/换位
	_events.clear()
	pc.expected_players = 2
	var now2 := Time.get_ticks_msec() / 1000.0
	pc._handle({"v": 2, "t": now2 - 100.0, "seq": 10, "swapped": true,
		"players": [
			{"id": 0, "status": "tracking", "calib": 1.0, "pose": {}, "events": [
				{"action": "SQUAT", "amplitude": 0.8, "event_id": 101, "t_event": now2 - 100.0}]},
			{"id": 1, "status": "tracking", "calib": 1.0, "pose": {}, "events": [
				{"action": "JUMP", "amplitude": 0.8, "event_id": 102, "t_event": now2 - 100.0}]}],
		"stats": {"fps": 30.0}})
	_check("v2 player_id routing", _events.size() == 2
		and _events[0][2] == 0 and _events[1][2] == 1, str(_events))
	_check("conn_state swapped", pc.conn_state() == "swapped", pc.conn_state())
	pc._handle({"v": 2, "t": now2 - 100.0, "seq": 11, "players": [
		{"id": 0, "status": "calibrating", "calib": 0.5, "pose": {}, "events": []},
		{"id": 1, "status": "absent", "calib": 0.0, "pose": {}, "events": []}]})
	_check("conn_state calibrating + progress",
		pc.conn_state() == "calibrating" and absf(pc.calib_progress(0) - 0.5) < 0.01)
	pc._handle({"v": 2, "t": now2 - 100.0, "seq": 12, "players": [
		{"id": 0, "status": "tracking", "calib": 1.0, "pose": {}, "events": []},
		{"id": 1, "status": "lost", "calib": 1.0, "pose": {}, "events": []}]})
	_check("conn_state waiting p2", pc.conn_state() == "waiting", pc.conn_state())
	pc.expected_players = 1

	# 7. 镜像混合：下身 0% 时腿骨骼保持程序姿态
	GameSettings.mirror_upper = 100
	GameSettings.mirror_lower = 0
	var leg_idx: int = avatar.bone_idx.get("leftUpperLeg", -1)
	var leg_before: Basis = avatar.skeleton.get_bone_pose(leg_idx).basis
	pc._handle({"v": 2, "t": now2 - 100.0, "seq": 13, "players": [
		{"id": 0, "status": "tracking", "calib": 1.0,
		 "pose": {"hips_y": -0.3, "bones": {"leftUpperLeg": [80.0, 0.0, 0.0],
			"rightUpperArm": [-95.0, 0.0, 0.0]}}, "events": []}]})
	var leg_after: Basis = avatar.skeleton.get_bone_pose(leg_idx).basis
	_check("mirror lower 0% keeps program leg", leg_before.is_equal_approx(leg_after))
	GameSettings.mirror_lower = 30

	# 8. 延迟补偿：offset 150ms 时事件时刻提前 0.15s
	GameSettings.latency_offset_ms = 150
	_events.clear()
	var send3 := Time.get_ticks_msec() / 1000.0
	pc._handle({"v": 1, "t": send3 - 100.0, "seq": 14, "pose": {},
		"events": [{"action": "STEP_1", "amplitude": 0.8, "event_id": 201,
			"t_event": send3 - 100.0}]})
	var age3 := send3 - float(_events[0][1]) if _events.size() == 1 else -1.0
	_check("latency offset compensation ~0.15", age3 > 0.12 and age3 < 0.19, "age=%.3f" % age3)
	GameSettings.latency_offset_ms = 0

	# 9. 校准偏差计算：去极值均值
	var calib_script = load("res://core/latency_calib.gd")
	_check("compute_offset_ms trimmed mean",
		calib_script.compute_offset_ms([0.10, 0.12, 0.11, 0.13, 0.50]) == 120)
	_check("compute_offset_ms empty", calib_script.compute_offset_ms([]) == 0)

	# 10. 坏包洪泛不崩：坏 id/类型/NaN/超量玩家事件全部安全丢弃
	_events.clear()
	var frames_before := pc.frames_received
	pc._handle({"v": 2, "t": "bad", "players": "bad", "events": [{"action": 1}]})
	pc._handle({"v": 2, "t": NAN, "players": [
		{"id": 1000000000, "status": "tracking", "pose": {"bones": {"x": [NAN, 0, 0]}},
		 "events": [{"action": "SQUAT", "event_id": "bad"}]},
		{"id": -1, "events": []},
		{"id": 0, "status": "tracking", "calib": "x",
		 "pose": {"hips_y": "x", "bones": {"rightUpperArm": [0, 0, 0], "bad": "x"}},
		 "events": [{"action": "JUMP", "amplitude": NAN, "event_id": 999,
			"t_event": -999999.0}]}]})
	_check("malformed frames dropped safely", pc.frames_received == frames_before + 2
		and _events.size() == 1 and _events[0][0] == "JUMP")
	_check("player_status bounded", pc.player_status.size() == 2)

	# 11. 验证页 debug 解析：骨骼点+指标，坏值钳制/丢弃
	pc._handle({"v": 2, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "players": [
		{"id": 0, "status": "tracking", "calib": 1.0, "pose": {}, "events": [],
		 "debug": {"points": [[0.5, 0.3], [9.0, -9.0], ["x", 0.5], [0.4]],
		  "metrics": {"hips_y": -0.24, "wrist_l": 99.0, "bad": "x"}}}]})
	var dbg: Dictionary = pc.last_debug.get(0, {})
	var dpts: PackedVector2Array = dbg.get("points", PackedVector2Array())
	var dm: Dictionary = dbg.get("metrics", {})
	_check("debug points parsed+clamped", dpts.size() == 2
		and dpts[1].x <= 1.31 and dpts[1].y >= -0.31)
	_check("debug metrics parsed+clamped", float(dm.get("hips_y", 0.0)) == -0.24
		and float(dm.get("wrist_l", 0.0)) <= 5.0 and not dm.has("bad"))

	# 12. OpenSpec 事件质量字段：钳制/缺省/坏 confidence 丢弃计错
	_events.clear()
	var proto_before := pc.protocol_errors
	pc._handle({"v": 2, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": 20,
		"players": [{"id": 0, "status": "tracking", "calib": 1.0, "pose": {},
			"events": [{"action": "SQUAT", "amplitude": 0.8, "event_id": 301,
				"confidence": 1.7, "phase": "peak", "source": "camera",
				"quality": {"visibility": 0.93, "stability": 2.0}}]}]})
	_check("confidence clamped + quality fields", _events.size() == 1
		and pc.last_event_confidence == 1.0 and pc.last_event_phase == "peak"
		and pc.last_event_source == "camera"
		and absf(float(pc.last_event_quality.get("visibility", 0.0)) - 0.93) < 0.001
		and float(pc.last_event_quality.get("stability", 0.0)) == 1.0)
	pc._handle({"v": 2, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": 21,
		"players": [{"id": 0, "status": "tracking", "calib": 1.0, "pose": {},
			"events": [{"action": "JUMP", "amplitude": 0.8, "event_id": 302,
				"confidence": NAN},
				{"action": "JUMP", "amplitude": 0.8, "event_id": 303,
				"confidence": "high"}]}]})
	_check("bad confidence dropped+counted", _events.size() == 1
		and pc.protocol_errors == proto_before + 2)
	pc._handle({"v": 2, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": 22,
		"players": [{"id": 0, "status": "tracking", "calib": 1.0, "pose": {},
			"events": [{"action": "PUNCH", "amplitude": 0.8, "event_id": 304}]}]})
	_check("missing confidence default -1", _events.size() == 2
		and pc.last_event_confidence == -1.0 and pc.last_event_phase == "")

	# 13. 未知协议版本整帧丢弃
	_events.clear()
	proto_before = pc.protocol_errors
	pc._handle({"v": 99, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": 23,
		"players": [{"id": 0, "status": "tracking", "pose": {},
			"events": [{"action": "SQUAT", "event_id": 305}]}]})
	pc._handle({"v": "2", "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": 24,
		"players": [{"id": 0, "status": "tracking", "pose": {},
			"events": [{"action": "SQUAT", "event_id": 306}]}]})
	_check("unknown version dropped", _events.is_empty()
		and pc.protocol_errors == proto_before + 2)

	# 14. 序号缺口/重复/乱序 + 跟踪丢失 + 诊断/子系统
	pc._handle({"v": 2, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": 29,
		"players": [{"id": 0, "status": "tracking", "calib": 1.0, "pose": {}, "events": []}]})
	var gaps_before := pc.seq_gaps
	var ooo_before := pc.seq_out_of_order
	for sq in [30, 33, 33, 31]:
		pc._handle({"v": 2, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": sq,
			"players": [{"id": 0, "status": "tracking", "calib": 1.0,
				"pose": {}, "events": []}]})
	_check("seq gaps/dup/ooo counted", pc.seq_gaps == gaps_before + 2
		and pc.seq_duplicates >= 1 and pc.seq_out_of_order >= ooo_before + 2)
	var lost_before := pc.tracking_lost_count
	pc._handle({"v": 2, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": 34,
		"players": [{"id": 0, "status": "lost", "calib": 1.0, "pose": {}, "events": []}]})
	_check("tracking lost counted", pc.tracking_lost_count == lost_before + 1)
	var diag := pc.diagnostics()
	_check("diagnostics fields", diag.has("event_rate") and diag.has("seq_gaps")
		and diag.has("protocol_errors") and diag.has("tracking_lost_count"))
	var sub := pc.subsystem_status()
	_check("subsystem five states", sub.size() == 5 and sub.has("camera")
		and sub.has("pose") and sub.has("tracking") and sub.has("calibration")
		and sub.has("transport") and sub["transport"] == "ok")

	# 15. 感知重启：seq 回落清去重表，event_id 从头不被吞
	_events.clear()
	pc._handle({"v": 2, "t": Time.get_ticks_msec() / 1000.0 - 100.0, "seq": 1,
		"players": [{"id": 0, "status": "tracking", "calib": 1.0, "pose": {},
			"events": [{"action": "SQUAT", "amplitude": 0.8, "event_id": 301,
				"confidence": 0.9}]}]})
	_check("restart clears dedup", pc.perception_restarts >= 1
		and _events.size() == 1)
	# 16. camera 与 tracking 状态分开呈现（OpenSpec 4.1），文案/颜色由 CameraStatus 统一（4.2）
	var p1 := CameraStatus.state_parts("disconnected", {}, "running")
	_check("camera disconnected separate", p1["camera"] == "disconnected"
		and p1["tracking"] == "idle" and str(p1["text"]).contains("摄像头未连接")
		and str(p1["text"]).contains("USB") and not str(p1["text"]).contains("未检测到人"))
	var p2 := CameraStatus.state_parts("no_frame", {"camera": "ok"}, "running")
	_check("camera no_frame reconnect", p2["camera"] == "no_frame"
		and p2["tracking"] == "idle" and str(p2["text"]).contains("重连中"))
	var p3 := CameraStatus.state_parts("no_person", {"camera": "ok"}, "running")
	_check("tracking no_person hint", p3["camera"] == "ok" and p3["tracking"] == "no_person"
		and str(p3["text"]).contains("后退一步") and str(p3["text"]).contains("全身入镜"))
	var p4 := CameraStatus.state_parts("calibrating", {"camera": "ok"}, "running", 0.5)
	_check("calibrating progress", p4["camera"] == "ok" and p4["tracking"] == "calibrating"
		and str(p4["text"]).contains("校准中") and str(p4["text"]).contains("50%"))
	var p5 := CameraStatus.state_parts("tracking", {"camera": "ok"}, "running")
	_check("tracking ok green", p5["camera"] == "ok" and p5["tracking"] == "tracking"
		and p5["color"] == Palettes.UI["green"])
	var p6 := CameraStatus.state_parts("disconnected", {}, "failed")
	_check("supervisor failure surfaced", p6["camera"] == "failed"
		and str(p6["text"]).contains("进程异常") and p6["tracking"] == "idle")
	var p7 := CameraStatus.state_parts("tracking", {"camera": "unavailable"}, "running")
	_check("camera unavailable hides tracking", p7["camera"] == "unavailable"
		and p7["tracking"] == "idle" and str(p7["text"]).contains("检查摄像头/USB"))
	_check("CameraStatus.line null safe", str(CameraStatus.line(null)).contains("摄像头"))
	print("SELFTEST ", "ALL PASS" if _fails == 0 else "%d FAIL" % _fails)
	quit(1 if _fails > 0 else 0)
