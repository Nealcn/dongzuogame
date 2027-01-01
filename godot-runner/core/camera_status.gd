class_name CameraStatus
extends CanvasLayer
## 摄像头状态 HUD（共享组件）：未连接/无画面/未检测到人/校准中（带进度）/
## 双人未就位/换位提示/已连接。setup(perception, expected_players) 后自更新。

var perception: PerceptionClient
var _dot: Panel
var _label: Label
var _bar: ProgressBar

const TEXTS := {
	"disconnected": "摄像头未连接 · 检查连接后到验证页重试",
	"no_frame": "摄像头无画面 · 检查遮挡与连接",
	"no_person": "未检测到人 · 请站到镜头前",
	"calibrating": "校准中 · 请站直不动",
	"waiting": "双人未就位 · 等待另一位玩家",
	"swapped": "双人换位 · 请回到左右位置",
	"tracking": "摄像头已连接",
}
const COLORS := {
	"disconnected": Color(0.75, 0.75, 0.75),
	"no_frame": Palettes.UI["orange"],
	"no_person": Palettes.UI["yellow"],
	"calibrating": Palettes.UI["yellow"],
	"waiting": Palettes.UI["yellow"],
	"swapped": Palettes.UI["orange"],
	"tracking": Palettes.UI["green"],
}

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
	var state := "disconnected" if perception == null else perception.conn_state()
	var override := PerceptionSupervisor.status_override()
	_label.text = override if override != "" and state == "disconnected" else TEXTS.get(state, state)
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = COLORS.get(state, Color.GRAY)
	dsb.set_corner_radius_all(7)
	_dot.add_theme_stylebox_override("panel", dsb)
	_bar.visible = state == "calibrating"
	if _bar.visible and perception != null:
		# 双人取进度慢的一位
		var p := 1.0
		for i in range(perception.expected_players):
			p = minf(p, perception.calib_progress(i))
		_bar.value = p
		_label.text = "%s %d%%" % [TEXTS[state], int(p * 100)]
