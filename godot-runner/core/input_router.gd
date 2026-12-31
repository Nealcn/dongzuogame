class_name InputRouter
extends RefCounted
## 输入路由（架构阶段3）：键盘/感知 -> ActionEvent(player_id, kind)。
## 游戏只认 player_id + kind，不关心来源；双人各玩家可独立输入源。

const EVENT_TO_KIND := {"JUMP": "mudpit", "SQUAT": "bar",
	"RAISE_LEFT": "star_left", "RAISE_RIGHT": "star_right",
	"HAND_LEFT_UP": "star_left", "HAND_RIGHT_UP": "star_right",
	"PUNCH": "brick", "BALANCE": "beam", "HIGH_KNEE": "puddle"}

# player_id -> {keycode: kind 或 "item"}；单人 P1 额外接受方向键（split 时不接受，避免与 P2 冲突）
static func key_action(player_id: int, keycode: int, split_view: bool) -> String:
	if player_id == 0:
		match keycode:
			KEY_W: return "mudpit"
			KEY_S: return "bar"
			KEY_Q: return "star_left"
			KEY_E: return "star_right"
			KEY_F: return "brick"
			KEY_R: return "beam"
			KEY_T: return "puddle"
			KEY_SPACE: return "item"
			KEY_UP: return "" if split_view else "mudpit"
			KEY_DOWN: return "" if split_view else "bar"
	else:
		match keycode:
			KEY_UP: return "mudpit"
			KEY_DOWN: return "bar"
			KEY_1, KEY_KP_1: return "star_left"
			KEY_2, KEY_KP_2: return "star_right"
			KEY_3, KEY_KP_3: return "brick"
			KEY_4, KEY_KP_4: return "beam"
			KEY_5, KEY_KP_5: return "puddle"
			KEY_ENTER, KEY_KP_ENTER, KEY_KP_0: return "item"
	return ""

static func perception_kind(event_name: String) -> String:
	return EVENT_TO_KIND.get(event_name, "")

## --- 实例路由（OpenSpec 3.2/3.3）：bind 感知客户端，统一转发动作事件 ---
## 会话状态过滤：session_active=false 时只转发控制事件（手势导航/PAUSE），
## 正式判定事件不进游戏；置信度过滤默认 0=不过滤，>0 时低于阈值丢弃
## （旧感知端无 confidence 时 last_event_confidence=-1，视为未知不丢弃，
## 避免启用过滤后旧端事件全灭；控制事件不受置信度过滤）。
signal action_event(action: String, amplitude: float, t_event_game: float, player_id: int)

const CONTROL_EVENTS := ["RAISE_LEFT", "RAISE_RIGHT",
	"HAND_LEFT_UP", "HAND_RIGHT_UP", "PAUSE"]

var min_confidence := 0.0
var session_active := true
var filtered_session := 0
var filtered_confidence := 0
var forwarded := 0
var _perception: Node = null

func bind(perception: Node) -> void:
	if _perception != null and is_instance_valid(_perception) \
			and _perception.action_event.is_connected(_on_action):
		_perception.action_event.disconnect(_on_action)
	_perception = perception
	if perception != null and not perception.action_event.is_connected(_on_action):
		perception.action_event.connect(_on_action)

func set_session_active(active: bool) -> void:
	session_active = active

func _on_action(action: String, amplitude: float, t_event_game: float, player_id: int) -> void:
	if action.is_empty() or action.length() > 32 or player_id < 0 or player_id > 1:
		return
	var is_control := action in CONTROL_EVENTS
	if not session_active and not is_control:
		filtered_session += 1
		return
	if min_confidence > 0.0 and not is_control and _perception != null:
		var conf_v: Variant = _perception.get("last_event_confidence")
		if (conf_v is int or conf_v is float) and is_finite(float(conf_v)) \
				and float(conf_v) >= 0.0 and float(conf_v) < min_confidence:
			filtered_confidence += 1
			return
	forwarded += 1
	action_event.emit(action, amplitude, t_event_game, player_id)
