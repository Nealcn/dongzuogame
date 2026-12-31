class_name PerceptionClient
extends Node
## 感知层接收端：UDP 监听协议 v2（players[]，兼容 v1 单人帧）。
## attach(avatar, player_id) 后该玩家骨骼流镜像驱动 avatar，按
## GameSettings.mirror_upper/lower 与程序动画混合（上身全镜像、下身低比例，
## 因单目下身深度不准）。事件信号带 player_id 与 t_event_game（动作发生时刻
## 换算到游戏单调时钟，并减延迟校准补偿 latency_offset_ms）。
## 去重只按 event_id（旧协议无 ID 时退回时间窗）。
## conn_state() 给 HUD：disconnected/no_person/calibrating/waiting/swapped/tracking。
## 输入是不可信外部数据：包大小/玩家数/事件数/骨骼数全设上限，类型与有限值逐项校验，
## 队列积压时只处理最新帧（旧姿态无价值，防一帧内无限 drain 卡死主线程）。

signal action_event(action: String, amplitude: float, t_event_game: float, player_id: int)

const UPPER_BONES := ["spine", "chest", "upperChest", "neck", "head",
	"leftShoulder", "rightShoulder", "leftUpperArm", "rightUpperArm",
	"leftLowerArm", "rightLowerArm", "leftHand", "rightHand"]
const MAX_PACKET_BYTES := 65536
const MAX_PACKETS_PER_FRAME := 8
const MAX_PLAYERS := 2
const MAX_EVENTS_PER_PLAYER := 16
const MAX_BONES := 32
const MAX_DEBUG_POINTS := 33
const SEEN_ID_CAP := 512

var port := 9527
var avatar: Avatar  # P1 兼容引用
var avatars := {}  # player_id -> Avatar
var mirror_active := true
var expected_players := 1
var frames_received := 0
var frames_dropped := 0  # 积压/超限丢弃计数（stats/诊断）
var pose_applied := 0
var last_event := ""
var last_event_confidence := -1.0  # -1=旧感知端未提供
var last_event_phase := ""
var last_event_quality := {}
var last_event_source := ""
var protocol_errors := 0
var seq_gaps := 0
var seq_out_of_order := 0
var seq_duplicates := 0
var tracking_lost_count := 0
var perception_restarts := 0
var events_received := 0
var _last_seq := -1
var _event_times: Array = []  # 最近事件接收时刻（事件率）
var clock_offset := 0.0  # 游戏时钟 - 感知时钟（滑动窗口最小值估计）
var last_latency_ms := -1.0
var player_status: Array = [{}, {}]  # [{status, calib}, ...]
var last_debug := {}  # player_id -> {points: PackedVector2Array, metrics: Dictionary, at: float}（验证页）
var swapped := false
var stats := {}
var last_frame_at := -99.0
var last_frame_t_game := -99.0  # 最近一帧的采集时刻（游戏时钟，时钟对齐后）
var last_ball := {}  # 球检测（感知端可选字段）：{x, y, r, conf, at}
var last_ball_at := -99.0
static var _last_frame_global := -99.0  # 跨场景帧时钟，守护心跳用

static func frame_age() -> float:
	return Time.get_ticks_msec() / 1000.0 - _last_frame_global

var _udp := PacketPeerUDP.new()
var _seen_ids := {}
var _seen_ring: Array = []  # 环形缓冲，避免 pop_front 的 O(n) 搬移
var _seen_cursor := 0
var _legacy_seen := {}
var _offset_samples: Array = []
var _offset_cursor := 0
var _last_poses := {}  # player_id -> 已解析姿态 {hips_y, bones:{name:Vector3}, dirs:{...}}
var _last_pose_at := {}  # player_id -> 游戏时钟
var _snap := {}  # 复用快照字典，避免每帧分配

func _ready() -> void:
	GameSettings.load_all()
	PerceptionSupervisor.ensure(get_tree())  # 游戏拉起感知进程（守护单例）
	var err := _udp.bind(port)
	if err != OK:
		GameLog.error("perception", "UDP 绑定 %d 失败 %s" % [port, err])
	else:
		GameLog.info("perception", "感知接收监听 udp:%d" % port)

func _exit_tree() -> void:
	_udp.close()
	_tcp.disconnect_from_host()

func attach(p_avatar: Avatar, player_id := 0) -> void:
	if player_id < 0 or player_id >= MAX_PLAYERS:
		return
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
	for i in range(clampi(expected_players, 1, MAX_PLAYERS)):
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
	if player_id >= 0 and player_id < player_status.size():
		return clampf(_finite(player_status[player_id].get("calib"), 0.0), 0.0, 1.0)
	return 0.0

## 诊断指标（camera_check 显示）：事件率/序号/协议错误/跟踪丢失 + 感知端 stats 透传
func diagnostics() -> Dictionary:
	var now := now_game()
	while not _event_times.is_empty() and now - float(_event_times[0]) > 10.0:
		_event_times.pop_front()
	var d := {"event_rate": _event_times.size() / 10.0,
		"events_received": events_received,
		"seq_gaps": seq_gaps, "seq_out_of_order": seq_out_of_order,
		"seq_duplicates": seq_duplicates,
		"tracking_lost_count": tracking_lost_count,
		"protocol_errors": protocol_errors,
		"perception_restarts": perception_restarts,
		"frames_received": frames_received, "frames_dropped": frames_dropped,
		"last_latency_ms": last_latency_ms}
	for k in ["fps", "infer_ms", "drop"]:
		if stats.has(k):
			d[k] = stats[k]
	var cam: Variant = stats.get("camera", {})
	if cam is Dictionary:
		d["camera_available"] = str(cam.get("state", "")) == "ready"
		d["camera_state"] = str(cam.get("state", "unknown"))
		d["frame_width"] = int(_finite(cam.get("width"), 0.0))
		d["frame_height"] = int(_finite(cam.get("height"), 0.0))
		d["read_timeout_count"] = int(_finite(cam.get("read_failures"), 0.0))
	return d

## 子系统独立状态：camera/pose/tracking/calibration/transport
func subsystem_status() -> Dictionary:
	var fresh := frames_received > 0 and now_game() - last_frame_at <= 2.0
	var cam: Variant = stats.get("camera", {})
	var cam_state := str(cam.get("state", "")) if cam is Dictionary else ""
	var camera := "unknown"
	if cam_state == "ready":
		camera = "ok"
	elif cam_state in ["unavailable", "timeout", "ended"]:
		camera = "unavailable"
	elif fresh:
		camera = "ok"
	var any_tracking := false
	var any_calibrating := false
	for i in range(player_status.size()):
		var st := str(player_status[i].get("status", "absent"))
		any_tracking = any_tracking or st == "tracking"
		any_calibrating = any_calibrating or st == "calibrating"
	return {"camera": camera,
		"pose": "ok" if (any_tracking or any_calibrating) else ("unavailable" if fresh else "unknown"),
		"tracking": "ok" if any_tracking else ("unavailable" if fresh else "unknown"),
		"calibration": "ok" if any_tracking else ("calibrating" if any_calibrating else "unknown"),
		"transport": "ok" if fresh else "disconnected"}

static func _finite(v: Variant, fallback: float) -> float:
	if v is int or v is float:
		var f := float(v)
		if is_finite(f):
			return f
	return fallback

func _process(_delta: float) -> void:
	if transport == "tcp":
		_poll_tcp()
	else:
		# 只处理最新 MAX_PACKETS_PER_FRAME 包：积压的旧姿态直接丢，
		# 事件靠 event_id 去重且感知端默认不重复，丢旧包不丢判定语义的代价
		# 小于主线程被洪泛包卡死。正常 30fps 时每帧至多 1 包，不受影响。
		var queued := _udp.get_available_packet_count()
		var skip := maxi(0, queued - MAX_PACKETS_PER_FRAME)
		for i in range(skip):
			_udp.get_packet()
			frames_dropped += 1
		for i in range(mini(queued, MAX_PACKETS_PER_FRAME)):
			var pkt := _udp.get_packet()
			if pkt.size() > MAX_PACKET_BYTES:
				frames_dropped += 1
				continue
			var data = JSON.parse_string(pkt.get_string_from_utf8())
			if data is Dictionary:
				_handle(data)
	# 骨骼流 30fps、游戏 60fps：新鲜姿态每帧重应用，避免程序动画隔帧覆盖闪烁。
	# 本节点是游戏场景子节点，_process 在父节点之后，镜像覆盖当帧程序姿态。
	if mirror_active:
		for pid in _last_poses:
			var target: Variant = avatars.get(pid)
			if target != null and is_instance_valid(target) and pose_fresh(0.25, pid):
				_apply_pose(_last_poses[pid], target)

func _parse_vec3(v: Variant) -> Variant:
	if v is Array and v.size() == 3:
		var x := _finite(v[0], NAN)
		var y := _finite(v[1], NAN)
		var z := _finite(v[2], NAN)
		if is_finite(x) and is_finite(y) and is_finite(z):
			return Vector3(clampf(x, -720.0, 720.0), clampf(y, -720.0, 720.0),
				clampf(z, -720.0, 720.0))
	return null

func _parse_pose(pose_in: Variant) -> Dictionary:
	# 原始 JSON 姿态只解析一次并缓存 Vector3；每帧重应用不再走字典/数组转换。
	if not (pose_in is Dictionary):
		return {}
	var bones_in: Variant = pose_in.get("bones", {})
	if not (bones_in is Dictionary) or bones_in.is_empty():
		return {}
	var bones := {}
	for name in bones_in:
		if bones.size() >= MAX_BONES:
			break
		if name is String:
			var vec = _parse_vec3(bones_in[name])
			if vec != null:
				bones[name] = vec
	if bones.is_empty():
		return {}
	var dirs := {}
	var dirs_in: Variant = pose_in.get("dirs", {})
	if dirs_in is Dictionary:
		for name in dirs_in:
			if dirs.size() >= MAX_BONES:
				break
			if name is String:
				var vec2 = _parse_vec3(dirs_in[name])
				if vec2 != null and (vec2 as Vector3).length_squared() > 0.0001:
					dirs[name] = (vec2 as Vector3).normalized()
	return {"hips_y": clampf(_finite(pose_in.get("hips_y"), 0.0), -1.5, 1.5),
		"bones": bones, "dirs": dirs}

func _apply_pose(pose: Dictionary, target: Avatar) -> void:
	if target == null or not is_instance_valid(target) or target.skeleton == null:
		return
	var w_upper := clampf(GameSettings.mirror_upper / 100.0, 0.0, 1.0)
	var w_lower := clampf(GameSettings.mirror_lower / 100.0, 0.0, 1.0)
	var blend := w_upper < 0.999 or w_lower < 0.999
	if blend:
		# 只快照需要混合的骨骼（全镜像的骨骼不快照），字典跨帧复用
		_snap.clear()
		for name in target.bone_idx:
			var w := w_upper if name in UPPER_BONES else w_lower
			if w < 0.999:
				_snap[name] = target.skeleton.get_bone_pose(target.bone_idx[name])
	target.set_pose(pose["bones"], float(pose.get("hips_y", 0.0)))
	for name in pose.get("dirs", {}):
		target.set_bone_direction(name, pose["dirs"][name])
	if blend:
		for name in _snap:
			var w2 := w_upper if name in UPPER_BONES else w_lower
			var i: int = target.bone_idx[name]
			var mirror_t: Transform3D = target.skeleton.get_bone_pose(i)
			var prog_t: Transform3D = _snap[name]
			var q := Quaternion(prog_t.basis).slerp(Quaternion(mirror_t.basis), w2)
			target.skeleton.set_bone_pose(i, Transform3D(
				Basis(q), prog_t.origin.lerp(mirror_t.origin, w2)))
	pose_applied += 1

## 帧序号观测：缺口/乱序/重复计数；序号回落到近 0 视为感知进程重启，
## 清去重表（新进程 event_id 从头计，不清会吞新事件）。
func _track_seq(seq_v: Variant) -> void:
	var seq_f := _finite(seq_v, NAN)
	if not is_finite(seq_f) or float(int(seq_f)) != seq_f or seq_f < 0.0:
		return
	var seq := int(seq_f)
	if _last_seq < 0:
		_last_seq = seq
		return
	if seq <= 1 and _last_seq > 10:
		perception_restarts += 1
		_seen_ids.clear()
		_seen_ring.clear()
		_seen_cursor = 0
		_legacy_seen.clear()
		_offset_samples.clear()
		_last_seq = seq
		GameLog.info("perception", "感知进程重启（seq %d），去重表已清" % seq)
		return
	if seq == _last_seq + 1:
		pass
	elif seq > _last_seq + 1:
		seq_gaps += seq - _last_seq - 1
	elif seq == _last_seq:
		seq_duplicates += 1
		seq_out_of_order += 1
		return  # 重复帧不推进
	else:
		seq_out_of_order += 1
		return  # 乱序旧帧不回退基准
	_last_seq = seq

func _handle(data: Dictionary) -> void:
	# 协议版本校验：未知主版本整帧丢弃（事件不进判定），计协议错误。
	# 缺失 v 按 v1 兼容；类型错误/非整数同样丢弃。
	if data.has("v"):
		var v_f := _finite(data.get("v"), NAN)
		if not is_finite(v_f) or float(int(v_f)) != v_f or int(v_f) not in [1, 2]:
			protocol_errors += 1
			return
	frames_received += 1
	var recv := now_game()
	_track_seq(data.get("seq"))
	last_frame_at = recv
	_last_frame_global = recv
	# 时钟对齐：sample = recv - t_send = 真偏移 + 传输延迟，滑动窗口取最小。
	# 异常 t（类型错/NaN/离谱）不进窗口，防一次坏包污染偏移估计。
	var t_send := _finite(data.get("t"), NAN)
	if is_finite(t_send):
		var sample := recv - t_send
		if absf(sample) < 86400.0:
			if _offset_samples.size() < 120:
				_offset_samples.append(sample)
			else:
				_offset_samples[_offset_cursor] = sample
				_offset_cursor = (_offset_cursor + 1) % 120
			clock_offset = _offset_samples.min()
	last_frame_t_game = (t_send + clock_offset) if is_finite(t_send) else recv
	swapped = data.get("swapped", false) == true
	# 球检测（可选字段；老感知端 / simulator 不发时保持原样）
	if data.has("ball"):
		var b_v: Variant = data.get("ball")
		if b_v is Dictionary and not b_v.is_empty():
			var bx := _finite(b_v.get("x"), NAN)
			var by := _finite(b_v.get("y"), NAN)
			var br := _finite(b_v.get("r"), NAN)
			var bc := _finite(b_v.get("conf"), 0.0)
			if is_finite(bx) and is_finite(by) and is_finite(br):
				last_ball = {"x": clampf(bx, 0.0, 1.0), "y": clampf(by, 0.0, 1.0),
					"r": clampf(br, 0.0, 0.5), "conf": clampf(bc, 0.0, 1.0), "at": recv}
				last_ball_at = recv
			else:
				last_ball = {}
		else:
			last_ball = {}
	if data.get("stats") is Dictionary:
		stats = data["stats"]
	# v2 players[]；v1 帧包装成单玩家兼容。players 类型错时按 v1 处理。
	var players: Variant = data.get("players", [])
	if not (players is Array) or players.is_empty():
		players = [{"id": 0, "status": "tracking", "calib": 1.0,
			"pose": data.get("pose", {}), "events": data.get("events", [])}]
	var handled_players := 0
	for pl in players.slice(0, 8):  # 扫描上限防洪泛，合法玩家上限单独计
		if handled_players >= MAX_PLAYERS:
			break
		if not (pl is Dictionary):
			continue
		var pid_f := _finite(pl.get("id"), -1.0)
		var pid := int(pid_f)
		if pid < 0 or pid >= MAX_PLAYERS or float(pid) != pid_f:
			continue  # 坏 id 直接丢：旧实现 while 扩容可被 pid=1e9 撑爆内存
		handled_players += 1
		var prev_status := str(player_status[pid].get("status", "absent"))
		var new_status := str(pl.get("status", "tracking")).left(24)
		if prev_status == "tracking" and new_status in ["lost", "absent"]:
			tracking_lost_count += 1
		player_status[pid] = {"status": new_status,
			"calib": clampf(_finite(pl.get("calib"), 1.0), 0.0, 1.0)}
		_parse_debug(pl.get("debug", {}), pid, recv)
		var pose := _parse_pose(pl.get("pose", {}))
		if not pose.is_empty():
			_last_poses[pid] = pose
			_last_pose_at[pid] = recv
			var target: Variant = avatars.get(pid)
			if mirror_active and target != null and is_instance_valid(target):
				_apply_pose(pose, target)
		var events: Variant = pl.get("events", [])
		if events is Array:
			for e in events.slice(0, MAX_EVENTS_PER_PLAYER):
				if e is Dictionary:
					_handle_event(e, pid, recv)

## 验证页 debug 数据：骨骼图像点 + 阈值指标。不可信输入逐项校验钳制。
func _parse_debug(dbg: Variant, pid: int, recv: float) -> void:
	if not (dbg is Dictionary):
		return
	var pts := PackedVector2Array()
	var pts_in: Variant = dbg.get("points", [])
	if pts_in is Array:
		for pt in pts_in.slice(0, MAX_DEBUG_POINTS):
			if pt is Array and pt.size() == 2:
				var x := _finite(pt[0], NAN)
				var y := _finite(pt[1], NAN)
				if is_finite(x) and is_finite(y):
					pts.append(Vector2(clampf(x, -0.3, 1.3), clampf(y, -0.3, 1.3)))
	var metrics := {}
	var m_in: Variant = dbg.get("metrics", {})
	if m_in is Dictionary:
		for k in m_in:
			if k is String and k.length() <= 24 and metrics.size() < 16:
				var v := _finite(m_in[k], NAN)
				if is_finite(v):
					metrics[k] = clampf(v, -5.0, 5.0)
	# 画面宽高比（骨骼点为 0..1 归一化坐标，绘制时按 aspect 还原真实比例）
	var aspect := 1.3333
	var a_f := _finite(dbg.get("aspect", 1.3333), NAN)
	if is_finite(a_f):
		aspect = clampf(a_f, 0.5, 2.5)
	if not pts.is_empty() or not metrics.is_empty():
		last_debug[pid] = {"points": pts, "metrics": metrics, "aspect": aspect, "at": recv}

func _handle_event(e: Dictionary, pid: int, recv: float) -> void:
	var action_v: Variant = e.get("action", "")
	if not (action_v is String) or action_v.is_empty() or action_v.length() > 32:
		return
	var action: String = action_v
	# confidence：有限越界钳制；NaN/Infinity/类型错误丢弃事件并计协议错误。
	# 缺失按缺省 -1（旧感知端），不据此丢弃。
	var confidence := -1.0
	if e.has("confidence"):
		var c_f := _finite(e.get("confidence"), NAN)
		if not is_finite(c_f):
			protocol_errors += 1
			return
		confidence = clampf(c_f, 0.0, 1.0)
	if e.has("event_id"):
		var eid_f := _finite(e.get("event_id"), NAN)
		if not is_finite(eid_f):
			return
		var eid := int(eid_f)
		if _seen_ids.has(eid):
			return  # 只按 ID 去重：同动作 0.25s 半拍连出不被时间窗吞
		_seen_ids[eid] = true
		if _seen_ring.size() < SEEN_ID_CAP:
			_seen_ring.append(eid)
		else:
			_seen_ids.erase(_seen_ring[_seen_cursor])
			_seen_ring[_seen_cursor] = eid
			_seen_cursor = (_seen_cursor + 1) % SEEN_ID_CAP
	else:
		var key := "%d:%s" % [pid, action]
		if _legacy_seen.has(key) and recv - float(_legacy_seen[key]) < 0.3:
			return
		_legacy_seen[key] = recv
	var t_event_game := recv
	var t_event := _finite(e.get("t_event"), NAN)
	if is_finite(t_event):
		var converted := t_event + clock_offset
		# 事件时刻只接受最近 2 秒内：坏时钟不把判定回推到离谱位置
		if converted <= recv + 0.25 and converted >= recv - 2.0:
			t_event_game = converted
			last_latency_ms = (recv - t_event_game) * 1000.0
	# 延迟校准补偿：动作到阈值的系统性滞后，判定时刻整体提前
	t_event_game -= clampi(GameSettings.latency_offset_ms, -300, 300) / 1000.0
	var amp := clampf(_finite(e.get("amplitude"), 0.0), 0.0, 1.0)
	# 质量字段在信号发出前写入，消费方在 handler 里读 last_event_*
	last_event_confidence = confidence
	var phase_v: Variant = e.get("phase", "")
	last_event_phase = phase_v if phase_v in ["started", "peak", "completed"] else ""
	var source_v: Variant = e.get("source", "")
	last_event_source = source_v if source_v in ["camera", "simulator"] else ""
	last_event_quality = {}
	var q_v: Variant = e.get("quality", {})
	if q_v is Dictionary:
		for qk in ["visibility", "stability"]:
			var q_f := _finite(q_v.get(qk), NAN)
			if is_finite(q_f):
				last_event_quality[qk] = clampf(q_f, 0.0, 1.0)
	events_received += 1
	_event_times.append(recv)
	if _event_times.size() > 600:
		_event_times = _event_times.slice(_event_times.size() - 600)
	last_event = "P%d %s amp=%.2f lat=%.0fms" % [pid + 1, action,
		amp, maxf(last_latency_ms, 0.0)]
	GameLog.debug("perception", "EVENT " + last_event)
	action_event.emit(action, amp, t_event_game, pid)

# --- TCP 回退传输（transport="tcp" 时由 demo 调用 start_tcp） ---
var transport := "udp"
var _tcp := StreamPeerTCP.new()
var _buf := PackedByteArray()

func start_tcp(host := "127.0.0.1") -> void:
	transport = "tcp"
	_tcp.connect_to_host(host, port)
	GameLog.info("perception", "感知 TCP 连接 %s:%d" % [host, port])

func _poll_tcp() -> void:
	_tcp.poll()
	if _tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	var avail := _tcp.get_available_bytes()
	if avail <= 0:
		return
	# 单帧最多读 64KB、缓冲上限 256KB：无换行洪泛不能无限涨内存
	var chunk: Array = _tcp.get_data(mini(avail, MAX_PACKET_BYTES))
	if int(chunk[0]) != OK:
		return
	_buf.append_array(chunk[1])
	if _buf.size() > MAX_PACKET_BYTES * 4:
		_buf.clear()
		frames_dropped += 1
		return
	while true:
		var idx := _buf.find(10)  # '\n'，按字节切分避免 UTF-8 半包损坏
		if idx < 0:
			break
		var line := _buf.slice(0, idx).get_string_from_utf8()
		_buf = _buf.slice(idx + 1)
		if line.length() > MAX_PACKET_BYTES:
			frames_dropped += 1
			continue
		var data = JSON.parse_string(line)
		if data is Dictionary:
			_handle(data)
