class_name ChartGenerator
extends RefCounted
## 律动谱面生成纯函数（架构阶段2）：同曲目+难度种子确定性生成，
## 与表现层解耦，可无头单测。生成规则与 RULES-rhythm.md §4 一致，
## 种子与抽取顺序保持 v27 不变（谱面不因抽取而改变，见下方约束修复说明）。
##
## 感知约束校验（架构 P1-1）：生成后 validate() 出报告——
## 1. 同动作最小间隔 >= same_action_min()（感知检测器冷却 0.30s，
##    半拍加音 0.25s 同动作连出会被冷却吞掉）；生成器对违规音符做
##    确定性换动作修复（保时刻/数量/难度动作集），修复后同动作违规为零。
## 2. 判定窗重叠：相邻音符间隔 < 2*GOOD_WIN(0.56s) 时两窗重叠。
##    困难副歌 120BPM 每拍 0.5s 本身即重叠，属玩法数值不改，
##    判定靠「最近音符 + 错动作不消耗」兜底；校验只报告不修复，
##    报告供后续调难度/判定窗时量化。

const Judgement := preload("res://logic/rhythm_judgement.gd")
const RhythmDataScript := preload("res://data/rhythm_data.gd")

## 动作集与约束统一来自 data/rhythm_songs.json（架构 P1-3 单一来源）。
## 这里只是委托别名，实现只在 RhythmData 一份。
static func step_actions() -> Array:
	return RhythmDataScript.step_actions()


static func hand_actions() -> Array:
	return RhythmDataScript.hand_actions()


static func easy_actions() -> Array:
	return RhythmDataScript.easy_actions()


static func same_action_min() -> float:
	return RhythmDataScript.same_action_min()


## song/diff 为 RhythmData.songs()/difficulties() 的字典项。
## 返回 {sections, beat_times, notes, song_dur, validation}。
static func generate(song: Dictionary, diff: Dictionary) -> Dictionary:
	var sections: Array = []
	var beat_times: Array = []
	var notes: Array = []
	var tcur := 0.0
	for spec in song["sections"]:
		var eff_bpm := int(round(float(diff["bpm"]) * float(spec[1]) / float(song["peak"])))
		var beats: int = int(spec[2]) * 4
		var spb := 60.0 / eff_bpm
		sections.append({"name": spec[0], "kind": spec[3], "bpm": eff_bpm,
			"beats": beats, "spb": spb, "start": tcur})
		for b in range(beats):
			beat_times.append(tcur + b * spb)
		tcur += beats * spb
	var song_dur := tcur
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(song["id"] + "_" + diff["id"] + "_v27")
	var total_beats := beat_times.size()
	var last_action := ""
	var repeat := 0
	var since_hand := 99
	for si in range(sections.size()):
		var sec: Dictionary = sections[si]
		var kind: String = sec["kind"]
		var interval := 1
		match diff["id"]:
			"easy":
				interval = 2 if kind in ["verse", "chorus"] else 4
			"normal":
				interval = 1 if kind in ["verse", "chorus"] else 2
			"hard":
				interval = 1 if kind in ["verse", "chorus"] else 2
		var beat := 0
		while beat < int(sec["beats"]):
			var global_beat := 0
			for sj in range(si):
				global_beat += int(sections[sj]["beats"])
			global_beat += beat
			# 首小节纯音乐引入、尾声末小节渐弱，均不出音符
			if global_beat < 4 or global_beat >= total_beats - 4:
				beat += 1
				continue
			if diff["id"] == "hard" and kind in ["verse", "chorus"] and beat % 4 == 0:
				# 困难组合串：4 拍一组动作串，副歌半拍加音
				var patterns := [
					["step_1", "step_2", "step_3", "step_4"],
					["step_4", "step_3", "step_2", "step_1"],
					["step_1", "step_4", "hand_lu", "step_4"],
					["hand_lu", "hand_ru", "hand_ld", "hand_rd"],
					["step_2", "step_3", "step_2", "step_3"],
					["step_1", "hand_lu", "step_4", "hand_ru"],
					["hand_ld", "step_3", "hand_rd", "step_2"],
					["hand_ru", "step_1", "step_4", "hand_lu"]]
				var pat: Array = patterns[rng.randi_range(0, patterns.size() - 1)]
				for k in range(4):
					if beat + k >= int(sec["beats"]):
						break
					var nt: float = float(sec["start"]) + (beat + k) * float(sec["spb"])
					notes.append({"action": pat[k], "time": nt, "bpm": sec["bpm"],
						"section": si, "judged": ""})
					if kind == "chorus" and k in [1, 3] and rng.randf() < 0.35:
						var off: String = ["step_1", "step_4", "hand_lu", "hand_ru"][rng.randi_range(0, 3)]
						notes.append({"action": off,
							"time": nt + float(sec["spb"]) * 0.5,
							"bpm": sec["bpm"], "section": si, "judged": ""})
				beat += 4
				continue
			if beat % interval != 0:
				beat += 1
				continue
			# 普通主歌/副歌少量休止拍（小节首拍不休）
			if diff["id"] == "normal" and kind in ["verse", "chorus"] \
					and beat % 4 != 0 and rng.randf() < (0.25 if kind == "verse" else 0.12):
				beat += 1
				continue
			var action := _pick_action(rng, diff["id"], kind, beat % 4,
				last_action, repeat, since_hand)
			repeat = repeat + 1 if action == last_action else 1
			last_action = action
			since_hand = 0 if action in hand_actions() else since_hand + 1
			notes.append({"action": action,
				"time": float(sec["start"]) + beat * float(sec["spb"]),
				"bpm": sec["bpm"], "section": si, "judged": ""})
			beat += 1
	notes.sort_custom(func(a, b): return float(a["time"]) < float(b["time"]))
	_repair_same_action(notes, diff["id"])
	return {"sections": sections, "beat_times": beat_times, "notes": notes,
		"song_dur": song_dur, "validation": validate(notes)}


static func _pick_action(rng: RandomNumberGenerator, diff_id: String, kind: String,
		beat_in_bar: int, last_action: String, repeat: int, since_hand: int) -> String:
	# 加权抽取：踏方块为主、手部四方位为辅；同动作不连出 3 次；
	# 简单只踏方块+上方位，普通/困难四方位全开（无拍手/扭腰）
	for tries in range(8):
		var r := rng.randf()
		var a := ""
		if diff_id == "easy":
			a = step_actions()[rng.randi_range(0, 3)] if r < 0.70 else \
				("hand_lu" if rng.randf() < 0.5 else "hand_ru")
		elif r < 0.56:
			a = step_actions()[rng.randi_range(0, 3)]
		elif kind in ["verse", "chorus"] or since_hand >= 4:
			a = hand_actions()[rng.randi_range(0, 3)]
		else:
			a = step_actions()[rng.randi_range(0, 3)]
		if a == last_action and repeat >= 2:
			continue
		return a
	return "step_1" if last_action != "step_1" else "step_4"


## 同动作间隔修复：间隔 < same_action_min() 的后一个音符换成确定性替代动作
## （不与前后音符同动作），保时刻/数量/难度动作集不变。
static func _repair_same_action(notes: Array, diff_id: String) -> void:
	var pool: Array = easy_actions() if diff_id == "easy" \
		else step_actions() + hand_actions()
	for i in range(1, notes.size()):
		var prev: Dictionary = notes[i - 1]
		var cur: Dictionary = notes[i]
		if cur["action"] != prev["action"]:
			continue
		if float(cur["time"]) - float(prev["time"]) >= same_action_min():
			continue
		var next_action := ""
		if i + 1 < notes.size():
			next_action = String(notes[i + 1]["action"])
		for k in range(pool.size()):
			var cand: String = pool[(i + k) % pool.size()]
			if cand != prev["action"] and cand != next_action:
				cur["action"] = cand
				break


## 感知约束校验报告：同动作最小间隔 + 判定窗重叠，逐项列出违规。
## 返回 {same_action_violations: [...], window_overlaps: [...],
##       min_same_action_gap, min_gap}；间隔为相邻音符时间差（秒）。
static func validate(notes: Array) -> Dictionary:
	var same_violations: Array = []
	var overlaps: Array = []
	var min_gap := 999.0
	var min_same_gap := 999.0
	var last_time_by_action := {}
	for i in range(notes.size()):
		var n: Dictionary = notes[i]
		var t := float(n["time"])
		var action := String(n["action"])
		if last_time_by_action.has(action):
			var gap := t - float(last_time_by_action[action])
			min_same_gap = minf(min_same_gap, gap)
			if gap < same_action_min():
				same_violations.append({"index": i, "action": action, "gap": gap})
		last_time_by_action[action] = t
		if i > 0:
			var gap2 := t - float(notes[i - 1]["time"])
			min_gap = minf(min_gap, gap2)
			if gap2 < Judgement.GOOD_WIN * 2.0:
				overlaps.append({"index": i, "gap": gap2})
	return {"same_action_violations": same_violations,
		"window_overlaps": overlaps,
		"min_same_action_gap": min_same_gap, "min_gap": min_gap}
