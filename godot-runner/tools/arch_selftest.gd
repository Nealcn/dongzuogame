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
	# 分屏玩家 _ready 直进倒计时（帧剖析发现曾被拒卡 lobby）
	_check("sm lobby->countdown (split)", sm.go("countdown") and sm.go("play"))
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
	DirAccess.remove_absolute(path + ".bak")  # 隔离：下面测无备份时的默认回退
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("not json{{{")
	f.close()
	_check("save corrupt fallback", int(SaveStore.load_data(path, {"score": 7}).get("score", 0)) == 7)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path + ".bak")
	DirAccess.remove_absolute(path + ".tmp")
	# 数据资源完整性
	_check("data characters 9", RunnerData.MODELS.size() == 9
		and RunnerData.MODEL_PATHS.size() == 9 and RunnerData.MODEL_ANIMS.size() == 9)
	_check("data obstacles 7 kinds", RunnerData.LABELS.size() == 7
		and RunnerData.KIND_COLORS.size() == 7 and RunnerData.KINDS.size() == 8)
	_check("data songs/difficulties", RhythmData.songs().size() == 3
		and RhythmData.difficulties().size() == 3 and RhythmData.ACTIONS.size() == 8)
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
	DirAccess.remove_absolute(pp + ".bak")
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
	DirAccess.remove_absolute(pp + ".bak")
	_check("quality text tiers", RunnerView.quality_text(0.9) == "完美动作！"
		and RunnerView.quality_text(0.6) == "不错，继续！"
		and RunnerView.quality_text(0.3) == "再深一点！")
	# 多档案：新建切换各自成绩/累计隔离
	var mp := "user://profiles_selftest.json"
	DirAccess.remove_absolute(mp)
	DirAccess.remove_absolute(mp + ".bak")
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
	DirAccess.remove_absolute(mp + ".bak")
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
	# 感知守护：模拟崩溃/假死/退避/放弃（注入时钟，不拉真进程）
	var sup := PerceptionSupervisor.new()
	_check("supervisor backoff schedule",
		PerceptionSupervisor.backoff_delay(1) == 0.5
		and PerceptionSupervisor.backoff_delay(2) == 1.0
		and PerceptionSupervisor.backoff_delay(3) == 2.0
		and PerceptionSupervisor.backoff_delay(9) == 4.0)
	sup.state = "running"
	sup._started_at = 0.0
	_check("supervisor healthy no action", sup.decide(10.0, true, 0.1) == "none"
		and sup.state == "running")
	_check("supervisor crash triggers restart", sup.decide(11.0, false, 9.9) == "restart")
	sup._schedule_restart(11.0)
	_check("supervisor backoff waits", sup.decide(11.2, false, 9.9) == "none")
	_check("supervisor restart within 5s", sup.decide(11.6, false, 9.9) == "restart")
	sup.state = "running"
	sup._started_at = 20.0
	sup._saw_frame = true
	_check("supervisor hang kill_restart", sup.decide(30.0, true, 9.0) == "kill_restart")
	sup.state = "starting"
	sup._started_at = 40.0
	sup._saw_frame = false
	_check("supervisor startup grace", sup.decide(48.0, true, 99.0) == "none")
	_check("supervisor startup timeout", sup.decide(53.0, true, 99.0) == "kill_restart")
	sup.restart_count = PerceptionSupervisor.MAX_RESTARTS
	sup.state = "running"
	_check("supervisor give up at max", sup.decide(60.0, false, 9.9) == "give_up")
	sup.state = "disabled"
	_check("supervisor disabled idle", sup.decide(61.0, false, 9.9) == "none")
	sup.free()
	# 稳定性审查回归：原子存档 .bak 回退 + 档案脏数据深清洗
	var sp := "user://arch_selftest_atomic.json"
	SaveStore.save_data(sp, {"score": 111})
	SaveStore.save_data(sp, {"score": 222})
	f = FileAccess.open(sp, FileAccess.WRITE)
	f.store_string("{\"version\":1,\"data\":{\"score\":")  # 模拟断电截断
	f.close()
	_check("save truncated falls back to bak",
		int(SaveStore.load_data(sp, {}).get("score", 0)) == 111)
	DirAccess.remove_absolute(sp)
	DirAccess.remove_absolute(sp + ".bak")
	var dirty := ProfileStore._normalize({"name": 123, "level": "x",
		"history": {"2026-12-30": "bad", "2026-12-29": {"seconds": "x", "kcal": 10}},
		"unlocked": [1, "first", "first"], "best_runner": "bad", "id": ""})
	_check("profile dirty data normalized",
		str(dirty["name"]) == "Neal" and int(dirty["level"]) == 1
		and (dirty["history"] as Dictionary).size() == 1
		and (dirty["unlocked"] as Array) == ["first"]
		and int(dirty["best_runner"]["score"]) == 0)
	_check("profile totals survive dirty history",
		ProfileStore.totals({"history": {"x": "bad"}})["sessions"] == 0)
	# 字体构建检查：Regular/Bold 两个字重的子集 cmap 都必须覆盖 UI 文案（缺字=豆腐块）
	for fp in ["res://assets/fonts/NotoSansSC-Bold-subset.ttf",
			"res://assets/fonts/NotoSansSC-Regular-subset.ttf"]:
		var missing := _font_missing_chars(fp)
		_check("font subset covers UI text " + fp.get_file()
			+ ("" if missing == "" else " missing:" + missing), missing == "")
	# 日志系统：分级落盘 + 导出包
	GameLog.info("selftest", "日志自检标记")
	GameLog.warn("selftest", "日志自检警告")
	var log_text := ""
	var lf := FileAccess.open(GameLog.today_path(), FileAccess.READ)
	if lf != null:
		log_text = lf.get_as_text()
	_check("log file written with levels",
		log_text.contains("[INFO ] [selftest] 日志自检标记")
		and log_text.contains("[WARN ] [selftest] 日志自检警告"))
	var bundle := GameLog.export_bundle()
	_check("log bundle exported", bundle != "" and FileAccess.file_exists(bundle))
	if bundle != "":
		DirAccess.remove_absolute(bundle)
	# 手势导航：保持 0.4s 触发 / 放手取消 / 双手确认 / 打叉返回 / 触发后锁定
	var gn := GestureNav.new()
	gn.active = true
	var got: Array = []
	gn.nav.connect(func(act: String) -> void: got.append(act))
	gn.feed_event("RAISE_LEFT", 0)
	gn.tick_manual(0.2, 0.3, 0.0, true)
	_check("gesture hold not yet", got.is_empty() and gn.progress > 0.4)
	gn.tick_manual(0.05, 0.0, 0.0, true)  # 放手取消
	_check("gesture release cancels", got.is_empty() and gn.candidate == "")
	gn.feed_event("HAND_RIGHT_UP", 0)
	gn.tick_manual(0.41, 0.0, 0.3, true)
	_check("gesture right after hold", got == ["right"])
	gn.feed_event("RAISE_LEFT", 0)  # 锁定中（手未放下）不连跳
	gn.tick_manual(0.41, 0.3, 0.3, true)
	_check("gesture locked until hands down", got == ["right"])
	gn.tick_manual(0.05, 0.0, 0.0, true)  # 双手放下解锁
	gn.feed_event("RAISE_LEFT", 0)
	gn.feed_event("RAISE_RIGHT", 0)  # 窗口内双手 -> 确认
	gn.tick_manual(0.41, 0.3, 0.3, true)
	_check("gesture both hands confirm", got == ["right", "confirm"])
	gn.tick_manual(0.05, 0.0, 0.0, true)
	gn.feed_event("PAUSE", 0)
	gn.tick_manual(0.41, 0.0, 0.0, false)
	_check("gesture cross arms back", got == ["right", "confirm", "back"])
	gn.tick_manual(1.3, 0.0, 0.0, false)  # 无指标超时解锁
	gn.feed_event("RAISE_LEFT", 1)  # P2 不导航
	_check("gesture p2 ignored", gn.candidate == "")
	GameSettings.gesture_nav = false
	gn.feed_event("RAISE_LEFT", 0)
	_check("gesture setting off", gn.candidate == "")
	GameSettings.gesture_nav = true
	gn.free()

	# InputRouter 实例路由：会话过滤/置信度过滤（默认不过滤）/控制事件直通
	var fake := PerceptionClient.new()
	root.add_child(fake)
	var router := InputRouter.new()
	var routed: Array = []
	router.action_event.connect(func(a: String, _amp: float, _t: float, _pid: int) -> void:
		routed.append(a))
	router.bind(fake)
	fake.last_event_confidence = 0.3
	fake.action_event.emit("SQUAT", 0.8, 0.0, 0)
	_check("router default no confidence filter", routed == ["SQUAT"])
	router.min_confidence = 0.5
	fake.action_event.emit("SQUAT", 0.8, 0.0, 0)
	fake.last_event_confidence = -1.0
	fake.action_event.emit("JUMP", 0.8, 0.0, 0)
	_check("router confidence filter, unknown kept",
		routed == ["SQUAT", "JUMP"] and router.filtered_confidence == 1)
	router.min_confidence = 0.0
	router.set_session_active(false)
	fake.action_event.emit("SQUAT", 0.8, 0.0, 0)
	fake.action_event.emit("RAISE_LEFT", 0.8, 0.0, 0)
	fake.action_event.emit("PAUSE", 0.8, 0.0, 0)
	_check("router session filter, control passes",
		routed == ["SQUAT", "JUMP", "RAISE_LEFT", "PAUSE"]
		and router.filtered_session == 1)
	router.set_session_active(true)
	fake.action_event.emit("SQUAT", 0.8, 0.0, 0)
	_check("router session resume", routed.size() == 5)
	fake.queue_free()
	print("ARCH SELFTEST %d checks, %s" % [_count,
		"ALL PASS" if _fails == 0 else "%d FAIL" % _fails])
	quit(1 if _fails > 0 else 0)

# 扫描 UI 源码字符串字面量（排除 addons/tools/.godot 与注释），
# 返回不在子集字体支持集内的非 ASCII 字串；与 tools/check_font.py 同口径。
func _font_missing_chars(font_path: String) -> String:
	var font: FontFile = load(font_path)
	var supported := {}
	for ch in font.get_supported_chars():
		supported[ch] = true
	var missing := {}
	var stack := ["res://"]
	while not stack.is_empty():
		var dir_path: String = stack.pop_back()
		var dir := DirAccess.open(dir_path)
		if dir == null:
			continue
		for sub in dir.get_directories():
			if sub not in ["addons", "tools", ".godot"]:
				stack.append(dir_path + sub + "/")
		for fn in dir.get_files():
			if not (fn.ends_with(".gd") or fn.ends_with(".tscn") or fn.ends_with(".cfg")):
				continue
			if fn == "ink_fruit_demo.gd":
				continue  # 水墨 Demo 自带衬线子集字体，不用主字体
			var text := FileAccess.get_file_as_string(dir_path + fn)
			for line in text.split("\n"):
				for lit in _string_literals(line):
					for ch in lit:
						if ch.unicode_at(0) > 127 and not supported.has(ch):
							missing[ch] = true
	var out := ""
	for ch in missing:
		out += ch
	return out

func _string_literals(line: String) -> Array:
	var out := []
	var quote := ""
	var buf := ""
	var i := 0
	while i < line.length():
		var c := line[i]
		if quote != "":
			if c == "\\":
				i += 2
				continue
			if c == quote:
				out.append(buf)
				buf = ""
				quote = ""
			else:
				buf += c
		elif c == "#":
			break
		elif c == "\"" or c == "'":
			quote = c
			buf = ""
		i += 1
	return out
