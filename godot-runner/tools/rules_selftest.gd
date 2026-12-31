extends SceneTree
## 无头规则测试（架构阶段2）：合成事件断言 RULES.md / RULES-rhythm.md 验收项。
## 运行: godot --headless --path . --script tools/rules_selftest.gd
## 退出码 0 全过。只测纯逻辑层 logic/，不建场景、不播音频。

const RunSessionScript := preload("res://logic/run_session.gd")
const JudgementScript := preload("res://logic/judgement_system.gd")
const RhythmSessionScript := preload("res://logic/rhythm_session.gd")
const RhythmJudgementScript := preload("res://logic/rhythm_judgement.gd")
const ChartGeneratorScript := preload("res://logic/chart_generator.gd")
const RhythmDataScript := preload("res://data/rhythm_data.gd")
const CustomSongsScript := preload("res://logic/custom_songs.gd")

var _fails := 0
var _count := 0


func _check(name: String, ok: bool, detail := "") -> void:
	_count += 1
	print(("PASS " if ok else "FAIL ") + name + (" " + detail if detail != "" else ""))
	if not ok:
		_fails += 1


func _ob(kind: String, z: float, done := false, cleared := false) -> Dictionary:
	return {"kind": kind, "z": z, "done": done, "cleared": cleared}


func _note(action: String, time: float) -> Dictionary:
	return {"action": action, "time": time, "bpm": 120, "section": 0, "judged": ""}


func _init() -> void:
	_test_runner_window()
	_test_runner_resolve()
	_test_runner_items()
	_test_runner_advance()
	_test_rhythm_judge()
	_test_rhythm_result()
	_test_chart()
	_test_custom_chart()
	print("RULES SELFTEST %d checks, %s" % [_count,
		"ALL PASS" if _fails == 0 else "%d FAIL" % _fails])
	quit(1 if _fails > 0 else 0)


# RULES §4 判定窗口 / §3 星星左右 / 延迟回推
func _test_runner_window() -> void:
	var s = RunSessionScript.new()
	_check("window lower exclusive", s.try_clear("mudpit", [_ob("mudpit", -7.0)], 0.0) == -1)
	_check("window lower inside", s.try_clear("mudpit", [_ob("mudpit", -6.999)], 0.0) == 0)
	_check("window upper inside", s.try_clear("mudpit", [_ob("mudpit", 1.399)], 0.0) == 0)
	_check("window upper exclusive", s.try_clear("mudpit", [_ob("mudpit", 1.4)], 0.0) == -1)
	_check("wrong kind no clear", s.try_clear("bar", [_ob("mudpit", 0.0)], 0.0) == -1)
	_check("star left/right mismatch",
		s.try_clear("star_right", [_ob("star_left", 0.0)], 0.0) == -1
		and s.try_clear("star_left", [_ob("star_left", 0.0)], 0.0) == 0)
	_check("nearest obstacle wins",
		s.try_clear("bar", [_ob("mudpit", -5.0), _ob("bar", -1.0)], 0.0) == 1)
	_check("done/cleared skipped",
		s.try_clear("mudpit", [_ob("mudpit", 0.0, true), _ob("mudpit", -2.0, false, true)], 0.0) == -1)
	# 感知延迟回推：障碍现 z=1.0，事件年龄 0.2s -> 动作时刻 z=1-8.5*0.2=-0.7 窗口内；
	# 现 z=-6.5 年龄 0.2 -> 动作时刻 -8.2 窗口外（动作做早了不算）
	_check("latency age backtrack hit", s.try_clear("mudpit", [_ob("mudpit", 1.0)], 0.2) == 0)
	_check("latency age backtrack early", s.try_clear("mudpit", [_ob("mudpit", -6.5)], 0.2) == -1)
	_check("glide auto clear window",
		JudgementScript.glide_auto_clear(0.0)
		and not JudgementScript.glide_auto_clear(-7.0)
		and not JudgementScript.glide_auto_clear(1.4))
	_check("obstacle interval >= 1.2s",
		JudgementScript.obstacle_interval() >= 1.2,
		"%.2fs" % JudgementScript.obstacle_interval())


# RULES §5 计分/连击/生命/里程碑信号 / §10 护盾
func _test_runner_resolve() -> void:
	var s = RunSessionScript.new()
	var resolved_count := [0]
	s.obstacle_resolved.connect(func(_r): resolved_count[0] += 1)
	var r1: Dictionary = s.resolve_obstacle("mudpit", true, false, false, false)
	_check("success gain combo1", r1["success"] and r1["gain"] == 55 and s.score == 55)
	var r2: Dictionary = s.resolve_obstacle("bar", true, false, false, false)
	_check("success gain combo2", r2["gain"] == 60 and s.combo == 2 and s.max_combo == 2)
	for i in range(3):
		s.resolve_obstacle("brick", true, false, false, false)
	_check("combo5 milestone flag", s.combo == 5 and s.score == 55 + 60 + 65 + 70 + 75)
	var r_fail: Dictionary = s.resolve_obstacle("beam", false, false, false, false)
	_check("fail combo reset lives-1",
		not r_fail["success"] and s.combo == 0 and s.lives == 2 and s.max_combo == 5)
	# 护盾抵一次扣命，连击仍清零
	s.resolve_obstacle("mudpit", true, false, false, false)
	s.shield = true
	var r_shield: Dictionary = s.resolve_obstacle("bar", false, false, false, false)
	_check("shield blocks life loss",
		r_shield["shield_blocked"] and s.lives == 2 and s.combo == 0 and not s.shield)
	# 双倍分
	s.double_t = 10.0
	var r_double: Dictionary = s.resolve_obstacle("puddle", true, false, false, false)
	_check("double score gain", r_double["gain"] == 110)
	# 演示 will_fail：无动作未滑行判失败；已 cleared 仍按演示失败（原逻辑）
	var s2 = RunSessionScript.new()
	_check("demo will_fail", not s2.resolve_obstacle("brick", true, true, true, false)["success"])
	_check("demo will_fail action active",
		s2.resolve_obstacle("brick", true, true, true, true)["success"])
	# 命归零
	var s3 = RunSessionScript.new()
	for i in range(3):
		s3.resolve_obstacle("mudpit", false, false, false, false)
	_check("lives zero after 3 fails", s3.lives == 0)
	_check("resolved signal emitted", resolved_count[0] == 9)
	_check("kcal formula", absf(JudgementScript.kcal(1000.0, 10) - 59.0) < 0.001)
	# 道具资格：摘星必得 / 每 3 次成功
	_check("grant eligible star", JudgementScript.grant_eligible("star_left", 1))
	_check("grant eligible every3", JudgementScript.grant_eligible("mudpit", 3)
		and not JudgementScript.grant_eligible("mudpit", 2))


# RULES §10 道具发放/使用/砖墙放置
func _test_runner_items() -> void:
	var s = RunSessionScript.new()
	var granted := []
	s.item_granted.connect(func(r): granted.append(r))
	var provider_calls := [0]
	var provider := func() -> String:
		provider_calls[0] += 1
		return "glide"
	var g1: Dictionary = s.grant_item(provider)
	_check("grant item empty slot", g1["granted"] and s.item == "glide")
	var g2: Dictionary = s.grant_item(provider)
	_check("grant item full +20 no replace",
		not g2["granted"] and s.score == 20 and s.item == "glide"
		and provider_calls[0] == 1)
	var used := []
	s.item_used.connect(func(u): used.append(u))
	_check("use glide sets timer", s.use_item() == "glide" and s.glide_t == 5.0
		and s.item == "" and used == ["glide"])
	_check("glide speed mult", absf(s.speed_now() - 8.5 * 1.45) < 0.001)
	_check("use empty item noop", s.use_item() == "")
	s.item = "shield"
	s.use_item()
	_check("use shield", s.shield)
	s.item = "double"
	s.use_item()
	_check("use double timer", s.double_t == 30.0)
	_check("item signals", granted.size() == 2)
	# 砖墙放置间距
	_check("attack z no clash", JudgementScript.attack_z([-30.0, -5.0]) == -16.0)
	_check("attack z avoids clash", JudgementScript.attack_z([-16.0]) == -23.0)
	_check("attack z gap >= 7", absf(JudgementScript.attack_z([-20.0, -13.0]) - (-20.0)) >= 7.0
		or JudgementScript.attack_z([-20.0, -13.0]) == -27.0)


# RULES §5 里程碑 / §9.6 帧率无关
func _test_runner_advance() -> void:
	var dists := []
	for fps in [30, 60, 144]:
		var s = RunSessionScript.new()
		var milestones := [0]
		s.milestone_reached.connect(func(_m): milestones[0] += 1)
		var steps := int(20.0 * fps)
		for i in range(steps):
			s.advance(1.0 / fps)
		dists.append(s.dist)
		_check("milestone once 20s fps%d" % fps, milestones[0] == 1 and s.milestone_m == 200)
	_check("frame rate independent dist",
		absf(dists[0] - dists[1]) < 0.01 and absf(dists[1] - dists[2]) < 0.01,
		"%.3f/%.3f/%.3f" % dists)
	var s = RunSessionScript.new()
	s.glide_t = 0.05
	var adv: Dictionary = s.advance(0.1)
	_check("glide expiry reported", adv["glide_expired"] and s.glide_t <= 0.0)
	s.reset()
	_check("reset clears state", s.score == 0 and s.lives == 3 and s.dist == 0.0
		and s.item == "" and s.milestone_m == 100)


# RULES-rhythm §5 判定窗/计分/错动作/连击里程碑/Miss
func _test_rhythm_judge() -> void:
	_check("windows match rules doc",
		RhythmJudgementScript.PERFECT_WIN == 0.12
		and RhythmJudgementScript.GOOD_WIN == 0.28)
	var s = RhythmSessionScript.new()
	s.load_chart([_note("step_1", 10.0), _note("hand_lu", 12.0),
		_note("step_4", 14.0), _note("hand_rd", 16.0)])
	var hits := [0]
	s.note_hit.connect(func(_r): hits[0] += 1)
	var r_perfect: Dictionary = s.judge("step_1", 10.12)
	_check("perfect boundary 0.12", r_perfect["status"] == "hit"
		and r_perfect["perfect"] and r_perfect["gain"] == 102 and s.score == 102)
	var r_good: Dictionary = s.judge("hand_lu", 12.28)
	_check("good boundary 0.28", r_good["status"] == "hit"
		and not r_good["perfect"] and r_good["gain"] == 64)
	# 错动作不消耗、不清连击，可改对
	var r_wrong: Dictionary = s.judge("step_1", 14.0)
	_check("wrong action not consumed", r_wrong["status"] == "wrong"
		and s.combo == 2 and s.notes[2]["judged"] == "")
	var r_fix: Dictionary = s.judge("step_4", 14.05)
	_check("wrong then correct hits", r_fix["status"] == "hit" and s.combo == 3)
	# 窗口外不判定
	_check("outside window none", s.judge("hand_rd", 16.29)["status"] == "none"
		and s.notes[3]["judged"] == "")
	# Miss 结算清连击
	var misses := [0]
	s.note_missed.connect(func(_n): misses[0] += 1)
	var swept: Array = s.sweep_misses(16.29)
	_check("miss sweep", swept.size() == 1 and s.n_miss == 1 and s.combo == 0
		and misses[0] == 1)
	_check("hit signal count", hits[0] == 3)
	# 最近音符优先（重叠窗）
	var s2 = RhythmSessionScript.new()
	s2.load_chart([_note("step_1", 10.0), _note("step_2", 10.25)])
	_check("nearest note in overlap", s2.judge("step_2", 10.20)["status"] == "hit")
	# 连击里程碑 8
	var s3 = RhythmSessionScript.new()
	var chart: Array = []
	for i in range(8):
		chart.append(_note("step_1", 10.0 + i))
	s3.load_chart(chart)
	var last: Dictionary = {}
	for i in range(8):
		last = s3.judge("step_1", 10.0 + i)
	_check("combo milestone 8", last["combo_milestone"] and s3.max_combo == 8)
	# 演示 skip 不计结算
	var s4 = RhythmSessionScript.new()
	s4.load_chart([_note("step_1", 1.0), _note("step_2", 5.0)])
	s4.mark_skip_before(3.0)
	_check("skip before seek", s4.notes[0]["judged"] == "skip"
		and s4.next_note()["action"] == "step_2")


# RULES-rhythm §5 星级/消耗
func _test_rhythm_result() -> void:
	_check("stars thresholds",
		RhythmJudgementScript.stars(9, 10) == 3
		and RhythmJudgementScript.stars(7, 10) == 2
		and RhythmJudgementScript.stars(4, 10) == 1
		and RhythmJudgementScript.stars(3, 10) == 0)
	_check("rhythm kcal", absf(RhythmJudgementScript.kcal(10, 5) - 4.5) < 0.001)
	var s = RhythmSessionScript.new()
	s.n_perfect = 8
	s.n_good = 1
	s.n_miss = 1
	s.max_combo = 9
	var sum: Dictionary = s.result_summary()
	_check("result summary", sum["stars"] == 3 and sum["hit"] == 9
		and sum["total"] == 10)


# RULES-rhythm §4 谱面确定性/难度动作集 + 感知约束校验
func _test_chart() -> void:
	var songs: Array = RhythmDataScript.songs()
	var diffs: Array = RhythmDataScript.difficulties()
	var expected_counts := [[106, 185, 225], [106, 194, 229], [106, 192, 227]]
	for si in range(songs.size()):
		for di in range(diffs.size()):
			var chart: Dictionary = ChartGeneratorScript.generate(songs[si], diffs[di])
			var notes: Array = chart["notes"]
			var label := "%s/%s" % [songs[si]["id"], diffs[di]["id"]]
			_check("chart count " + label, notes.size() == expected_counts[si][di],
				"got %d" % notes.size())
			_check("chart duration " + label,
				chart["song_dur"] > 125.0 and chart["song_dur"] < 180.0,
				"%.1fs" % chart["song_dur"])
			var validation: Dictionary = chart["validation"]
			_check("chart same-action constraint " + label,
				validation["same_action_violations"].is_empty(),
				"min_same_gap=%.3f" % validation["min_same_action_gap"])
			if diffs[di]["id"] == "easy":
				var ok := true
				for n in notes:
					if n["action"] not in ChartGeneratorScript.easy_actions():
						ok = false
				_check("easy action set " + label, ok)
			if diffs[di]["id"] == "hard":
				_check("hard half-beat notes " + label,
					validation["min_gap"] < 0.30,
					"min_gap=%.3f overlaps=%d" % [validation["min_gap"],
						validation["window_overlaps"].size()])
	# 确定性：同组合两次生成逐音符一致
	var a: Dictionary = ChartGeneratorScript.generate(songs[0], diffs[2])
	var b: Dictionary = ChartGeneratorScript.generate(songs[0], diffs[2])
	var same: bool = a["notes"].size() == b["notes"].size()
	if same:
		for i in range(a["notes"].size()):
			if a["notes"][i]["action"] != b["notes"][i]["action"] \
					or absf(float(a["notes"][i]["time"])
						- float(b["notes"][i]["time"])) > 0.0001:
				same = false
				break
	_check("chart deterministic", same)
	# 校验器本身：合成违规能检出
	var bad: Array = [_note("step_1", 10.0), _note("step_1", 10.25),
		_note("step_2", 10.40)]
	var v: Dictionary = ChartGeneratorScript.validate(bad)
	_check("validator detects same-action violation",
		v["same_action_violations"].size() == 1)
	_check("validator detects window overlap", v["window_overlaps"].size() == 2)
	var good: Array = [_note("step_1", 10.0), _note("step_2", 11.0),
		_note("step_1", 12.0)]
	var v2: Dictionary = ChartGeneratorScript.validate(good)
	_check("validator clean chart", v2["same_action_violations"].is_empty()
		and v2["window_overlaps"].is_empty())


# 自选歌曲包：chart.json 结构 -> 运行时谱面（过滤非法动作/越界时刻，约束校验）
func _test_custom_chart() -> void:
	var entry := {"id": "custom:test", "title": "测试歌", "custom": true,
		"audio_path": "user://custom_songs/test/audio.ogg",
		"chart": {"title": "测试歌", "bpm": 100.0, "duration": 60.0,
			"audio_file": "audio.ogg", "beats": [0.0, 0.6, 1.2, 1.8],
			"charts": {"normal": [
				{"time": 0.6, "action": "step_1"},
				{"time": 1.2, "action": "hand_ru"},
				{"time": 1.8, "action": "jump"},  # 非法动作应过滤
				{"time": 99.0, "action": "step_2"}]}}}  # 越界应过滤
	var chart: Dictionary = CustomSongsScript.build_chart(entry, "normal")
	_check("custom chart notes filtered", chart["notes"].size() == 2,
		"got %d" % chart["notes"].size())
	_check("custom chart duration", absf(float(chart["song_dur"]) - 60.0) < 0.01)
	_check("custom chart beats", chart["beat_times"].size() == 4)
	_check("custom chart sections", chart["sections"].size() == 1
		and int(chart["sections"][0]["bpm"]) == 100)
	_check("custom chart constraint clean",
		chart["validation"]["same_action_violations"].is_empty())
	var empty: Dictionary = CustomSongsScript.build_chart(entry, "hard")
	_check("custom chart missing difficulty empty", empty["notes"].is_empty())
