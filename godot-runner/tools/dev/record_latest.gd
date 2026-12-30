extends Node
## 最新版全流程录制驱动（--record-latest，由 home.gd 挂到 root 跨场景存活）
## 时间线约 30s：首页扫卡 -> 进跑酷大厅 -> 选人 -> 倒计时 -> demo 自动
## gameplay（--demo 驱动动作）-> 结算 -> 退出。合成按键走真实输入路径。

var t := 0.0
var step := 0
# [时刻, 键码]；键码 0 = 特殊动作（结算/退出，按序号区分）
const TIMELINE := [
	[1.0, KEY_RIGHT],   # 首页焦点 -> 律动
	[1.8, KEY_LEFT],    # 回到跑酷
	[2.6, KEY_ENTER],   # 进跑酷大厅
	[4.6, KEY_ENTER],   # 大厅 -> 选人
	[5.6, KEY_RIGHT],   # 换角色
	[6.6, KEY_RIGHT],   # 再换一个
	[7.6, KEY_ENTER],   # 确认 -> 倒计时（约 3.6s）
	[27.0, 0],          # 强制结算展示
	[30.2, -1],         # 退出
]

func _process(delta: float) -> void:
	t += delta
	while step < TIMELINE.size() and t >= float(TIMELINE[step][0]):
		var kc := int(TIMELINE[step][1])
		step += 1
		if kc > 0:
			var ev := InputEventKey.new()
			ev.keycode = kc as Key
			ev.pressed = true
			Input.parse_input_event(ev)
			var rel := InputEventKey.new()
			rel.keycode = kc as Key
			rel.pressed = false
			Input.parse_input_event(rel)
		elif kc == 0:
			var scene := get_tree().current_scene
			if scene != null and scene.has_method("_enter_state"):
				scene.call("_enter_state", "result")
		else:
			get_tree().quit()
