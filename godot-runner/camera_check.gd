extends Control
## 摄像头验证页：左骨骼叠加（感知 debug 点，不传画面流）+ 动作计数 +
## 延迟/FPS/推理 + 阈值条，右角色实时镜像。摄像头联调第一站：
## 看骨骼稳不稳、动作准不准、阈值离触发还差多少，不用进游戏猜。
## Esc 返回首页 · R 清空计数 · Tab 切换单/双人期望 · T 重启感知（重新校准，
## 也可点骨骼面板右下按钮）。提示：最近事件置信/阶段/可见、事件率与序号
## 缺口错序、人像丢失、设备/帧尺寸/读取超时、站位提示（OpenSpec 3.1/3.4/4.2/4.3/4.5）。
## --demo-check 合成数据演示（截图用）；--shot=/path 出图。

const ACTIONS := [
	["SQUAT", "蹲"], ["JUMP", "跳"],
	["STEP_1", "踏1"], ["STEP_2", "踏2"], ["STEP_3", "踏3"], ["STEP_4", "踏4"],
	["HAND_LEFT_UP", "左上"], ["HAND_LEFT_DOWN", "左下"],
	["HAND_RIGHT_UP", "右上"], ["HAND_RIGHT_DOWN", "右下"],
	["RAISE_LEFT", "举左"], ["RAISE_RIGHT", "举右"],
	["PUNCH", "出拳"], ["BALANCE", "平衡"], ["HIGH_KNEE", "抬腿"], ["PAUSE", "暂停"],
]
const LINKS := [[0, 1], [0, 2], [1, 2], [1, 3], [3, 5], [2, 4], [4, 6],
	[1, 7], [2, 8], [7, 8], [7, 9], [9, 11], [8, 10], [10, 12]]
const LEFT_PTS := [1, 3, 5, 7, 9, 11]
const STATE_TEXT := {
	"disconnected": "摄像头未连接", "no_frame": "摄像头无画面",
	"no_person": "未检测到人", "calibrating": "校准中 · 站直不动",
	"waiting": "双人未就位", "swapped": "双人换位", "tracking": "已连接",
}
const BG := Color(0.949, 0.953, 0.961)
const CARD := Color.WHITE
const INK := Color(0.133, 0.149, 0.169)
const MUTED := Color(0.478, 0.51, 0.557)
const LINE := Color(0.878, 0.89, 0.902)
const ACCENT := Color(0.357, 0.486, 0.6)
const GREEN := Color(0.16, 0.72, 0.38)
const ORANGE := Color(0.95, 0.55, 0.18)

var font: Font
var perception: PerceptionClient
var avatar: Avatar
var counts := {}
var last_action := ""
var last_flash := 0.0
var last_confidence := -1.0  # 最近事件置信度，-1=未知（旧感知端未提供）
var last_phase := ""         # started/peak/completed，空=未知
var last_visibility := -1.0  # 最近事件 quality.visibility，-1=未知
var last_source := ""        # camera/simulator，空=未知
var _retry_rect := Rect2()   # 「T 重启感知」按钮命中区（_draw 时登记）
var _retry_msg := ""         # 重启反馈文案（临时覆盖提示行）
var _retry_msg_t := 0.0
var _restarting := false
var demo := false
var shot_path := ""
var _demo_debug := {}
var _skel_scale := 0.0  # 骨骼自适应缩放（像素 / 归一化单位）
var _skel_cx := 0.5  # 镜像坐标系下的骨架包围盒中心
var _skel_cy := 0.5

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--demo-check":
			demo = true
		elif a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
	font = load("res://assets/fonts/NotoSansSC-Bold-subset.ttf")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_viewport()
	if not OS.has_feature("web"):
		perception = PerceptionClient.new()
		add_child(perception)
		perception.attach(avatar)
		# 调试例外（OpenSpec 3.2）：验证页直连感知信号看原始事件与质量字段，
		# 不经 InputRouter，避免会话/置信度过滤掩盖待提示的问题。
		perception.action_event.connect(_on_event)
	if demo:
		_setup_demo()
	if shot_path != "":
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot_path)
		get_tree().quit()

func _build_viewport() -> void:
	var container := SubViewportContainer.new()
	container.position = Vector2(660, 84)
	container.size = Vector2(580, 430)
	container.stretch = true
	add_child(container)
	var vp := SubViewport.new()
	vp.size = Vector2i(580, 430)
	vp.own_world_3d = true
	container.add_child(vp)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.86, 0.91, 0.97)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.9, 0.93, 1.0)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -25, 0)
	sun.shadow_enabled = true
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.25, 3.4)
	cam.fov = 42
	vp.add_child(cam)
	cam.look_at(Vector3(0, 0.82, 0))
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(10, 10)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.62, 0.82, 0.58)
	ground.material_override = gm
	vp.add_child(ground)
	avatar = Avatar.new()
	avatar.scale = RunnerData.MODEL_SCALES[0]
	avatar.position.y = RunnerData.MODEL_Y_OFFSET[0]
	vp.add_child(avatar)
	avatar.load_model(RunnerData.MODEL_PATHS[0])

func _setup_demo() -> void:
	# 合成演示：深蹲中骨骼 + 计数 + 指标，仅截图/流程验证
	counts = {"SQUAT": 6, "JUMP": 4, "STEP_1": 3, "STEP_2": 5, "STEP_3": 5,
		"STEP_4": 2, "HAND_LEFT_UP": 4, "HAND_LEFT_DOWN": 1,
		"HAND_RIGHT_UP": 4, "HAND_RIGHT_DOWN": 2, "RAISE_LEFT": 0,
		"RAISE_RIGHT": 1, "PUNCH": 3, "BALANCE": 1, "HIGH_KNEE": 6, "PAUSE": 1}
	last_action = "SQUAT"
	last_flash = 1.0
	last_confidence = 0.86
	last_phase = "peak"
	last_visibility = 0.93
	last_source = "camera"
	var pts := PackedVector2Array([
		Vector2(0.5, 0.30), Vector2(0.58, 0.39), Vector2(0.42, 0.39),
		Vector2(0.62, 0.52), Vector2(0.38, 0.52),
		Vector2(0.64, 0.63), Vector2(0.36, 0.63),
		Vector2(0.55, 0.62), Vector2(0.45, 0.62),
		Vector2(0.60, 0.76), Vector2(0.40, 0.76),
		Vector2(0.56, 0.94), Vector2(0.44, 0.94)])
	_demo_debug = {"points": pts, "metrics": {"hips_y": -0.24, "knee_l": 68.0,
		"knee_r": 71.0, "wrist_l": -0.42, "wrist_r": -0.40,
		"ankle_l": 0.0, "ankle_r": 0.01, "thigh_l": 58.0, "thigh_r": 61.0}}
	avatar.set_pose({"leftUpperLeg": Vector3(58, 0, 0), "rightUpperLeg": Vector3(58, 0, 0),
		"leftLowerLeg": Vector3(68, 0, 0), "rightLowerLeg": Vector3(71, 0, 0),
		"spine": Vector3(16, 0, 0), "chest": Vector3(10, 0, 0)}, -0.24)
	avatar.set_arm_directions(Vector3(0.35, -0.9, 0.25), Vector3(0.3, -0.85, 0.4),
		Vector3(-0.35, -0.9, 0.25), Vector3(-0.3, -0.85, 0.4))

func _on_event(action: String, _amp: float, _t: float, _pid: int) -> void:
	counts[action] = int(counts.get(action, 0)) + 1
	last_action = action
	last_flash = 1.0
	# 约定 API（同事并行实现）：事件质量字段在信号发出前已写入感知端；
	# 用 get() 动态读取，旧感知端缺失时显示未知而不是报错。
	if perception != null:
		last_confidence = _as_float(perception.get("last_event_confidence"), -1.0)
		last_phase = str(perception.get("last_event_phase") or "")
		last_source = str(perception.get("last_event_source") or "")
		last_visibility = -1.0
		var quality: Variant = perception.get("last_event_quality")
		if quality is Dictionary:
			last_visibility = _as_float(quality.get("visibility"), -1.0)

static func _as_float(v: Variant, fallback: float) -> float:
	if v is int or v is float:
		var f := float(v)
		if is_finite(f):
			return f
	return fallback

# ---------- 提示数据（约定 API，缺失字段显示未知） ----------

func _diagnostics() -> Dictionary:
	if demo:
		return {"event_rate": 0.8, "seq_gaps": 2, "seq_out_of_order": 1,
			"tracking_lost_count": 3, "protocol_errors": 0, "fps": 29.8,
			"infer_ms": 18.4, "camera_available": true, "frame_width": 1280,
			"frame_height": 720, "read_timeout_count": 0}
	if perception != null and perception.has_method("diagnostics"):
		var d: Variant = perception.call("diagnostics")
		if d is Dictionary:
			return d
	return {}

func _subsystem() -> Dictionary:
	if demo:
		return {"camera": "ok", "pose": "ok", "tracking": "ok",
			"calibration": "ok", "transport": "ok"}
	if perception != null and perception.has_method("subsystem_status"):
		var d: Variant = perception.call("subsystem_status")
		if d is Dictionary:
			return d
	return {}

## 先查 diagnostics 再查 stats（感知端 stats 透传），都没有返回 null
func _diag_value(diag: Dictionary, keys: Array) -> Variant:
	for k in keys:
		if diag.has(k) and diag[k] != null:
			return diag[k]
	if perception != null:
		for k in keys:
			if perception.stats.has(k) and perception.stats[k] != null:
				return perception.stats[k]
	return null

func _fmt_count(v: Variant) -> String:
	var f := _as_float(v, NAN)
	return "--" if not is_finite(f) else str(int(f))

## 子系统/设备状态词 -> 可用/不可用/未知（认不出的词不猜，返回空串走下一来源）
static func _status_word(v: Variant) -> String:
	if v is bool:
		return "可用" if v else "不可用"
	if v is Dictionary:
		for k in ["state", "status", "ok", "available"]:
			if v.has(k):
				var w := _status_word(v[k])
				if w != "":
					return w
		return ""
	var t := str(v).to_lower()
	if t in ["ok", "available", "connected", "running", "tracking", "ready", "true"]:
		return "可用"
	if t in ["unavailable", "disconnected", "error", "failed", "no_frame",
			"not_found", "stopped", "false"]:
		return "不可用"
	if t in ["unknown", ""]:
		return "未知"
	return ""

func _device_text(state: String, diag: Dictionary, sub: Dictionary) -> String:
	var word := _status_word(sub.get("camera"))
	if word == "" or word == "未知":
		var explicit := _status_word(_diag_value(diag, ["camera_available",
			"device_available", "camera_ok", "device_ok", "camera_connected",
			"camera_state", "device_state", "camera_status"]))
		if explicit != "":
			word = explicit
	if word == "" or word == "未知":
		# 有帧在进说明设备可用；断连时分不清设备/进程问题，保持未知
		word = "未知" if state == "disconnected" else "可用"
	return word

func _frame_size_text(diag: Dictionary) -> String:
	var w := _as_float(_diag_value(diag, ["frame_width", "width", "frame_w"]), 0.0)
	var h := _as_float(_diag_value(diag, ["frame_height", "height", "frame_h"]), 0.0)
	if w > 0.0 and h > 0.0:
		return "%dx%d" % [int(w), int(h)]
	var res: Variant = _diag_value(diag, ["resolution", "frame_size"])
	if res is String and res != "":
		return res
	if res is Array and res.size() == 2:
		return "%dx%d" % [int(_as_float(res[0], 0.0)), int(_as_float(res[1], 0.0))]
	if res is Vector2i:
		return "%dx%d" % [res.x, res.y]
	return "未知"

func _read_timeout_text(diag: Dictionary) -> String:
	var v: Variant = _diag_value(diag, ["read_timeout_count", "read_timeouts",
		"timeout_count", "camera_read_timeout", "read_timeout"])
	if v == null:
		return "未知"
	if v is bool:
		return "有" if v else "无"
	if v is int or v is float:
		return "%d 次" % int(v)
	return str(v) if str(v) != "" else "未知"

## 站位提示：由 13 点 debug 骨骼判断，返回 [文案, 是否良好]。
## 左右以镜像显示为准（用户看到的骨架偏哪边就往反方向挪）。
func _stance_hint() -> Array:
	var pts: PackedVector2Array = _debug(0).get("points", PackedVector2Array())
	if pts.size() < 13:
		return ["站位：等待骨骼 · 站到镜头前约 1.5 米", false]
	var head := pts[0]
	var ankle_y := maxf(pts[11].y, pts[12].y)
	var height := ankle_y - head.y
	var cx_mirror := 1.0 - (pts[1].x + pts[2].x + pts[7].x + pts[8].x) / 4.0
	if head.y < 0.03:
		return ["站位：头出框 · 后退一步或降低镜头", false]
	if ankle_y > 0.99:
		return ["站位：脚出框 · 后退一步或抬高镜头", false]
	if head.y < 0.09:
		return ["站位：头太靠上 · 后退半步", false]
	if ankle_y > 0.95:
		return ["站位：脚太靠下 · 后退半步", false]
	if height > 0.93:
		return ["站位：离镜头太近 · 后退一步", false]
	if height < 0.48:
		return ["站位：离镜头太远 · 向前一步", false]
	if cx_mirror < 0.36:
		return ["站位：人偏左 · 向右移一步", false]
	if cx_mirror > 0.64:
		return ["站位：人偏右 · 向左移一步", false]
	for wi in [5, 6]:
		if pts[wi].x < 0.01 or pts[wi].x > 0.99 or pts[wi].y < 0.01:
			return ["站位：手出框 · 向中间收一点", false]
	return ["站位：全身入镜 · 位置很好", true]

## 可执行提示文案：说清问题 + 下一步做什么（4.5）
func _diagnosis_text(state: String, diag: Dictionary, stance_ok: bool) -> String:
	if _retry_msg_t > 0.0 and _retry_msg != "":
		return _retry_msg
	match state:
		"disconnected":
			return "提示：未收到感知帧 · 查连接后按 T 重启"
		"no_frame":
			return "提示：画面中断 · 查遮挡连接或按 T 重启"
		"no_person":
			return "提示：未检测到人 · 站到镜头前全身入框"
		"calibrating":
			return "提示：校准中 · 站直不动约 2 秒"
		"waiting":
			return "提示：双人未就位 · 两人左右站好"
		"swapped":
			return "提示：双人换位 · 回到各自左右位置"
	var proto := int(_as_float(diag.get("protocol_errors"), 0.0))
	var gaps := int(_as_float(diag.get("seq_gaps"), 0.0))
	var ooo := int(_as_float(diag.get("seq_out_of_order"), 0.0))
	var lost := int(_as_float(diag.get("tracking_lost_count"), 0.0))
	if proto > 0:
		return "提示：协议错误 %d · 按 T 重启感知" % proto
	if gaps > 0 or ooo > 0:
		return "提示：传输丢包/错序 · 查 USB 与网络连接"
	if lost > 0:
		return "提示：人像丢失 %d 次 · 保持全身入镜" % lost
	if not stance_ok:
		return "提示：按上方站位提示调整后开始游戏"
	return "提示：识别正常 · 可开始游戏"

func _show_retry_msg(msg: String) -> void:
	_retry_msg = msg
	_retry_msg_t = 6.0

## 重试入口：重启感知进程（顺带重新校准）。外部手动进程不抢，自动启动
## 关闭时不擅自改设置，只给可执行提示。
func _retry_perception() -> void:
	if _restarting:
		return
	if demo:
		_show_retry_msg("提示：演示模式 · 无需重启感知")
		return
	var sup := PerceptionSupervisor.ensure(get_tree())
	if sup.state == "external":
		_show_retry_msg("提示：外部感知运行中 · 请手动重启它")
		return
	if sup.state == "disabled":
		_show_retry_msg("提示：感知自动启动已关 · 到设置中打开")
		return
	_restarting = true
	_show_retry_msg("提示：正在重启感知 · 请站直等待校准")
	sup.stop()
	# 等帧龄超过守护的「外部进程」判定（1.5 秒），否则 start 会误判不拉起
	await get_tree().create_timer(1.6).timeout
	if not is_inside_tree():
		return
	sup.restart_count = 0
	sup.start()
	_restarting = false
	match sup.state:
		"starting", "running", "external":
			_show_retry_msg("提示：感知重启中 · 站直等待校准")
		"not_found":
			_show_retry_msg("提示：未找到感知程序 · 检查程序文件")
		"failed":
			_show_retry_msg("提示：感知启动失败 · 查摄像头占用")
		_:
			_show_retry_msg("提示：已请求重启 · 站直等待校准")

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT \
			and _retry_rect.has_point(event.position):
		_retry_perception()
		accept_event()

func _process(delta: float) -> void:
	if last_flash > 0.0:
		last_flash = maxf(last_flash - delta * 1.4, 0.0)
	if _retry_msg_t > 0.0:
		_retry_msg_t -= delta
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_ESCAPE:
			get_tree().change_scene_to_file("res://home.tscn")
		KEY_R:
			counts.clear()
			last_action = ""
		KEY_TAB:
			if perception != null:
				perception.expected_players = 3 - perception.expected_players
		KEY_T:
			_retry_perception()

func _debug(pid: int) -> Dictionary:
	if demo:
		return _demo_debug if pid == 0 else {}
	if perception == null:
		return {}
	var d: Dictionary = perception.last_debug.get(pid, {})
	if d.is_empty():
		return d
	# 人离开画面后不再显示残留骨架（>1 秒没有新数据就当作无数据）
	if Time.get_ticks_msec() / 1000.0 - float(d.get("at", 0.0)) > 1.0:
		return {}
	return d

# ---------- 绘制 ----------
func _rect(r: Rect2, c: Color, rad: int = 16, border: Color = Color.TRANSPARENT, bw: int = 0) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(rad)
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	draw_style_box(s, r)

func _txt(t: String, p: Vector2, sz: int, c: Color = INK) -> void:
	draw_string(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, c)

func _txt_c(t: String, cx: float, y: float, sz: int, c: Color = INK) -> void:
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	_txt(t, Vector2(cx - w / 2.0, y), sz, c)

func _draw_skeleton(r: Rect2, pid: int, alpha: float) -> void:
	var dbg := _debug(pid)
	var pts: PackedVector2Array = dbg.get("points", PackedVector2Array())
	if pts.size() < 13:
		return
	# 自适应取景：按 13 点包围盒居中 + 等比缩放（适配人的高矮/体型/离镜头远近）。
	# 归一化坐标来自的是宽幅画面：x 先乘 aspect 还原比例，再镜像（与面对镜子一致），
	# 否则人站在画面下半部时骨架会画到框的下半部、且被压扁。
	var aspect: float = clampf(float(dbg.get("aspect", 1.333)), 0.5, 2.5)
	var minx := 1e9
	var maxx := -1e9
	var miny := 1e9
	var maxy := -1e9
	for pt in pts:
		var mx0 := (1.0 - pt.x) * aspect
		minx = minf(minx, mx0)
		maxx = maxf(maxx, mx0)
		miny = minf(miny, pt.y)
		maxy = maxf(maxy, pt.y)
	var target := minf(r.size.x / maxf(maxx - minx, 0.02),
		r.size.y / maxf(maxy - miny, 0.02)) * 0.88
	var tcx := (minx + maxx) * 0.5
	var tcy := (miny + maxy) * 0.5
	if _skel_scale <= 0.0:
		_skel_scale = target
		_skel_cx = tcx
		_skel_cy = tcy
	else:
		# 平滑过渡，避免每帧重算导致骨架整体跳动
		_skel_scale = lerpf(_skel_scale, target, 0.15)
		_skel_cx = lerpf(_skel_cx, tcx, 0.15)
		_skel_cy = lerpf(_skel_cy, tcy, 0.15)
	var mapped := PackedVector2Array()
	for pt in pts:
		mapped.append(r.get_center() + Vector2(
			((1.0 - pt.x) * aspect - _skel_cx) * _skel_scale,
			(pt.y - _skel_cy) * _skel_scale))
	for link in LINKS:
		var a: int = link[0]
		var b: int = link[1]
		var col := Color(0.92, 0.92, 0.92, alpha)
		if a in LEFT_PTS and b in LEFT_PTS:
			col = Color(GREEN, alpha)
		elif a not in LEFT_PTS and b not in LEFT_PTS and a != 0:
			col = Color(ORANGE, alpha)
		draw_line(mapped[a], mapped[b], col, 4.0, true)
	for i in mapped.size():
		var col := Color(GREEN, alpha) if i in LEFT_PTS else Color(ORANGE, alpha)
		if i == 0:
			col = Color(1, 1, 1, alpha)
		draw_circle(mapped[i], 6.0, col)

func _bar(x: float, y: float, w: float, label: String, value: float,
		vmin: float, vmax: float, thresh: float, unit: String) -> void:
	_txt(label, Vector2(x, y + 16), 16, MUTED)
	var bx := x + 92.0
	var bw := w - 190.0
	_rect(Rect2(bx, y, bw, 16), Color(0.90, 0.92, 0.94), 8)
	var frac := clampf((value - vmin) / (vmax - vmin), 0.0, 1.0)
	var hit := value >= thresh if thresh >= 0.0 else value <= thresh
	_rect(Rect2(bx, y, maxf(bw * frac, 6.0), 16), GREEN if hit else ACCENT, 8)
	var tx := bx + bw * clampf((thresh - vmin) / (vmax - vmin), 0.0, 1.0)
	draw_line(Vector2(tx, y - 3), Vector2(tx, y + 19), ORANGE, 3.0)
	_txt("%.2f%s" % [value, unit], Vector2(bx + bw + 10, y + 16), 16, INK)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	_txt("摄像头验证", Vector2(40, 54), 36)
	var state := "tracking" if demo else ("disconnected" if perception == null else perception.conn_state())
	var state_col := GREEN if state == "tracking" else ORANGE
	draw_circle(Vector2(252, 42), 9, state_col)
	_txt(STATE_TEXT.get(state, state), Vector2(272, 54), 22, MUTED)
	_txt("Esc 返回 · R 清空计数 · Tab 单/双人 · T 重启感知", Vector2(796, 54), 18, MUTED)
	# 左：骨骼叠加
	var panel := Rect2(40, 84, 600, 430)
	_rect(panel, Color(0.10, 0.13, 0.18), 18)
	_txt("骨骼叠加（绿左 · 橙右）", panel.position + Vector2(18, 34), 18, Color(0.85, 0.88, 0.92))
	var view := Rect2(panel.position + Vector2(110, 40), Vector2(380, 320))
	# 取景参考框：全身应完整落在框内
	draw_rect(view, Color(1, 1, 1, 0.25), false, 2.0)
	_draw_skeleton(view, 1, 0.45)
	_draw_skeleton(view, 0, 1.0)
	if _debug(0).is_empty():
		_txt_c("等待骨骼数据", panel.get_center().x, panel.get_center().y - 30, 26, Color(0.8, 0.84, 0.9))
		_txt_c("站到镜头前约 1.5 米，全身入框", panel.get_center().x, panel.get_center().y + 8, 18, Color(0.65, 0.7, 0.78))
	# 站位 + 提示条（面板底部）：可执行提示 + 重试入口
	var stance := _stance_hint()
	_rect(Rect2(panel.position + Vector2(12, 368), Vector2(576, 52)), Color(1, 1, 1, 0.07), 12)
	_txt(str(stance[0]), panel.position + Vector2(26, 390), 16,
		Color(0.55, 0.95, 0.65) if stance[1] else Color(1.0, 0.78, 0.45))
	_txt(_diagnosis_text(state, _diagnostics(), bool(stance[1])),
		panel.position + Vector2(26, 412), 16, Color(0.85, 0.88, 0.92))
	_retry_rect = Rect2(panel.position + Vector2(412, 376), Vector2(164, 36))
	_rect(_retry_rect, ACCENT, 18)
	_txt_c("T 重启感知", _retry_rect.get_center().x, _retry_rect.get_center().y + 6, 16, Color.WHITE)
	# 右：镜像标题（3D 视口在上方）
	_txt("角色镜像", Vector2(678, 116), 18, Color.WHITE)
	# 底部：计数 + 指标 + 阈值
	var stats := {}
	var latency := -1.0
	var frames := 0
	var dropped := 0
	var calib := 1.0
	if demo:
		stats = {"fps": 29.8, "infer_ms": 18.4, "drop": 0}
		latency = 86.0
		frames = 1842
	elif perception != null:
		stats = perception.stats
		latency = perception.last_latency_ms
		frames = perception.frames_received
		dropped = perception.frames_dropped
		calib = perception.calib_progress(0)
	var m: Dictionary = _debug(0).get("metrics", {})
	var diag := _diagnostics()
	var sub := _subsystem()
	var fps := _as_float(diag.get("fps"), _as_float(stats.get("fps"), 0.0))
	var infer := _as_float(diag.get("infer_ms"), _as_float(stats.get("infer_ms"), 0.0))
	_txt("%.1f FPS · 推理 %.1f ms · 延迟 %s · 帧 %d · 丢 %d · 校准 %d%%" % [
		fps, infer,
		("%.0f ms" % latency) if latency >= 0.0 else "--",
		frames, dropped, int(calib * 100)],
		Vector2(40, 686), 18, INK)
	var rate := _as_float(diag.get("event_rate"), NAN)
	_txt("事件 %s/秒 · 序号缺口 %s · 错序 %s · 人像丢失 %s · 协议错误 %s · 躯干 %.2fm" % [
		("--" if not is_finite(rate) else "%.1f" % rate),
		_fmt_count(diag.get("seq_gaps")), _fmt_count(diag.get("seq_out_of_order")),
		_fmt_count(diag.get("tracking_lost_count")),
		_fmt_count(diag.get("protocol_errors")), float(m.get("torso", 0.0))],
		Vector2(40, 712), 17, MUTED)
	# 最近事件质量（3.1）+ 设备状态（4.2），缺失显示未知/--
	var phase_text: String = {"started": "开始", "peak": "峰值",
		"completed": "完成"}.get(last_phase, last_phase if last_phase != "" else "未知")
	var source_text: String = {"camera": "摄像头", "simulator": "模拟器"}.get(last_source, "")
	_txt("最近 %s · 置信 %s · 阶段 %s · 可见 %s%s" % [
		last_action if last_action != "" else "--",
		("--" if last_confidence < 0.0 else "%.2f" % last_confidence), phase_text,
		("--" if last_visibility < 0.0 else "%.2f" % last_visibility),
		(" · " + source_text) if source_text != "" else ""],
		Vector2(678, 686), 18, ORANGE if last_flash > 0.0 else INK)
	_txt("设备 %s · 帧 %s · 读取超时 %s" % [_device_text(state, diag, sub),
		_frame_size_text(diag), _read_timeout_text(diag)],
		Vector2(678, 712), 17, MUTED)
	# 动作计数（右下两列）
	var cx := 678.0
	for i in ACTIONS.size():
		var col := i % 4
		var rowi := i / 4
		var x := cx + col * 142.0
		var y := 540.0 + rowi * 40.0
		var action: String = ACTIONS[i][0]
		var flash := action == last_action and last_flash > 0.0
		if flash:
			_rect(Rect2(x - 8, y - 24, 132, 34), Color(ORANGE, 0.25 + 0.5 * last_flash), 10)
		_txt("%s %d" % [ACTIONS[i][1], int(counts.get(action, 0))],
			Vector2(x, y), 20, ORANGE if flash else INK)
	# 阈值条（左下，橙线=触发阈值）
	_bar(40, 536, 600, "髋高", float(m.get("hips_y", 0.0)), -0.5, 0.5, -0.18, "m")
	_bar(40, 572, 600, "左腕过肩", float(m.get("wrist_l", 0.0)), -0.6, 0.8, 0.25, "m")
	_bar(40, 608, 600, "右腕过肩", float(m.get("wrist_r", 0.0)), -0.6, 0.8, 0.25, "m")
	_bar(40, 644, 600, "踝离地", maxf(float(m.get("ankle_l", 0.0)), float(m.get("ankle_r", 0.0))), 0.0, 0.3, 0.06, "m")
