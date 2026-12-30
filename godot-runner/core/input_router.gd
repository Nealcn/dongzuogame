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
