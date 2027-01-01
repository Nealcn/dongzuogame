class_name CameraStatus
extends CanvasLayer
## 摄像头状态 HUD（共享组件）+ 状态拆分（OpenSpec improve-game-experience 4.1–4.3）。
## camera（摄像头/感知链路）与 tracking（人像追踪）分开呈现、同一组件与同一文案：
##   state_parts(conn, sub, supervisor_state, calib) 为纯函数（perception_selftest 覆盖组合）；
##   文案集中在本文件（4.2）：未连接→检查摄像头/USB；无画面→重连中；未检测到人→后退一步让全身入镜；
##   校准中→带进度；双人等待/换位；正常→已检测到人。
## 首页（home_pages）、跑酷摄像头小窗（runner_hud_fx）、本 HUD、验证页（camera_check_view）共用。

var perception: PerceptionClient
var _dot: Panel
var _label: Label
var _bar: ProgressBar

const CAMERA_TEXTS := {
	"ok": "摄像头已连接",
	"no_frame": "摄像头无画面 · 重连中…（检查遮挡/连接）",
	"unavailable": "摄像头不可用 · 检查摄像头/USB",
	"disconnected": "摄像头未连接 · 检查摄像头/USB",
	"starting": "摄像头启动中…",
	"failed": "摄像头进程异常 · 请重启游戏",
	"not_found": "未找到摄像头程序",
	"disabled": "感知已关闭 · 在设置开启「摄像头自动启动」",
	"unknown": "摄像头状态未知",
}
const TRACKING_TEXTS := {
	"tracking": "检测正常 · 已检测到人",
	"no_person": "未检测到人 · 后退一步，让全身入镜",
	"calibrating": "校准中 · 站直不动",
	"waiting": "等待另一位玩家入镜",
	"swapped": "双人换位 · 回到自己的左右位置",
	"idle": "等待画面",
}


## 纯函数：conn = PerceptionClient.conn_state()；sub = subsystem_status()；
## sup = PerceptionSupervisor.state；calib = 0..1 校准进度（仅 calibrating 用）
static func state_parts(conn: String, sub: Dictionary, sup: String, calib: float = -1.0) -> Dictionary:
	var camera := "ok"
	if sup in ["starting", "restarting"]:
		camera = "starting"
	elif sup == "failed":
		camera = "failed"
	elif sup == "not_found":
		camera = "not_found"
	elif sup == "disabled":
		camera = "disabled"
	elif conn == "disconnected":
		camera = "disconnected"
	elif conn == "no_frame":
		camera = "no_frame"
	elif str(sub.get("camera", "")) == "unavailable":
		camera = "unavailable"
	elif conn == "":
		camera = "unknown"
	var tracking := conn
	if not TRACKING_TEXTS.has(tracking) or camera != "ok":
		# 摄像头/链路异常时不把原因误报成「未检测到人」
		tracking = "idle"
	var cam_text: String = CAMERA_TEXTS.get(camera, CAMERA_TEXTS["unknown"])
	var tr_text: String = TRACKING_TEXTS.get(tracking, TRACKING_TEXTS["idle"])
	if tracking == "calibrating" and calib >= 0.0:
		tr_text += " %d%%" % int(clampf(calib, 0.0, 1.0) * 100.0)
	var color: Color = Palettes.UI["green"]
	if camera != "ok":
		if camera in ["failed", "not_found", "unavailable"]:
			color = Palettes.UI["orange"]
		else:
			color = Palettes.UI["muted"]
	elif tracking in ["no_person", "calibrating", "waiting"]:
		color = Palettes.UI["yellow"]
	elif tracking == "swapped":
		color = Palettes.UI["orange"]
	elif tracking == "idle":
		color = Palettes.UI["muted"]
	return {"camera": camera, "tracking": tracking, "camera_text": cam_text,
		"tracking_text": tr_text, "text": "%s · %s" % [cam_text, tr_text], "color": color}


## 运行时组合（demo=验证页合成数据；perception 可为 null）
static func parts_for(perception: PerceptionClient, demo := false) -> Dictionary:
	var conn := ""
	var sub: Dictionary = {}
	var calib := -1.0
	if demo:
		conn = "tracking"
		sub = {"camera": "ok", "tracking": "ok"}
		calib = 1.0
	elif perception == null:
		conn = "disconnected"
	else:
		conn = perception.conn_state()
		sub = perception.subsystem_status()
		if conn == "calibrating":
			calib = 1.0
			for i in range(perception.expected_players):
				calib = minf(calib, perception.calib_progress(i))
	return state_parts(conn, sub, "running" if demo else PerceptionSupervisor.state_name(), calib)


## 一行文字（首页常驻胶囊 / 各玩法准备页 / 验证页共用同一文案）
static func line(perception: PerceptionClient, demo := false) -> String:
	return str(parts_for(perception, demo)["text"])


func setup(p_perception: PerceptionClient, expected_players := 1) -> void:
	perception = p_perception
	if perception != null:
		perception.expected_players = expected_players
	layer = 40
	var panel := PanelContainer.new()
	panel.position = Vector2(UIStyle.SAFE_MARGIN, UIStyle.SAFE_MARGIN)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(Palettes.UI["ink"], 0.72)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	panel.add_child(vb)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	vb.add_child(hb)
	_dot = Panel.new()
	_dot.custom_minimum_size = Vector2(14, 14)
	hb.add_child(_dot)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_color", Color.WHITE)
	hb.add_child(_label)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(220, 10)
	_bar.max_value = 1.0
	_bar.show_percentage = false
	_bar.visible = false
	vb.add_child(_bar)
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	if _label == null:
		return
	var parts := parts_for(perception)
	_label.text = str(parts["text"])
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = parts["color"]
	dsb.set_corner_radius_all(7)
	_dot.add_theme_stylebox_override("panel", dsb)
	_bar.visible = parts["tracking"] == "calibrating"
	if _bar.visible and perception != null:
		# 双人取进度慢的一位
		var p := 1.0
		for i in range(perception.expected_players):
			p = minf(p, perception.calib_progress(i))
		_bar.value = p
