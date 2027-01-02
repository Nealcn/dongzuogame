class_name GestureNav
extends Control
## 手势导航（首页/选人/选歌）：举左手左移、举右手右移、双手上举确认、
## 交叉双臂（PAUSE 事件）返回。防误触：候选手势须保持 HOLD 秒，
## 保持状态由感知 debug 指标 wrist_l/wrist_r（腕过肩米数）持续校验，
## 手放下即取消；底部提示条 + 进度环实时反馈。触发后须双手放下才可再触发
## （无指标时靠超时解锁），防举着手连跳。键盘并存，互不影响。
## 设置 GameSettings.gesture_nav 开关；仅 P1 手势导航。

signal nav(action: String)  # left / right / confirm / back

const HOLD := 0.4            # 防误触保持时长（秒）
const BOTH_WINDOW := 0.35    # 双手先后上举合并为确认的窗口
const WRIST_UP := 0.06       # 腕过肩判定（米），低于感知触发阈值留迟滞
const UNLOCK_TIMEOUT := 1.2  # 无指标时触发后解锁超时
const HINT_TIME := 8.0       # 开场完整提示条停留时长；之后收成小胶囊（有候选手势时再展开）

var active := false
var perception: PerceptionClient
var candidate := ""          # left/right/confirm/back
var progress := 0.0          # 0..1
var _candidate_t := 0.0
var _locked := false
var _lock_t := 0.0
var _font: Font
var _demo_hold := false      # 截图演示：冻结进度环
var _hint_t := 0.0           # 开场完整提示条计时

const LABELS := {"left": "左移", "right": "右移", "confirm": "确认", "back": "返回"}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = load(UIStyle.FONT_REGULAR_PATH)

func setup(p_perception: PerceptionClient) -> void:
	perception = p_perception

func set_active(on: bool) -> void:
	if active != on:
		active = on
		_hint_t = 0.0
		reset()
		queue_redraw()

func reset() -> void:
	candidate = ""
	progress = 0.0
	_candidate_t = 0.0

func feed_event(action_name: String, player_id := 0) -> void:
	if not active or player_id != 0 or not GameSettings.gesture_nav:
		return
	if _locked:
		return
	match action_name:
		"RAISE_LEFT", "HAND_LEFT_UP":
			_start("confirm" if candidate == "right" and _candidate_t <= BOTH_WINDOW else "left")
		"RAISE_RIGHT", "HAND_RIGHT_UP":
			_start("confirm" if candidate == "left" and _candidate_t <= BOTH_WINDOW else "right")
		"PAUSE":
			_start("back")

func _start(kind: String) -> void:
	if candidate == kind:
		return
	candidate = kind
	progress = 0.0
	_candidate_t = 0.0
	queue_redraw()

## 纯逻辑步进（自检可直接喂）：metrics_fresh=false 表示无腕高指标
## （模拟器纯事件/指标断流），此时按事件本身持续计进度。
## 返回本步触发的导航动作（无则 ""），同时发 nav 信号。
func tick_manual(delta: float, wrist_l: float, wrist_r: float,
		metrics_fresh: bool) -> String:
	if _locked:
		_lock_t += delta
		if (metrics_fresh and wrist_l < WRIST_UP and wrist_r < WRIST_UP) \
				or _lock_t >= UNLOCK_TIMEOUT:
			_locked = false
		return ""
	if candidate == "" or not active or not GameSettings.gesture_nav:
		return ""
	_candidate_t += delta
	# 单手候选期间另一只手也举起 -> 升级双手确认（事件被消费时靠指标兜底）
	if metrics_fresh and candidate in ["left", "right"] \
			and wrist_l > WRIST_UP and wrist_r > WRIST_UP:
		candidate = "confirm"
		progress = 0.0
		_candidate_t = 0.0
	var sustained := true
	if metrics_fresh:
		match candidate:
			"left": sustained = wrist_l > WRIST_UP
			"right": sustained = wrist_r > WRIST_UP
			"confirm": sustained = wrist_l > WRIST_UP and wrist_r > WRIST_UP
			"back": sustained = true  # PAUSE 本身已在感知端保持 0.5s
	if not sustained:
		reset()
		queue_redraw()
		return ""
	progress = clampf(progress + delta / HOLD, 0.0, 1.0)
	queue_redraw()
	if progress >= 1.0:
		var done := candidate
		reset()
		_locked = true
		_lock_t = 0.0
		nav.emit(done)
		return done
	return ""

func _process(delta: float) -> void:
	if not active or _demo_hold:
		return
	if _hint_t < HINT_TIME + 0.5:
		_hint_t += delta
		queue_redraw()
	var wl := 0.0
	var wr := 0.0
	var fresh := false
	if perception != null:
		var dbg: Dictionary = perception.last_debug.get(0, {})
		if not dbg.is_empty() and perception.now_game() - float(dbg.get("at", -99.0)) < 0.5:
			var m: Dictionary = dbg.get("metrics", {})
			if m.has("wrist_l") and m.has("wrist_r"):
				wl = float(m["wrist_l"])
				wr = float(m["wrist_r"])
				fresh = true
	tick_manual(delta, wl, wr, fresh)

## 截图演示：直接摆出候选+进度环（不触发）
func demo_candidate(kind: String, prog: float) -> void:
	active = true
	candidate = kind
	progress = clampf(prog, 0.0, 1.0)
	_demo_hold = true
	queue_redraw()

func _draw() -> void:
	if not active or not GameSettings.gesture_nav or _font == null:
		return
	var vp := get_viewport_rect().size
	if candidate == "" and not _demo_hold and _hint_t >= HINT_TIME:
		# 收起态：只留小胶囊，不再让黑色长条常驻压住底部按钮
		var small_w := 92.0
		var small := Rect2((vp.x - small_w) / 2.0, vp.y - 40.0, small_w, 28.0)
		var sbs := StyleBoxFlat.new()
		sbs.bg_color = Color(Palettes.UI["ink"], 0.55)
		sbs.set_corner_radius_all(14)
		draw_style_box(sbs, small)
		var txt := "手势"
		var fw := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1,
			UIStyle.SIZE_CAPTION).x
		draw_string(_font, Vector2(small.get_center().x - fw / 2.0,
			small.position.y + 19.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1,
			UIStyle.SIZE_CAPTION, Color(1, 1, 1, 0.72))
		return
	var hint := "手势导航　举左手 ◀　举右手 ▶　双手上举确认　交叉双臂返回"
	var fs := UIStyle.SIZE_SECONDARY
	var tw := _font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pill_w := tw + 150.0
	var pill := Rect2((vp.x - pill_w) / 2.0, vp.y - 58.0, pill_w, 44.0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(Palettes.UI["ink"], 0.82)
	sb.set_corner_radius_all(22)
	draw_style_box(sb, pill)
	draw_string(_font, Vector2(pill.position.x + 24.0, pill.position.y + 30.0),
		hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	# 进度环：候选动作名 + 保持进度
	var center := Vector2(pill.end.x - 52.0, pill.get_center().y)
	draw_arc(center, 15.0, 0.0, TAU, 40, Color(1, 1, 1, 0.25), 4.0)
	if candidate != "":
		draw_arc(center, 15.0, -PI / 2.0, -PI / 2.0 + TAU * progress, 40,
			Palettes.UI["green_soft"], 4.0)
		var label: String = LABELS.get(candidate, "")
		var lw := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(_font, Vector2(center.x - 24.0 - lw, pill.position.y + 30.0),
			label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Palettes.UI["green_soft"])
