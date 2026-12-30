class_name JudgementSystem
extends RefCounted
## 跑酷纯判定逻辑（架构阶段2）：无节点、无 UI、无音频，只做数值判定。
## 数值与 RULES.md §3-§6/§10 一致，表现层（runner3d.gd）监听 RunSession 信号做反馈。

const SPEED := 8.5
const WINDOW_MIN_Z := -7.0  # 判定窗（开区间）下限
const WINDOW_MAX_Z := 1.4   # 判定窗上限，障碍 z>=1.4 结算
const OBSTACLE_SPACING := 19.0
const START_LIVES := 3
const BASE_SCORE := 50
const COMBO_SCORE := 5
const COMBO_MILESTONE := 5
const MILESTONE_STEP := 100
const ITEM_EVERY_SUCCESSES := 3
const ITEM_FULL_BONUS := 20
const GLIDE_DURATION := 5.0
const GLIDE_SPEED_MULT := 1.45
const DOUBLE_DURATION := 30.0
const ATTACK_START_Z := -16.0
const ATTACK_MIN_GAP := 7.0


## 在障碍快照中找动作时刻最近的未判定障碍，kind 匹配才算 cleared。
## obstacles: Array[Dictionary]，每项 {kind, z, done, cleared}；age 为事件年龄（秒），
## 障碍以 speed 匀速接近，动作时刻位置 z_at = z - speed * age。
## 返回命中下标，未命中 -1（错动作/窗口外不 cleared，RULES §4）。
static func find_clear_index(kind: String, obstacles: Array, age: float,
		speed: float) -> int:
	var nearest := -1
	var nearest_z := -999.0
	for i in range(obstacles.size()):
		var ob: Dictionary = obstacles[i]
		if ob.get("done", false) or ob.get("cleared", false):
			continue
		var z_at: float = float(ob["z"]) - speed * age
		if z_at > WINDOW_MIN_Z and z_at < WINDOW_MAX_Z and z_at > nearest_z:
			nearest = i
			nearest_z = z_at
	if nearest >= 0 and String(obstacles[nearest]["kind"]) == kind:
		return nearest
	return -1


## 滑行路期间窗口内障碍自动通过（RULES §10）。
static func glide_auto_clear(z: float) -> bool:
	return z > WINDOW_MIN_Z and z < WINDOW_MAX_Z


## 结算是否成功：演示 will_fail 优先，其次看 cleared（与原 _process 逻辑一致）。
static func resolve_success(demo: bool, will_fail: bool, cleared: bool,
		action_active: bool, gliding: bool) -> bool:
	if demo and will_fail and not action_active and not gliding:
		return false
	return cleared


## 成功得分：combo 先 +1 后计分（调用方传入递增后的 combo），双倍分 x2。
static func success_gain(combo_after: int, double_active: bool) -> int:
	return (BASE_SCORE + combo_after * COMBO_SCORE) * (2 if double_active else 1)


## 道具获取资格：摘星必得，或每累计 3 次成功得一个（RULES §10）。
static func grant_eligible(kind: String, success_count_after: int) -> bool:
	return kind in ["star_left", "star_right"] \
		or success_count_after % ITEM_EVERY_SUCCESSES == 0


## 道具砖墙放置：从 -16 起避开现有障碍保持 >=7m 间距（RULES §10）。
static func attack_z(obstacle_zs: Array) -> float:
	var z := ATTACK_START_Z
	var guard := 0
	while guard < 8:
		var clash := false
		for oz in obstacle_zs:
			if absf(float(oz) - z) < ATTACK_MIN_GAP:
				clash = true
				break
		if not clash:
			break
		z -= ATTACK_MIN_GAP
		guard += 1
	return z


## 结算消耗估算（RULES §5，粗估）。
static func kcal(dist: float, max_combo: int) -> float:
	return dist * 0.055 + max_combo * 0.4


## 相邻障碍时间间隔（RULES §6 保证可通过下限 1.2s）。
static func obstacle_interval(spacing: float = OBSTACLE_SPACING,
		speed: float = SPEED) -> float:
	return spacing / speed
