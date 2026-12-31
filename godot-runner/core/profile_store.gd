class_name ProfileStore
extends RefCounted
## 多档案账号/成就/周报：user://profiles.json {active_id, profiles:[...]}，
## 每档案独立 history/unlocked/best_runner/best_rhythm。
## 旧单档案 profile.json + best.json + rhythm_best.json 首次自动迁移为第一个档案。
const PATH := "user://profiles.json"
const LEGACY_PATH := "user://profile.json"
const MAX_PROFILES := 6
const DEFAULTS := {"name": "Neal", "level": 1, "history": {}, "unlocked": [],
	"best_runner": {"score": 0, "dist": 0}, "best_rhythm": {}, "best_fruit": {"score": 0},
	"best_basketball": {"score": 0}}
const ACHIEVEMENTS := [
	["first", "初次运动", "完成第 1 次运动", "sessions", 1],
	["sessions20", "天天运动", "累计运动 20 次", "sessions", 20],
	["minutes100", "分钟达人", "累计运动 100 分钟", "minutes", 100],
	["kcal1000", "热量高手", "累计消耗 1000 千卡", "kcal", 1000],
	["streak7", "一周不断", "连续运动 7 天", "streak", 7],
	["runner10", "跑酷达人", "完成 10 局跑酷", "runner", 10],
	["rhythm10", "节奏达人", "完成 10 局律动", "rhythm", 10],
	["minutes300", "运动健将", "累计运动 300 分钟", "minutes", 300],
]


static func _finite(v: Variant, fallback := 0.0) -> float:
	if v is int or v is float:
		var f := float(v)
		if is_finite(f):
			return f
	return fallback

static func _normalize(p: Dictionary) -> Dictionary:
	# 深清洗：存档被手改/旧版写坏时，嵌套字段类型不对也不能让 totals/home 崩溃。
	var out := DEFAULTS.duplicate(true)
	var name_v: Variant = p.get("name", "Neal")
	out["name"] = (name_v as String).left(24) if name_v is String and not (name_v as String).strip_edges().is_empty() else "Neal"
	out["level"] = clampi(int(_finite(p.get("level"), 1.0)), 1, 999)
	var hist := {}
	var raw_hist: Variant = p.get("history", {})
	if raw_hist is Dictionary:
		var keys: Array = raw_hist.keys()
		keys.sort()  # 只保留最近约两年，防历史无限增长拖慢每次结算的 totals 扫描
		for k in keys.slice(maxi(0, keys.size() - 730)):
			var e: Variant = raw_hist[k]
			if k is String and e is Dictionary:
				hist[k] = {
					"seconds": clampf(_finite(e.get("seconds")), 0.0, 86400.0),
					"kcal": clampf(_finite(e.get("kcal")), 0.0, 20000.0),
					"sessions": clampi(int(_finite(e.get("sessions"))), 0, 1000),
					"runner": clampi(int(_finite(e.get("runner"))), 0, 1000),
					"rhythm": clampi(int(_finite(e.get("rhythm"))), 0, 1000)}
	out["history"] = hist
	var unlocked: Array = []
	var raw_unlocked: Variant = p.get("unlocked", [])
	if raw_unlocked is Array:
		for u in raw_unlocked.slice(0, 64):
			if u is String and not unlocked.has(u):
				unlocked.append(u)
	out["unlocked"] = unlocked
	var br: Variant = p.get("best_runner", {})
	out["best_runner"] = {
		"score": clampi(int(_finite(br.get("score") if br is Dictionary else 0)), 0, 100000000),
		"dist": clampi(int(_finite(br.get("dist") if br is Dictionary else 0)), 0, 100000000)}
	var brh: Variant = p.get("best_rhythm", {})
	out["best_rhythm"] = brh.duplicate(true) if brh is Dictionary else {}
	var bf: Variant = p.get("best_fruit", {})
	out["best_fruit"] = {"score": clampi(int(_finite(bf.get("score") if bf is Dictionary else 0)),
		0, 100000000)}
	var bball: Variant = p.get("best_basketball", {})
	out["best_basketball"] = {"score": clampi(int(_finite(bball.get("score") if bball is Dictionary else 0)),
		0, 100000000)}
	var id_v: Variant = p.get("id", "")
	out["id"] = (id_v as String).left(32) if id_v is String and not (id_v as String).is_empty() else "p1"
	return out


static func load_all(path := PATH) -> Dictionary:
	var d := SaveStore.load_data(path, {})
	if d.get("profiles") is Array and not d["profiles"].is_empty():
		var profiles: Array = []
		var seen_ids := {}
		for p in d["profiles"].slice(0, MAX_PROFILES):
			if p is Dictionary:
				var np := _normalize(p)
				while seen_ids.has(np["id"]):  # 重复 id 会让切换/保存串档，强制唯一
					np["id"] = str(np["id"]) + "x"
				seen_ids[np["id"]] = true
				profiles.append(np)
		if profiles.is_empty():
			profiles.append(_normalize({}))
		var active := str(d.get("active_id", profiles[0]["id"]))
		var found := false
		for p in profiles:
			if p["id"] == active:
				found = true
		if not found:
			active = profiles[0]["id"]
		return {"active_id": active, "profiles": profiles}
	# 迁移旧单档案（仅默认路径读旧文件，测试自定义路径从空白开始）
	var first := _normalize({})
	if path == PATH:
		first = _normalize(SaveStore.load_data(LEGACY_PATH, {}))
		first["best_runner"] = SaveStore.load_data("user://best.json",
			{"score": 0, "dist": 0})
		var rb := SaveStore.load_data("user://rhythm_best.json", {})
		if rb.has("score"):
			rb = {"neon": {"normal": rb}}
		first["best_rhythm"] = rb
	first["id"] = "p1"
	var data := {"active_id": "p1", "profiles": [first]}
	save_all(data, path)
	return data


static func save_all(data: Dictionary, path := PATH) -> void:
	SaveStore.save_data(path, data)


static func list_profiles(path := PATH) -> Array:
	return load_all(path)["profiles"]


static func active_id(path := PATH) -> String:
	return str(load_all(path)["active_id"])


static func load_profile(path := PATH) -> Dictionary:
	var data := load_all(path)
	for p in data["profiles"]:
		if p["id"] == data["active_id"]:
			return p
	return data["profiles"][0]


static func save_profile(p: Dictionary, path := PATH) -> void:
	var data := load_all(path)
	var norm := _normalize(p)
	for i in range(data["profiles"].size()):
		if data["profiles"][i]["id"] == norm["id"]:
			data["profiles"][i] = norm
			save_all(data, path)
			return
	if data["profiles"].size() >= MAX_PROFILES:
		return  # 档案上限同样约束 save_profile 的追加路径，防绕过 create 上限
	data["profiles"].append(norm)
	save_all(data, path)


static func create_profile(name: String, path := PATH) -> Dictionary:
	var data := load_all(path)
	if data["profiles"].size() >= MAX_PROFILES:
		return {}
	var names := {}
	for p in data["profiles"]:
		names[str(p["name"])] = true
	var final_name := name.strip_edges()
	if final_name == "":
		final_name = "家人"
	if names.has(final_name):
		var n := 2
		while names.has(final_name + str(n)):
			n += 1
		final_name = final_name + str(n)
	var p := _normalize({"name": final_name})
	p["id"] = "p%d" % (data["profiles"].size() + 1)
	while _id_exists(data, p["id"]):
		p["id"] = p["id"] + "x"
	data["profiles"].append(p)
	data["active_id"] = p["id"]
	save_all(data, path)
	return p


static func _id_exists(data: Dictionary, pid: String) -> bool:
	for p in data["profiles"]:
		if p["id"] == pid:
			return true
	return false


static func switch_profile(pid: String, path := PATH) -> bool:
	var data := load_all(path)
	if not _id_exists(data, pid):
		return false
	data["active_id"] = pid
	save_all(data, path)
	return true


static func best_runner(path := PATH) -> Dictionary:
	return load_profile(path).get("best_runner", {"score": 0, "dist": 0})


static func save_best_runner(score: int, dist: int, path := PATH) -> Dictionary:
	var p := load_profile(path)
	var best: Dictionary = p.get("best_runner", {"score": 0, "dist": 0})
	if score > int(best.get("score", 0)):
		best = {"score": score, "dist": dist}
		p["best_runner"] = best
		save_profile(p, path)
	return best


static func best_rhythm(path := PATH) -> Dictionary:
	return load_profile(path).get("best_rhythm", {})


static func save_best_rhythm(best_all: Dictionary, path := PATH) -> void:
	var p := load_profile(path)
	p["best_rhythm"] = best_all
	save_profile(p, path)


static func best_fruit(path := PATH) -> int:
	var b: Variant = load_profile(path).get("best_fruit", {})
	return int(b.get("score", 0)) if b is Dictionary else 0


static func save_best_fruit(score: int, path := PATH) -> void:
	var p := load_profile(path)
	var cur: Variant = p.get("best_fruit", {})
	if score > (int(cur.get("score", 0)) if cur is Dictionary else 0):
		p["best_fruit"] = {"score": score}
		save_profile(p, path)


static func best_basketball(path := PATH) -> int:
	var b: Variant = load_profile(path).get("best_basketball", {})
	return int(b.get("score", 0)) if b is Dictionary else 0


static func save_best_basketball(score: int, path := PATH) -> void:
	var p := load_profile(path)
	var cur: Variant = p.get("best_basketball", {})
	if score > (int(cur.get("score", 0)) if cur is Dictionary else 0):
		p["best_basketball"] = {"score": score}
		save_profile(p, path)


static func date_key(offset_days := 0) -> String:
	var t := Time.get_unix_time_from_system() + offset_days * 86400
	return Time.get_date_string_from_unix_time(int(t))

static func totals(p: Dictionary) -> Dictionary:
	var out := {"seconds": 0.0, "kcal": 0.0, "sessions": 0, "runner": 0, "rhythm": 0}
	var hist0: Dictionary = p.get("history", {}) if p.get("history", {}) is Dictionary else {}
	for d in hist0:
		if not (hist0[d] is Dictionary):
			continue
		var e: Dictionary = hist0[d]
		out["seconds"] += float(e.get("seconds", 0))
		out["kcal"] += float(e.get("kcal", 0))
		out["sessions"] += int(e.get("sessions", 0))
		out["runner"] += int(e.get("runner", 0))
		out["rhythm"] += int(e.get("rhythm", 0))
	out["minutes"] = float(out["seconds"]) / 60.0
	out["streak"] = streak(p)
	return out

static func streak(p: Dictionary) -> int:
	var hist: Dictionary = p.get("history", {}) if p.get("history", {}) is Dictionary else {}
	var start := 0
	if not hist.has(date_key(0)):
		start = -1  # 今天还没运动不中断， 从昨天起算
	var n := 0
	while hist.has(date_key(start - n)):
		n += 1
	return n

static func today(p: Dictionary) -> Dictionary:
	var hist1: Dictionary = p.get("history", {}) if p.get("history", {}) is Dictionary else {}
	var e: Dictionary = hist1.get(date_key(0), {}) if hist1.get(date_key(0), {}) is Dictionary else {}
	return {"minutes": int(float(e.get("seconds", 0)) / 60.0),
		"kcal": int(float(e.get("kcal", 0))), "sessions": int(e.get("sessions", 0)),
		"streak": streak(p)}

# 本周一到周日：[{label, minutes, kcal, sessions}]
static func week(p: Dictionary) -> Array:
	var now := Time.get_datetime_dict_from_system()
	var dow := int(now["weekday"])  # 0 周日
	var monday_offset := -((dow + 6) % 7)
	var labels := ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
	var out := []
	for i in 7:
		var hist2: Dictionary = p.get("history", {}) if p.get("history", {}) is Dictionary else {}
		var raw_e: Variant = hist2.get(date_key(monday_offset + i), {})
		var e: Dictionary = raw_e if raw_e is Dictionary else {}
		out.append({"label": labels[i],
			"minutes": float(e.get("seconds", 0)) / 60.0,
			"kcal": float(e.get("kcal", 0)), "sessions": int(e.get("sessions", 0))})
	return out

static func achievements(p: Dictionary) -> Array:
	var tot := totals(p)
	var out := []
	for a in ACHIEVEMENTS:
		var cur := float(tot.get(a[3], 0))
		out.append({"id": a[0], "name": a[1], "desc": a[2],
			"progress": cur, "target": float(a[4]), "unlocked": cur >= float(a[4])})
	return out

# 结算累计入口（当前档案）：返回新解锁成就名列表
static func record_session(game: String, seconds: float, kcal: float, path := PATH) -> Array:
	var p := load_profile(path)
	var hist: Dictionary = p["history"]
	var key := date_key(0)
	var e: Dictionary = hist.get(key, {"seconds": 0.0, "kcal": 0.0,
		"sessions": 0, "runner": 0, "rhythm": 0})
	var safe_seconds := clampf(seconds, 0.0, 86400.0) if is_finite(seconds) else 0.0
	var safe_kcal := clampf(kcal, 0.0, 20000.0) if is_finite(kcal) else 0.0
	e["seconds"] = float(e.get("seconds", 0)) + safe_seconds
	e["kcal"] = float(e.get("kcal", 0)) + safe_kcal
	e["sessions"] = int(e.get("sessions", 0)) + 1
	if game in ["runner", "rhythm"]:
		e[game] = int(e.get(game, 0)) + 1
	hist[key] = e
	p["history"] = hist
	var tot := totals(p)
	p["level"] = maxi(int(p.get("level", 1)), 1 + int(float(tot["minutes"]) / 60.0))
	var fresh := []
	for a in achievements(p):
		if a["unlocked"] and not (a["id"] in p["unlocked"]):
			p["unlocked"].append(a["id"])
			fresh.append(a["name"])
	save_profile(p, path)
	return fresh
