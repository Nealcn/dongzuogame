extends Control
## 延迟校准：跟拍 8 拍（90 BPM，前 4 拍预备），测动作事件相对拍点的
## 平均偏差，存 GameSettings.latency_offset_ms，判定补偿（见 PerceptionClient）。
## 摄像头事件（踏步/伸手/跳）或空格键均可；无摄像头时空格测的是按键延迟，
## 仅作流程验证。Esc 返回首页。

const BPM := 90.0
const COUNT_IN := 4
const BEATS := 8

var perception: PerceptionClient
var cam_status: CameraStatus
var _t0 := 0.0
var _started := false
var _diffs: Array = []  # 秒，正=动作晚于拍点
var _hit_beats := {}
var _result := ""
var _beep: AudioStreamPlayer
var _last_beat_idx := -1

## 纯逻辑：偏差样本（秒）-> 补偿 ms（去极值均值，钳 ±300）
static func compute_offset_ms(diffs: Array) -> int:
	if diffs.is_empty():
		return 0
	var sorted := diffs.duplicate()
	sorted.sort()
	if sorted.size() >= 5:
		sorted = sorted.slice(1, sorted.size() - 1)
	var sum := 0.0
	for d in sorted:
		sum += float(d)
	return clampi(int(round(sum / sorted.size() * 1000.0)), -300, 300)

func _ready() -> void:
	GameSettings.load_all()
	_beep = AudioStreamPlayer.new()
	_beep.stream = _make_beep()
	add_child(_beep)
	if not OS.has_feature("web"):
		perception = PerceptionClient.new()
		add_child(perception)
		# 调试例外（OpenSpec 3.2）：延迟校准直连感知信号测原始事件时刻，
		# 不经 InputRouter，避免会话/置信度过滤污染延迟样本。
		perception.action_event.connect(_on_event)
		cam_status = CameraStatus.new()
		add_child(cam_status)
		cam_status.setup(perception, 1)

func _make_beep() -> AudioStreamWAV:
	var rate := 22050
	var frames := int(rate * 0.09)
	var data := PackedByteArray()
	data.resize(frames)
	for i in range(frames):
		var env := 1.0 - float(i) / frames
		data[i] = int(128 + 90 * env * sin(TAU * 880.0 * i / rate))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav

func _beat_time(idx: int) -> float:
	return _t0 + idx * 60.0 / BPM

func _start() -> void:
	_started = true
	_diffs.clear()
	_hit_beats.clear()
	_result = ""
	_last_beat_idx = -1
	_t0 = Time.get_ticks_msec() / 1000.0 + 0.6

func _on_event(action: String, _amp: float, t_event_game: float, _pid: int) -> void:
	if action == "PAUSE":
		return
	_register_hit(t_event_game + GameSettings.latency_offset_ms / 1000.0)

func _register_hit(t_hit: float) -> void:
	if not _started or _result != "":
		return
	# 找最近的正式拍点（跳过预备拍），偏差 0.3s 内有效，每拍只记一次
	var best_idx := -1
	var best_diff := 999.0
	for i in range(COUNT_IN, COUNT_IN + BEATS):
		var d := t_hit - _beat_time(i)
		if absf(d) < absf(best_diff):
			best_diff = d
			best_idx = i
	if best_idx >= 0 and absf(best_diff) <= 0.3 and not _hit_beats.has(best_idx):
		_hit_beats[best_idx] = true
		_diffs.append(best_diff)
		queue_redraw()

func _finish() -> void:
	var ms := compute_offset_ms(_diffs)
	GameSettings.latency_offset_ms = ms
	GameSettings.save_all()
	_result = "校准完成：平均偏差 %d ms，已保存判定补偿\n（%d/%d 拍有效）回车重测 · Esc 返回" % [
		ms, _diffs.size(), BEATS]
	queue_redraw()

func _process(_delta: float) -> void:
	if not _started:
		return
	var now := Time.get_ticks_msec() / 1000.0
	var idx := int(floor((now - _t0) / (60.0 / BPM)))
	if idx != _last_beat_idx and idx >= 0 and idx < COUNT_IN + BEATS:
		_last_beat_idx = idx
		_beep.play()
	if _result == "" and now > _beat_time(COUNT_IN + BEATS) + 0.4:
		_finish()
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_ESCAPE:
			get_tree().change_scene_to_file("res://home.tscn")
		KEY_ENTER, KEY_KP_ENTER:
			_start()
		KEY_SPACE:
			if not _started or _result != "":
				_start()
			else:
				_register_hit(Time.get_ticks_msec() / 1000.0)

func _draw() -> void:
	var rect := get_rect()
	draw_rect(rect, Color(0.07, 0.1, 0.16))
	var font := get_theme_default_font()
	var cx := rect.size.x / 2.0
	draw_string(font, Vector2(cx - 160, 110), "延迟校准 · 跟拍 8 拍",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 44, Color.WHITE)
	draw_string(font, Vector2(cx - 330, 165),
		"听到拍子就踏步（或伸手/跳跃），前 4 拍预备；无摄像头可按空格验证流程",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(0.8, 0.87, 0.95))
	var now := Time.get_ticks_msec() / 1000.0
	# 拍点圆：预备拍灰、正式拍青，当前拍放大，命中变绿
	for i in range(COUNT_IN + BEATS):
		var x := cx - (COUNT_IN + BEATS - 1) * 42.0 + i * 84.0
		var col := Color(0.45, 0.5, 0.58) if i < COUNT_IN else Color(0.25, 0.8, 0.9)
		if _hit_beats.has(i):
			col = Color(0.3, 0.9, 0.45)
		var r := 26.0
		if _started and absf(now - _beat_time(i)) < 0.12:
			r = 38.0
		draw_circle(Vector2(x, 330), r, col)
	var info := ""
	if not _started:
		info = "回车或空格开始（当前补偿 %d ms）" % GameSettings.latency_offset_ms
	elif _result != "":
		info = _result
	else:
		info = "已记录 %d/%d 拍…" % [_diffs.size(), BEATS]
	draw_string(font, Vector2(cx - 300, 470), info,
		HORIZONTAL_ALIGNMENT_LEFT, 600, 28, Color(1, 0.9, 0.6))
