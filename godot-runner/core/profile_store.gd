class_name ProfileStore
extends RefCounted
## 账号/成就/周报真实累计：profile.json 内 history 按日记录
## {date: {seconds,kcal,sessions,runner,rhythm}}，首页今日/连续天数/周报/成就由此派生。
const PATH := "user://profile.json"
const DEFAULTS := {"name": "Neal", "level": 1, "history": {}, "unlocked": []}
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

static func load_profile(path := PATH) -> Dictionary:
	var p := SaveStore.load_data(path, DEFAULTS)
	if not (p.get("history") is Dictionary):
		p["history"] = {}
	if not (p.get("unlocked") is Array):
		p["unlocked"] = []
	return p

static func save_profile(p: Dictionary, path := PATH) -> void:
	SaveStore.save_data(path, p)

static func date_key(offset_days := 0) -> String:
	var t := Time.get_unix_time_from_system() + offset_days * 86400
	return Time.get_date_string_from_unix_time(int(t))

static func totals(p: Dictionary) -> Dictionary:
	var out := {"seconds": 0.0, "kcal": 0.0, "sessions": 0, "runner": 0, "rhythm": 0}
	for d in p.get("history", {}):
		var e: Dictionary = p["history"][d]
		out["seconds"] += float(e.get("seconds", 0))
		out["kcal"] += float(e.get("kcal", 0))
		out["sessions"] += int(e.get("sessions", 0))
		out["runner"] += int(e.get("runner", 0))
		out["rhythm"] += int(e.get("rhythm", 0))
	out["minutes"] = float(out["seconds"]) / 60.0
	out["streak"] = streak(p)
	return out

static func streak(p: Dictionary) -> int:
	var hist: Dictionary = p.get("history", {})
	var start := 0
	if not hist.has(date_key(0)):
		start = -1  # 今天还没运动不中断， 从昨天起算
	var n := 0
	while hist.has(date_key(start - n)):
		n += 1
	return n

static func today(p: Dictionary) -> Dictionary:
	var e: Dictionary = p.get("history", {}).get(date_key(0), {})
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
		var e: Dictionary = p.get("history", {}).get(date_key(monday_offset + i), {})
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

# 结算累计入口：返回新解锁成就名列表
static func record_session(game: String, seconds: float, kcal: float, path := PATH) -> Array:
	var p := load_profile(path)
	var hist: Dictionary = p["history"]
	var key := date_key(0)
	var e: Dictionary = hist.get(key, {"seconds": 0.0, "kcal": 0.0,
		"sessions": 0, "runner": 0, "rhythm": 0})
	e["seconds"] = float(e.get("seconds", 0)) + maxf(seconds, 0.0)
	e["kcal"] = float(e.get("kcal", 0)) + maxf(kcal, 0.0)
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
