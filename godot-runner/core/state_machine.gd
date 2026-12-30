class_name StateMachine
extends RefCounted
## 枚举状态机（架构阶段4）：状态为枚举 + 允许转换表，非法转换拒绝并警告。
## 对外仍提供字符串名（state_name），既有文案/演示脚本不变。

var _names: Array = []
var _transitions: Dictionary = {}  # int -> Array[int]
var current: int = 0

func _init(names: Array, transitions: Dictionary, initial: int = 0) -> void:
	_names = names
	_transitions = transitions
	current = initial

func name() -> String:
	return _names[current]

func id_of(state_name: String) -> int:
	return _names.find(state_name)

func can_go(state_name: String) -> bool:
	var to := id_of(state_name)
	if to < 0:
		return false
	if to == current:
		return true  # 同状态重入（选人刷新/大厅刷新）合法
	return (_transitions.get(current, []) as Array).has(to)

func go(state_name: String) -> bool:
	if not can_go(state_name):
		push_warning("StateMachine: 非法转换 %s -> %s 已拒绝" % [name(), state_name])
		return false
	current = id_of(state_name)
	return true

# 跑酷状态集
static func runner() -> StateMachine:
	# LOBBY SELECT COUNTDOWN PLAY RESULT TUTORIAL TWO_PLAYER
	return StateMachine.new(
		["lobby", "select", "countdown", "play", "result", "tutorial", "two_player"],
		# lobby->countdown：分屏玩家 _ready 直进倒计时、录制/fxshot 同理（剖析发现曾被拒卡 lobby）
		{0: [1, 2, 5, 6], 1: [0, 2, 6], 2: [3, 0], 3: [4, 0, 2], 4: [2, 0, 1],
		 5: [0, 1, 2], 6: [0, 4, 2]})

# 律动状态集
static func rhythm() -> StateMachine:
	# READY COUNTIN PLAY RESULT
	return StateMachine.new(
		["ready", "countin", "play", "result"],
		{0: [1], 1: [2, 0], 2: [3, 0, 1], 3: [0, 1]})
