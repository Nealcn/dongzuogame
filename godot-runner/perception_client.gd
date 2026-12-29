class_name PerceptionClient
extends Node
## 感知层接收端：UDP 监听协议 v1（见 fitness-platform/docs/perception-protocol.md）。
## 用法：attach(avatar) 后自动把骨骼流喂 avatar.set_pose；
## 事件通过 action_event(action, amplitude) 信号发出（已按 t+action 去重）。

signal action_event(action: String, amplitude: float)

var port := 9527
var avatar: Avatar
var frames_received := 0
var last_event := ""
var _udp := PacketPeerUDP.new()
var _seen := {}

func _ready() -> void:
	var err := _udp.bind(port)
	if err != OK:
		push_error("PerceptionClient: bind %d failed %s" % [port, err])
	else:
		print("PerceptionClient listening udp:", port)

func attach(p_avatar: Avatar) -> void:
	avatar = p_avatar

func _process(_delta: float) -> void:
	if transport == "tcp":
		_poll_tcp()
		return
	while _udp.get_available_packet_count() > 0:
		var pkt := _udp.get_packet()
		var data = JSON.parse_string(pkt.get_string_from_utf8())
		if typeof(data) == TYPE_DICTIONARY:
			_handle(data)

func _handle(data: Dictionary) -> void:
	frames_received += 1
	var pose_in: Dictionary = data.get("pose", {})
	if avatar != null:
		var pose := {}
		pose["hips_y"] = float(pose_in.get("hips_y", 0.0))
		var bones: Dictionary = pose_in.get("bones", {})
		for name in bones:
			var a: Array = bones[name]
			if a.size() == 3:
				pose[name] = Vector3(float(a[0]), float(a[1]), float(a[2]))
		avatar.set_pose(pose)
		# 方向向量（手臂等）：set_pose 之后逐骨骼摆方向，父骨骼姿态已就绪
		var dirs: Dictionary = pose_in.get("dirs", {})
		for name in dirs:
			var d: Array = dirs[name]
			if d.size() == 3:
				avatar.set_bone_direction(name, Vector3(float(d[0]), float(d[1]), float(d[2])))
	for e in data.get("events", []):
		var key := "%s|%s" % [str(data.get("t", 0.0)), e.get("action", "")]
		# 事件重复 3 帧但 t 不同，用 action+0.3s 窗口去重
		var now := Time.get_ticks_msec() / 1000.0
		if _seen.has(e.get("action", "")) and now - _seen[e.get("action", "")] < 0.3:
			continue
		_seen[e.get("action", "")] = now
		last_event = "%s amp=%.2f" % [e.get("action", ""), float(e.get("amplitude", 0.0))]
		print("EVENT ", last_event)
		action_event.emit(e.get("action", ""), float(e.get("amplitude", 0.0)))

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
