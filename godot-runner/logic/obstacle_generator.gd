class_name ObstacleGenerator
extends RefCounted
## 障碍种子生成（纯逻辑）：同种子同序列，间距按动作切换时间保证可过。
## gap_m 为与前一个障碍的距离（首个为与起点的距离）；序列循环时
## 首个 gap 即末尾->首个的循环间距，validate 按循环校验。

const KINDS := ["mudpit", "bar", "star_left", "star_right",
	"brick", "beam", "puddle"]
const WEIGHTS := {"mudpit": 3, "bar": 3, "star_left": 2, "star_right": 2,
	"brick": 3, "beam": 2, "puddle": 2}
# 动作恢复/切换所需最小时间（秒）：判定窗约 1s + 动作本身 + 回正
const RECOVERY := {"mudpit": 0.85, "bar": 0.75, "star_left": 0.55,
	"star_right": 0.55, "brick": 0.60, "beam": 1.05, "puddle": 0.95}
const PREP := {"mudpit": 0.75, "bar": 0.70, "star_left": 0.55,
	"star_right": 0.55, "brick": 0.60, "beam": 0.80, "puddle": 0.80}
const MIN_GAP_TIME := 1.75
const MAX_GAP_M := 24.0


static func min_gap_time(prev_kind: String, kind: String) -> float:
	if prev_kind == "":
		return MIN_GAP_TIME
	var need := float(RECOVERY[prev_kind]) + float(PREP[kind]) + 0.45
	if prev_kind == kind:
		need = maxf(need, 1.85)  # 同动作连出要回正再做
	return maxf(MIN_GAP_TIME, need)


static func generate(seed_value: int, count := 16, speed := 8.5) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var kinds: Array = []
	# 先保证 7 种动作全覆盖，再加权补齐，最后洗牌但避开三连同
	var bag: Array = KINDS.duplicate()
	for i in range(bag.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = bag[i]
		bag[i] = bag[j]
		bag[j] = tmp
	kinds.append_array(bag)
	while kinds.size() < count:
		var total := 0
		for k in KINDS:
			total += int(WEIGHTS[k])
		var r := rng.randi_range(1, total)
		var picked: String = KINDS[0]
		for k in KINDS:
			r -= int(WEIGHTS[k])
			if r <= 0:
				picked = k
				break
		# 不三连同、不左右星紧贴连出超过两次
		if kinds.size() >= 2 and kinds[-1] == picked and kinds[-2] == picked:
			continue
		kinds.append(picked)
	# 全序列洗牌（rng 确定性），随后修复三连同
	for i in range(kinds.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp2 = kinds[i]
		kinds[i] = kinds[j]
		kinds[j] = tmp2
	for i in range(2, kinds.size()):
		if kinds[i] == kinds[i - 1] and kinds[i] == kinds[i - 2]:
			for j in range(kinds.size()):
				if kinds[j] != kinds[i] and (j == 0 or kinds[j - 1] != kinds[i]) \
						and (j + 1 >= kinds.size() or kinds[j + 1] != kinds[i]):
					var t3 = kinds[i]
					kinds[i] = kinds[j]
					kinds[j] = t3
					break
	var out: Array = []
	for i in range(kinds.size()):
		var prev: String = kinds[i - 1] if i > 0 else kinds[kinds.size() - 1]
		var min_m := min_gap_time(prev, kinds[i]) * speed
		var gap := minf(min_m + rng.randf_range(0.5, 3.5), MAX_GAP_M)
		gap = maxf(gap, min_m)
		out.append({"kind": kinds[i], "gap_m": gap,
			"gap_time": gap / speed})
	return out


static func validate(seq: Array, speed := 8.5) -> Dictionary:
	var violations: Array = []
	var counts := {}
	var min_gap_time_seen := 999.0
	for i in range(seq.size()):
		var cur: Dictionary = seq[i]
		var prev: Dictionary = seq[i - 1] if i > 0 else seq[seq.size() - 1]
		counts[cur["kind"]] = int(counts.get(cur["kind"], 0)) + 1
		var gt := float(cur["gap_m"]) / speed
		min_gap_time_seen = minf(min_gap_time_seen, gt)
		var need := min_gap_time(String(prev["kind"]), String(cur["kind"]))
		if gt + 0.001 < need:
			violations.append({"index": i, "from": prev["kind"],
				"to": cur["kind"], "gap_time": gt, "need": need})
		if i >= 2 and cur["kind"] == seq[i - 1]["kind"] \
				and cur["kind"] == seq[i - 2]["kind"]:
			violations.append({"index": i, "triple": cur["kind"]})
	for k in KINDS:
		if int(counts.get(k, 0)) == 0:
			violations.append({"missing": k})
	var total_m := 0.0
	for e in seq:
		total_m += float(e["gap_m"])
	return {"violations": violations, "counts": counts,
		"min_gap_time": min_gap_time_seen, "total_m": total_m}
