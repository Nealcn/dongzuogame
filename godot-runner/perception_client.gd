class_name PerceptionClient
extends Node
## 感知层接收端：UDP 监听协议 v2（players[]，兼容 v1 单人帧）。
## attach(avatar, player_id) 后该玩家骨骼流镜像驱动 avatar，按
## GameSettings.mirror_upper/lower 与程序动画混合（上身全镜像、下身低比例，
## 因单目下身深度不准）。事件信号带 player_id 与 t_event_game（动作发生时刻
## 换算到游戏单调时钟，并减延迟校准补偿 latency_offset_ms）。
## 去重只按 event_id（旧协议无 ID 时退回时间窗）。
## conn_state() 给 HUD：disconnected/no_person/calibrating/waiting/swapped/tracking。

signal action_event(action: String, amplitude: float, t_event_game: float, player_id: int)

const UPPER_BONES := ["spine", "chest", "upperChest", "neck", "head",
	"leftShoulder", "rightShoulder", "leftUpperArm", "rightUpperArm",
	"leftLowerArm", "rightLowerArm", "leftHand", "rightHand"]

var port := 9527
var avatar: Avatar  # P1 兼容引用
var avatars := {}  # player_id -> Avatar
var mirror_active := true
var expected_players := 1
var frames_received := 0
var pose_applied := 0
var last_event := ""
var clock_offset := 0.0  # 游戏时钟 - 感知时钟（滑动窗口最小值估计）
var last_latency_ms := -1.0
var player_status: Array = [{}, {}]  # [{status, calib}, ...]
var swapped := false
var stats := {}
var last_frame_at := -99.0
static var _last_frame_global := -99.0  # 跨场景帧时钟，守护心跳用

static func frame_age() -> float:
	return Time.get_ticks_msec() / 1000.0 - _last_frame_global
var _udp := PacketPeerUDP.new()
var _seen_ids := {}
var _seen_order: Array = []
var _legacy_seen := {}
var _offset_samples: Array = []
var _last_poses := {}  # player_id -> pose
var _last_pose_at := {}  # player_id -> 游戏时钟

func _ready() -> void:
	GameSettings.load_all()
	PerceptionSupervisor.ensure(get_tree())  # 游戏拉起感知进程（守护单例）
	var err := _udp.bind(port)
	if err != OK:
		push_error("PerceptionClient: bind %d failed %s" % [port, err])
	else:
		print("PerceptionClient listening udp:", port)

func attach(p_avatar: Avatar, player_id := 0) -> void:
	avatars[player_id] = p_avatar
	if player_id == 0:
		avatar = p_avatar

func now_game() -> float:
	return Time.get_ticks_msec() / 1000.0

func pose_fresh(max_age := 0.25, player_id := 0) -> bool:
	return now_game() - float(_last_pose_at.get(player_id, -99.0)) <= max_age

## HUD 状态：未连接/无画面（帧断流）/未检测到人/校准中/双人未就位/换位/正常
func conn_state() -> String:
	if frames_received == 0 or now_game() - last_frame_at > 2.0:
		return "disconnected"
	if now_game() - last_frame_at > 0.6:
		return "no_frame"
	var present := 0
	for i in range(expected_players):
		var st := str(player_status[i].get("status", "absent")) if i < player_status.size() else "absent"
		if st == "calibrating":
			return "calibrating"
		if st == "tracking":
			present += 1
	if present == 0:
		return "no_person"
	if present < expected_players:
		return "waiting"
	if swapped:
		return "swapped"
	return "tracking"

func calib_progress(player_id := 0) -> float:
	if player_id < player_status.size():
		return float(player_status[player_id].get("calib", 0.0))
	return 0.0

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
	if mirror_active:
		for pid in _last_poses:
			if avatars.has(pid) and pose_fresh(0.25, pid):
				_apply_pose(_last_poses[pid], avatars[pid])

func _apply_pose(pose_in: Dictionary, target: Avatar) -> void:
	if target == null or target.skeleton == null:
		return
	# 先快照程序动画姿态，镜像姿态按上/下身比例与之混合
	var snap := {}
	for name in target.bone_idx:
		snap[name] = target.skeleton.get_bone_pose(target.bone_idx[name])
	var pose := {}
	pose["hips_y"] = float(pose_in.get("hips_y", 0.0))
	var bones: Dictionary = pose_in.get("bones", {})
	for name in bones:
		var a: Array = bones[name]
		if a.size() == 3:
			pose[name] = Vector3(float(a[0]), float(a[1]), float(a[2]))
	target.set_pose(pose)
	var dirs: Dictionary = pose_in.get("dirs", {})
	for name in dirs:
		var d: Array = dirs[name]
		if d.size() == 3:
			target.set_bone_direction(name, Vector3(float(d[0]), float(d[1]), float(d[2])))
	var w_upper := GameSettings.mirror_upper / 100.0
	var w_lower := GameSettings.mirror_lower / 100.0
	if w_upper < 0.999 or w_lower < 0.999:
		for name in target.bone_idx:
			var w := w_upper if name in UPPER_BONES else w_lower
			if w >= 0.999:
				continue
			var i: int = target.bone_idx[name]
			var mirror_t: Transform3D = target.skeleton.get_bone_pose(i)
			var prog_t: Transform3D = snap[name]
			var q := Quaternion(prog_t.basis).slerp(Quaternion(mirror_t.basis), w)
			target.skeleton.set_bone_pose(i, Transform3D(
				Basis(q), prog_t.origin.lerp(mirror_t.origin, w)))
	pose_applied += 1

func _handle(data: Dictionary) -> void:
	frames_received += 1
	var recv := now_game()
	last_frame_at = recv
	_last_frame_global = recv
	# 时钟对齐：sample = recv - t_send = 真偏移 + 传输延迟，滑动窗口取最小
	if data.has("t"):
		_offset_samples.append(recv - float(data["t"]))
		if _offset_samples.size() > 120:
			_offset_samples.pop_front()
		clock_offset = _offset_samples.min()
	swapped = bool(data.get("swapped", false))
	if data.get("stats") is Dictionary:
		stats = data["stats"]
	# v2 players[]；v1 帧包装成单玩家兼容
	var players: Array = data.get("players", [])
	if players.is_empty():
		players = [{"id": 0, "status": "tracking", "calib": 1.0,
			"pose": data.get("pose", {}), "events": data.get("events", [])}]
	for pl in players:
		if not (pl is Dictionary):
			continue
		var pid := int(pl.get("id", 0))
		while player_status.size() <= pid:
			player_status.append({})
		player_status[pid] = {"status": str(pl.get("status", "tracking")),
			"calib": float(pl.get("calib", 1.0))}
		var pose_in: Dictionary = pl.get("pose", {})
		if not pose_in.is_empty() and not (pose_in.get("bones", {}) as Dictionary).is_empty():
			_last_poses[pid] = pose_in
			_last_pose_at[pid] = recv
			if mirror_active and avatars.has(pid):
				_apply_pose(pose_in, avatars[pid])
		for e in pl.get("events", []):
			if e is Dictionary:
				_handle_event(e, pid, recv)

func _handle_event(e: Dictionary, pid: int, recv: float) -> void:
	var action := str(e.get("action", ""))
	if e.has("event_id"):
		var eid = e["event_id"]
		if _seen_ids.has(eid):
			return  # 只按 ID 去重：同动作 0.25s 半拍连出不被时间窗吞
		_seen_ids[eid] = true
		_seen_order.append(eid)
		if _seen_order.size() > 512:
			_seen_ids.erase(_seen_order.pop_front())
	else:
		var key := "%d:%s" % [pid, action]
		if _legacy_seen.has(key) and recv - float(_legacy_seen[key]) < 0.3:
			return
		_legacy_seen[key] = recv
	var t_event_game := recv
	if e.has("t_event"):
		t_event_game = float(e["t_event"]) + clock_offset
		last_latency_ms = (recv - t_event_game) * 1000.0
	# 延迟校准补偿：动作到阈值的系统性滞后，判定时刻整体提前
	t_event_game -= GameSettings.latency_offset_ms / 1000.0
	last_event = "P%d %s amp=%.2f lat=%.0fms" % [pid + 1, action,
		float(e.get("amplitude", 0.0)), maxf(last_latency_ms, 0.0)]
	print("EVENT ", last_event)
	action_event.emit(action, float(e.get("amplitude", 0.0)), t_event_game, pid)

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
