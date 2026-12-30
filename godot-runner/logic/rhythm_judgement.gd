class_name RhythmJudgement
extends RefCounted
## 律动纯判定逻辑（架构阶段2）：判定窗/计分/连击里程碑/星级/消耗。
## 无节点、无 UI、无音频。数值与 RULES-rhythm.md §5 一致。

const PERFECT_WIN := 0.12
const GOOD_WIN := 0.28
const PERFECT_SCORE := 100
const GOOD_SCORE := 60
const COMBO_SCORE := 2
const COMBO_MILESTONES := [8, 16, 24, 32, 48, 64, 96, 128]


## 在音符表中找判定窗内最近的未判定音符。返回 {note, dt}，无则 {}。
## notes: Array[Dictionary] {action, time, judged, ...}。
static func nearest_note(notes: Array, judge_t: float) -> Dictionary:
	var best: Dictionary = {}
	var best_dt := 999.0
	for n in notes:
		var dt: float = judge_t - float(n["time"])
		if dt < -GOOD_WIN:
			break  # 谱面按时间排序，后面的只会更远
		if n["judged"] != "":
			continue
		if absf(dt) <= GOOD_WIN and absf(dt) < absf(best_dt):
			best = n
			best_dt = dt
	if best.is_empty():
		return {}
	return {"note": best, "dt": best_dt}


static func is_perfect(dt: float) -> bool:
	return absf(dt) <= PERFECT_WIN


## 命中得分：combo 先 +1 后计分（传入递增后的 combo）。
static func hit_gain(perfect: bool, combo_after: int) -> int:
	return (PERFECT_SCORE if perfect else GOOD_SCORE) + combo_after * COMBO_SCORE


static func is_combo_milestone(combo: int) -> bool:
	return combo in COMBO_MILESTONES


## 结算星级：命中率 >=90% 三星 / >=70% 二星 / >=40% 一星（RULES-rhythm §5）。
static func stars(hit: int, total: int) -> int:
	var rate := float(hit) / float(maxi(1, total))
	return 3 if rate >= 0.9 else (2 if rate >= 0.7 else (1 if rate >= 0.4 else 0))


## 消耗估算（粗估，文案带「约」）。
static func kcal(hit: int, max_combo: int) -> float:
	return hit * 0.35 + max_combo * 0.2
