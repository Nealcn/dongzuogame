extends SceneTree
## 架构阶段3-5 自检：状态机/存档迁移/数据/输入路由。
## 运行: godot --headless --path . --script tools/arch_selftest.gd

var _fails := 0
var _count := 0

func _check(name: String, ok: bool) -> void:
	_count += 1
	print(("PASS " if ok else "FAIL ") + name)
	if not ok:
		_fails += 1

func _init() -> void:
	# 状态机：合法/非法/同状态重入
	var sm := StateMachine.runner()
	_check("sm lobby->select", sm.go("select") and sm.name() == "select")
	_check("sm select->play illegal", not sm.go("play") and sm.name() == "select")
	_check("sm select->select reenter", sm.go("select"))
	_check("sm select->countdown->play", sm.go("countdown") and sm.go("play"))
	_check("sm play->lobby", sm.go("lobby"))
	var rm := StateMachine.rhythm()
	_check("sm rhythm ready->play illegal", not rm.go("play"))
	_check("sm rhythm flow", rm.go("countin") and rm.go("play") and rm.go("result") and rm.go("ready"))
	# 存档：旧格式迁移/损坏回退/版本化往返
	var path := "user://arch_selftest.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"score": 123}))
	f.close()
	_check("save v0 migrate", int(SaveStore.load_data(path, {}).get("score", 0)) == 123)
	SaveStore.save_data(path, {"score": 456})
	_check("save v1 roundtrip", int(SaveStore.load_data(path, {}).get("score", 0)) == 456)
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("not json{{{")
	f.close()
	_check("save corrupt fallback", int(SaveStore.load_data(path, {"score": 7}).get("score", 0)) == 7)
	DirAccess.remove_absolute(path)
	# 数据资源完整性
	_check("data characters 9", RunnerData.MODELS.size() == 9
		and RunnerData.MODEL_PATHS.size() == 9 and RunnerData.MODEL_ANIMS.size() == 9)
	_check("data obstacles 7 kinds", RunnerData.LABELS.size() == 7
		and RunnerData.KIND_COLORS.size() == 7 and RunnerData.KINDS.size() == 8)
	_check("data songs/difficulties", RhythmData.SONGS.size() == 3
		and RhythmData.DIFFICULTIES.size() == 3 and RhythmData.ACTIONS.size() == 8)
	# 输入路由 player_id
	_check("input p1/p2 split", InputRouter.key_action(0, KEY_W, true) == "mudpit"
		and InputRouter.key_action(1, KEY_UP, true) == "mudpit"
		and InputRouter.key_action(0, KEY_UP, true) == ""
		and InputRouter.key_action(0, KEY_UP, false) == "mudpit"
		and InputRouter.key_action(1, KEY_3, true) == "brick")
	_check("input perception alias", InputRouter.perception_kind("HAND_LEFT_UP") == "star_left"
		and InputRouter.perception_kind("NOPE") == "")
	# 成就周报真实累计 + amplitude 质量评价
	var pp := "user://profile_selftest.json"
	DirAccess.remove_absolute(pp)
	var fresh := ProfileStore.record_session("runner", 600.0, 70.0, pp)
	ProfileStore.record_session("rhythm", 180.0, 25.0, pp)
	var prof := ProfileStore.load_profile(pp)
	var td := ProfileStore.today(prof)
	_check("profile today accumulate", int(td["minutes"]) == 13 and int(td["kcal"]) == 95
		and int(td["sessions"]) == 2 and int(td["streak"]) == 1)
	_check("profile first achievement", fresh.size() == 1
		and ProfileStore.achievements(prof)[0]["unlocked"])
	_check("profile week totals", ProfileStore.week(prof).size() == 7)
	DirAccess.remove_absolute(pp)
	_check("quality text tiers", RunnerView.quality_text(0.9) == "完美动作！"
		and RunnerView.quality_text(0.6) == "不错，继续！"
		and RunnerView.quality_text(0.3) == "再深一点！")
	# 多档案：新建切换各自成绩/累计隔离
	var mp := "user://profiles_selftest.json"
	DirAccess.remove_absolute(mp)
	ProfileStore.record_session("runner", 300.0, 40.0, mp)
	ProfileStore.save_best_runner(1000, 200, mp)
	var created := ProfileStore.create_profile("孩子", mp)
	_check("multi create+switch", not created.is_empty()
		and ProfileStore.load_profile(mp)["name"] == "孩子"
		and int(ProfileStore.best_runner(mp)["score"]) == 0
		and ProfileStore.today(ProfileStore.load_profile(mp))["sessions"] == 0)
	ProfileStore.record_session("rhythm", 120.0, 15.0, mp)
	_check("multi switch back isolation",
		ProfileStore.switch_profile("p1", mp)
		and int(ProfileStore.best_runner(mp)["score"]) == 1000
		and ProfileStore.today(ProfileStore.load_profile(mp))["sessions"] == 1
		and ProfileStore.list_profiles(mp).size() == 2)
	DirAccess.remove_absolute(mp)
	# 自适应画质：低帧降档/高帧升档不超上限/关闭回上限
	var aq := AdaptiveQuality.new()
	aq.reset(2)
	for i in range(30):
		aq.sample(30.0, 0.1, 2, true)
	_check("adaptive downgrade", aq.effective == 1)
	for i in range(200):
		aq.sample(60.0, 0.1, 2, true)
	_check("adaptive upgrade to ceiling", aq.effective == 2)
	for i in range(30):
		aq.sample(30.0, 0.1, 2, true)
	aq.sample(30.0, 0.1, 2, false)
	_check("adaptive disabled restores ceiling", aq.effective == 2)
	# 障碍种子：确定性 + 约束校验 + 多种子全过
	var seq1 := ObstacleGenerator.generate(20261230, 16, 8.5)
	var seq2 := ObstacleGenerator.generate(20261230, 16, 8.5)
	var same_seq: bool = seq1.size() == seq2.size()
	for i in range(seq1.size()):
		if seq1[i]["kind"] != seq2[i]["kind"] \
				or absf(float(seq1[i]["gap_m"]) - float(seq2[i]["gap_m"])) > 0.0001:
			same_seq = false
	_check("obstacle seed deterministic", same_seq)
	var all_valid := true
	for seed_v in [1, 42, 20261230, 777, 99999]:
		var v := ObstacleGenerator.validate(
			ObstacleGenerator.generate(seed_v, 16, 8.5), 8.5)
		if not v["violations"].is_empty():
			all_valid = false
	_check("obstacle constraints all seeds", all_valid)
	print("ARCH SELFTEST %d checks, %s" % [_count,
		"ALL PASS" if _fails == 0 else "%d FAIL" % _fails])
	quit(1 if _fails > 0 else 0)
