class_name RhythmData
extends RefCounted
## 律动数据资源（架构阶段4）：动作/曲目/难度单一来源。
## 曲目须与 tools/make_rhythm_bgm.py SONGS 保持一致（音频生成脚本同源校验见 RULES-rhythm）。

const ACTIONS := {
	"step_1": {"label": "踏左外！", "glyph": "1", "key": "A", "event": "STEP_1",
		"color": Color(0.15, 0.85, 1.0)},
	"step_2": {"label": "踏左内！", "glyph": "2", "key": "S", "event": "STEP_2",
		"color": Color(0.35, 0.70, 1.0)},
	"step_3": {"label": "踏右内！", "glyph": "3", "key": "D", "event": "STEP_3",
		"color": Color(1.0, 0.45, 0.80)},
	"step_4": {"label": "踏右外！", "glyph": "4", "key": "F", "event": "STEP_4",
		"color": Color(1.0, 0.30, 0.75)},
	"hand_lu": {"label": "左上！", "glyph": "左上", "key": "Q", "event": "HAND_LEFT_UP",
		"color": Color(0.15, 0.90, 1.0)},
	"hand_ld": {"label": "左下！", "glyph": "左下", "key": "Z", "event": "HAND_LEFT_DOWN",
		"color": Color(0.10, 0.55, 0.95)},
	"hand_ru": {"label": "右上！", "glyph": "右上", "key": "E", "event": "HAND_RIGHT_UP",
		"color": Color(1.0, 0.40, 0.82)},
	"hand_rd": {"label": "右下！", "glyph": "右下", "key": "C", "event": "HAND_RIGHT_DOWN",
		"color": Color(0.92, 0.22, 0.68)},
}
const EVENT_TO_ACTION := {"STEP_1": "step_1", "STEP_2": "step_2",
	"STEP_3": "step_3", "STEP_4": "step_4",
	"STEP_LEFT": "step_1", "STEP_RIGHT": "step_4",
	"HAND_LEFT_UP": "hand_lu", "HAND_LEFT_DOWN": "hand_ld",
	"HAND_RIGHT_UP": "hand_ru", "HAND_RIGHT_DOWN": "hand_rd",
	"RAISE_LEFT": "hand_lu", "RAISE_RIGHT": "hand_ru"}  # 举手兼容上方位；CLAP/TWIST 不路由
const HAND_ACTIONS := ["hand_lu", "hand_ld", "hand_ru", "hand_rd"]
# 四方位目标圈位置（画面四角，左青右粉、上亮下深）；球音符飞入圈心时触碰
const HAND_POS := {"hand_lu": Vector3(-2.55, 3.08, 1.55),
	"hand_ld": Vector3(-2.55, 1.70, 1.55),
	"hand_ru": Vector3(2.55, 3.08, 1.55),
	"hand_rd": Vector3(2.55, 1.70, 1.55)}
const PAD_X := {"step_1": -2.43, "step_2": -0.81, "step_3": 0.81, "step_4": 2.43}
# 整首歌曲目（与 tools/make_rhythm_bgm.py SONGS 保持一致，改一处改两处）
# 段落: [名称, BPM, 小节数, 类型]；实际 BPM = 难度基准 x 段落BPM / 峰值BPM
const SONGS := [
	{"id": "neon", "title": "霓虹热身", "style": "电子律动", "peak": 116,
		"sections": [["前奏", 96, 4, "intro"], ["主歌", 104, 12, "verse"],
			["副歌", 112, 12, "chorus"], ["间奏", 100, 4, "interlude"],
			["主歌", 108, 12, "verse"], ["副歌", 116, 12, "chorus"],
			["尾声", 96, 4, "outro"]]},
	{"id": "morning", "title": "晨光跃动", "style": "活力流行", "peak": 110,
		"sections": [["前奏", 92, 4, "intro"], ["主歌", 100, 12, "verse"],
			["副歌", 108, 12, "chorus"], ["间奏", 96, 4, "interlude"],
			["主歌", 104, 12, "verse"], ["副歌", 110, 12, "chorus"],
			["尾声", 92, 4, "outro"]]},
	{"id": "star", "title": "星空漫步", "style": "轻柔律动", "peak": 104,
		"sections": [["前奏", 84, 4, "intro"], ["主歌", 92, 12, "verse"],
			["副歌", 100, 12, "chorus"], ["间奏", 88, 4, "interlude"],
			["主歌", 96, 12, "verse"], ["副歌", 104, 12, "chorus"],
			["尾声", 84, 4, "outro"]]},
]
const DIFFICULTIES := [
	{"id": "easy", "label": "简单", "bpm": 90, "desc": "稀疏谱面 · 踏方块和上方位伸手"},
	{"id": "normal", "label": "普通", "bpm": 105, "desc": "全动作 · 每拍一个"},
	{"id": "hard", "label": "困难", "bpm": 120, "desc": "密集组合 · 副歌半拍加音"},
]
