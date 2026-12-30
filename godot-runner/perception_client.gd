class_name PerceptionClient
extends Node
## 感知层接收端：UDP 监听协议 v1.1（见 fitness-platform/docs/perception-protocol.md）。
## attach(avatar) 后骨骼流镜像驱动 avatar（mirror_active 且帧新鲜时每帧重应用，
## 覆盖游戏程序动画）；事件信号带 t_event_game（动作发生时刻换算到游戏单调时钟秒），
## 游戏判定按事件时刻而非到达帧。去重只按 event_id（旧协议无 ID 时退回时间窗）。

signal action_event(action: String, amplitude: float, t_event_game: float)

var port := 9527
var avatar: Avatar
var mirror_active := true
var frames_received := 0
var pose_applied := 0
var last_event := ""
var clock_offset := 0.0  # 游戏时钟 - 感知时钟（滑动窗口最小值估计）
var last_latency_ms := -1.0  # 最近事件 到达-发生 估计延迟
var _udp := PacketPeerUDP.new()
var _seen_ids := {}
var _seen_order: Array = []
var _legacy_seen := {}
var _offset_samples: Array = []
var _last_pose := {}
var _last_pose_at := -99.0

func _ready() -> void:
	var err := _udp.bind(port)
	if err != OK:
		push_error("PerceptionClient: bind %d failed %s" % [port, err])
	else:
		print("PerceptionClient listening udp:", port)

func attach(p_avatar: Avatar) -> void:
	avatar = p_avatar

func now_game() -> float:
	return Time.get_ticks_msec() / 1000.0

func pose_fresh(max_age := 0.25) -> bool:
	return now_game() - _last_pose_at <= max_age

func _process(_delta: float) -> void:
	if transport == "tcp":
		_poll_tcp()
	else:
		while _udp.get_available_packet_count() > 0:
			var pkt := _udp.get_packet()
			var data = JSON.parse_string(pkt.get_string_from_utf8())
			if typeof(data) == TYPE_DICTIONARY:
				_handle(data)
	# 骨骼流 30fps、游戏 60fps：新鲜姿态每帧重应用，避免程序动画隔帧覆盖闪烁。
	# 本节点是游戏场景子节点，_process 在父节点之后，镜像覆盖当帧程序姿态。
	if mirror_active and avatar != null and pose_fresh() and not _last_pose.is_empty():
		_apply_pose(_last_pose)

func _apply_pose(pose_in: Dictionary) -> void:
	var pose := {}
	pose["hips_y"] = float(pose_in.get("hips_y", 0.0))
	var bones: Dictionary = pose_in.get("bones", {})
	for name in bones:
		var a: Array = bones[name]
		if a.size() == 3:
			pose[name] = Vector3(float(a[0]), float(a[1]), float(a[2]))
	avatar.set_pose(pose)
	var dirs: Dictionary = pose_in.get("dirs", {})
	for name in dirs:
		var d: Array = dirs[name]
		if d.size() == 3:
			avatar.set_bone_direction(name, Vector3(float(d[0]), float(d[1]), float(d[2])))
	pose_applied += 1

func _handle(data: Dictionary) -> void:
	frames_received += 1
	var recv := now_game()
	# 时钟对齐：sample = recv - t_send = 真偏移 + 传输延迟，滑动窗口取最小
	# ≈ 真偏移 + 最小传输延迟（本机回环 <1ms），事件时刻换算误差即此量级。
	if data.has("t"):
		_offset_samples.append(recv - float(data["t"]))
		if _offset_samples.size() > 120:
			_offset_samples.pop_front()
		clock_offset = _offset_samples.min()
	var pose_in: Dictionary = data.get("pose", {})
	if not pose_in.is_empty():
		_last_pose = pose_in
		_last_pose_at = recv
		if mirror_active and avatar != null:
			_apply_pose(pose_in)
	for e in data.get("events", []):
		if not (e is Dictionary):
			continue
		var action := str(e.get("action", ""))
		if e.has("event_id"):
			var eid = e["event_id"]
			if _seen_ids.has(eid):
				continue  # 只按 ID 去重：同动作 0.25s 半拍连出不被时间窗吞
			_seen_ids[eid] = true
			_seen_order.append(eid)
			if _seen_order.size() > 512:
				_seen_ids.erase(_seen_order.pop_front())
		else:
			# 旧协议兼容：无 ID 且重复 3 帧，只能时间窗去重
			if _legacy_seen.has(action) and recv - float(_legacy_seen[action]) < 0.3:
				continue
			_legacy_seen[action] = recv
		var t_event_game := recv
		if e.has("t_event"):
			t_event_game = float(e["t_event"]) + clock_offset
			last_latency_ms = (recv - t_event_game) * 1000.0
		last_event = "%s amp=%.2f lat=%.0fms" % [action,
			float(e.get("amplitude", 0.0)), maxf(last_latency_ms, 0.0)]
		print("EVENT ", last_event)
		action_event.emit(action, float(e.get("amplitude", 0.0)), t_event_game)

# --- TCP 回退传输（transport="tcp" 时由 demo 调用 start_tcp） ---
var transport := "udp"
var _tcp := StreamPeerTCP.new()
var _buf := ""

func start_tcp(host := "127.0.0.1") -> void:
	transport = "tcp"
	_tcp.connect_to_host(host, port)
	print("PerceptionClient tcp connecting ", host, ":", port)

func _poll_tcp() -> void:
	_tcp.poll()
	if _tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	var avail := _tcp.get_available_bytes()
	if avail <= 0:
		return
	_buf += _tcp.get_utf8_string(avail)
	while _buf.find("\n") >= 0:
		var idx := _buf.find("\n")
		var line := _buf.substr(0, idx)
		_buf = _buf.substr(idx + 1)
		var data = JSON.parse_string(line)
		if typeof(data) == TYPE_DICTIONARY:
			_handle(data)
