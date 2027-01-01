class_name RhythmData
extends RefCounted
## 律动数据资源（架构阶段4）：动作/曲目/难度单一来源。
## 曲目/难度/动作集/约束统一存 data/rhythm_songs.json（架构 P1-3 单一来源），
## Python 音频生成脚本 tools/make_rhythm_bgm.py 读同一份文件，改一处即改两处。

const ACTIONS := {
	"step_1": {"label": "踏左外！", "glyph": "1", "key": "A", "event": "STEP_1",
		"color": Palettes.RHYTHM["cyan"]},
	"step_2": {"label": "踏左内！", "glyph": "2", "key": "S", "event": "STEP_2",
		"color": Palettes.RHYTHM["cyan_soft"]},
	"step_3": {"label": "踏右内！", "glyph": "3", "key": "D", "event": "STEP_3",
		"color": Palettes.RHYTHM["pink"]},
	"step_4": {"label": "踏右外！", "glyph": "4", "key": "F", "event": "STEP_4",
		"color": Palettes.RHYTHM["pink"]},
	"hand_lu": {"label": "左上！", "glyph": "左上", "key": "Q", "event": "HAND_LEFT_UP",
		"color": Palettes.RHYTHM["cyan"]},
	"hand_ld": {"label": "左下！", "glyph": "左下", "key": "Z", "event": "HAND_LEFT_DOWN",
		"color": Palettes.RHYTHM["blue"]},
	"hand_ru": {"label": "右上！", "glyph": "右上", "key": "E", "event": "HAND_RIGHT_UP",
		"color": Palettes.RHYTHM["pink"]},
	"hand_rd": {"label": "右下！", "glyph": "右下", "key": "C", "event": "HAND_RIGHT_DOWN",
		"color": Palettes.RHYTHM["pink"]},
}
const EVENT_TO_ACTION := {"STEP_1": "step_1", "STEP_2": "step_2",
	"STEP_3": "step_3", "STEP_4": "step_4",
	"STEP_LEFT": "step_1", "STEP_RIGHT": "step_4",
	"HAND_LEFT_UP": "hand_lu", "HAND_LEFT_DOWN": "hand_ld",
	"HAND_RIGHT_UP": "hand_ru", "HAND_RIGHT_DOWN": "hand_rd",
	"RAISE_LEFT": "hand_lu", "RAISE_RIGHT": "hand_ru"}  # 举手兼容上方位；CLAP/TWIST 不路由
## 动作集与同动作约束统一来自 data/rhythm_songs.json（单一来源，见下方访问器）；
## _FALLBACK_SAME_ACTION_MIN 仅当 JSON 缺键时兜底，正常路径不读它。
const _FALLBACK_SAME_ACTION_MIN := 0.30
# 四方位目标圈位置（画面四角，左青右粉、上亮下深）；球音符飞入圈心时触碰
const HAND_POS := {"hand_lu": Vector3(-2.55, 3.08, 1.55),
	"hand_ld": Vector3(-2.55, 1.70, 1.55),
	"hand_ru": Vector3(2.55, 3.08, 1.55),
	"hand_rd": Vector3(2.55, 1.70, 1.55)}
const PAD_X := {"step_1": -2.43, "step_2": -0.81, "step_3": 0.81, "step_4": 2.43}

const SONGS_PATH := "res://data/rhythm_songs.json"

## 曲目/难度表：读 data/rhythm_songs.json（与 Python 生成脚本同源）。
## 解析失败时回退到空表并记日志，绝不崩（无头自检与正式运行共用）。
static func _load_table() -> Dictionary:
	if not FileAccess.file_exists(SONGS_PATH):
		GameLog.error("rhythm", "曲目数据缺失: %s" % SONGS_PATH)
		return {}
	var f := FileAccess.open(SONGS_PATH, FileAccess.READ)
	if f == null:
		GameLog.error("rhythm", "曲目数据打开失败: %s" % SONGS_PATH)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		GameLog.error("rhythm", "曲目数据格式错误（非 JSON 对象）")
		return {}
	return parsed

static var _table: Dictionary = {}
static var _table_loaded := false

static func table() -> Dictionary:
	if not _table_loaded:
		_table = _load_table()
		_table_loaded = true
	return _table

## 整首歌曲目（段落: [名称, BPM, 小节数, 类型]）
static func songs() -> Array:
	return table().get("songs", []) as Array

## 难度表（id/label/bpm/desc）
static func difficulties() -> Array:
	return table().get("difficulties", []) as Array

## 动作集：{"step_actions", "hand_actions", "easy_actions"}
static func action_sets() -> Dictionary:
	return table().get("action_sets", {}) as Dictionary

static func step_actions() -> Array:
	return action_sets().get("step_actions", []) as Array

static func hand_actions() -> Array:
	return action_sets().get("hand_actions", []) as Array

static func easy_actions() -> Array:
	return action_sets().get("easy_actions", []) as Array

## 同动作最小间隔（秒）
static func same_action_min() -> float:
	var c: Dictionary = table().get("constraints", {}) as Dictionary
	return float(c.get("same_action_min", _FALLBACK_SAME_ACTION_MIN))

## 按 id 取曲目/难度；找不到返回 {}
static func song_by_id(id: String) -> Dictionary:
	for s in songs():
		if s is Dictionary and str(s.get("id", "")) == id:
			return s
	return {}

static func difficulty_by_id(id: String) -> Dictionary:
	for d in difficulties():
		if d is Dictionary and str(d.get("id", "")) == id:
			return d
	return {}
