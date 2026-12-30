class_name RhythmSession
extends RefCounted
## 律动一局的领域状态（架构阶段2）：谱面音符、分数/连击/判定计数。
## 纯逻辑、无节点；命中/Miss 发信号，表现层（rhythm.gd）监听做飘字/粒子/音效。
## 数值见 RULES-rhythm.md §5。

const Judgement := preload("res://logic/rhythm_judgement.gd")

signal note_hit(result: Dictionary)
signal note_missed(note: Dictionary)

var notes: Array = []
var score := 0
var combo := 0
var max_combo := 0
var n_perfect := 0
var n_good := 0
var n_miss := 0
var _next_idx := 0   # 下一未判定音符指针（谱面按时间排序，避免每帧全表扫描）
var _sweep_idx := 0  # Miss 结算指针（只向前推进）


func reset() -> void:
	_next_idx = 0
	_sweep_idx = 0
	score = 0
	combo = 0
	max_combo = 0
	n_perfect = 0
	n_good = 0
	n_miss = 0


func load_chart(chart_notes: Array) -> void:
	notes = chart_notes
	_next_idx = 0
	_sweep_idx = 0


## 演示切入：判定时刻之前的音符标记 skip，不计入结算。
func mark_skip_before(t: float) -> void:
	while _next_idx < notes.size() and float(notes[_next_idx]["time"]) < t:
		notes[_next_idx]["judged"] = "skip"
		_next_idx += 1
	_sweep_idx = maxi(_sweep_idx, _next_idx)


func next_note() -> Dictionary:
	while _next_idx < notes.size() and notes[_next_idx]["judged"] != "":
		_next_idx += 1
	return notes[_next_idx] if _next_idx < notes.size() else {}

func next_index() -> int:
	next_note()
	return _next_idx


## 动作判定。judge_t 为动作发生时刻的歌曲时间（延迟补偿后）。
## 返回 {status: "none"/"wrong"/"hit", note, dt, perfect, gain, combo,
## combo_milestone}。错动作不消耗音符、不清连击（儿童友好，RULES-rhythm §5）。
func judge(action: String, judge_t: float) -> Dictionary:
	var found := Judgement.nearest_note(notes, judge_t)
	if found.is_empty():
		return {"status": "none"}
	var note: Dictionary = found["note"]
	var dt: float = found["dt"]
	if note["action"] != action:
		return {"status": "wrong", "note": note, "dt": dt}
	var perfect := Judgement.is_perfect(dt)
	note["judged"] = "perfect" if perfect else "good"
	combo += 1
	max_combo = maxi(max_combo, combo)
	if perfect:
		n_perfect += 1
	else:
		n_good += 1
	var gain := Judgement.hit_gain(perfect, combo)
	score += gain
	var result := {"status": "hit", "action": action, "note": note, "dt": dt,
		"perfect": perfect, "gain": gain, "combo": combo,
		"combo_milestone": Judgement.is_combo_milestone(combo)}
	note_hit.emit(result)
	return result


## Miss 结算：超过判定窗未命中的音符逐个结算，连击清零。返回 Miss 音符数组。
func sweep_misses(song_t: float) -> Array:
	var missed: Array = []
	while _sweep_idx < notes.size():
		var n: Dictionary = notes[_sweep_idx]
		if song_t <= float(n["time"]) + Judgement.GOOD_WIN:
			break  # 谱面有序：后面的音符更晚，不必继续扫
		_sweep_idx += 1
		if n["judged"] == "":
			n["judged"] = "miss"
			n_miss += 1
			combo = 0
			missed.append(n)
			note_missed.emit(n)
	return missed


## 结算汇总：星级/命中/消耗，表现层负责存档与 UI。
func result_summary() -> Dictionary:
	var total := maxi(1, n_perfect + n_good + n_miss)
	var hit := n_perfect + n_good
	return {"score": score, "perfect": n_perfect, "good": n_good,
		"miss": n_miss, "max_combo": max_combo, "hit": hit, "total": total,
		"stars": Judgement.stars(hit, total),
		"kcal": Judgement.kcal(hit, max_combo)}
