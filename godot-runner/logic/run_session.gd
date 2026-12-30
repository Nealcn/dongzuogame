class_name RunSession
extends RefCounted
## 跑酷一局的领域状态（架构阶段2）：分数/连击/生命/距离/里程碑/道具。
## 纯逻辑、无节点；状态变化发信号，表现层（runner3d.gd）监听信号做
## 飘字/粒子/音效/震屏，不反向改规则状态。数值见 RULES.md §4-§6/§10。

const Judgement := preload("res://logic/judgement_system.gd")

signal milestone_reached(meters: int)
signal obstacle_resolved(result: Dictionary)
signal item_granted(result: Dictionary)
signal item_used(used: String)

var score := 0
var combo := 0
var max_combo := 0
var dist := 0.0
var lives := Judgement.START_LIVES
var resolved := 0
var milestone_m := Judgement.MILESTONE_STEP
var item := ""
var shield := false
var double_t := 0.0
var glide_t := 0.0
var success_count := 0


func reset() -> void:
	score = 0
	combo = 0
	max_combo = 0
	dist = 0.0
	lives = Judgement.START_LIVES
	resolved = 0
	milestone_m = Judgement.MILESTONE_STEP
	item = ""
	shield = false
	double_t = 0.0
	glide_t = 0.0
	success_count = 0


func speed_now() -> float:
	return Judgement.SPEED * (Judgement.GLIDE_SPEED_MULT if glide_t > 0.0 else 1.0)


## 道具计时推进，返回滑行是否刚过期。表现层在计时与距离推进之间
## 处理演示自动用道具，保持原帧内顺序（新开滑行当帧即加速、不扣时长）。
func tick_timers(delta: float) -> bool:
	double_t = maxf(0.0, double_t - delta)
	if glide_t > 0.0:
		glide_t -= delta
		if glide_t <= 0.0:
			return true
	return false


## 距离与里程碑推进（delta 积分，帧率无关）。返回当前速度；
## 里程碑经信号通知（每帧至多一次，与原逻辑一致）。
func advance_distance(delta: float) -> float:
	var speed := speed_now()
	dist += speed * delta
	if dist >= milestone_m:
		var reached := milestone_m
		milestone_m += Judgement.MILESTONE_STEP
		milestone_reached.emit(reached)
	return speed


## 推进一帧逻辑时间（计时+距离），供无头测试与简单调用方。
func advance(delta: float) -> Dictionary:
	var glide_expired := tick_timers(delta)
	var speed := advance_distance(delta)
	return {"speed": speed, "glide_expired": glide_expired}


## 动作判定：返回命中障碍下标（-1 未命中）。obstacles 为快照字典数组。
func try_clear(kind: String, obstacles: Array, age: float) -> int:
	return Judgement.find_clear_index(kind, obstacles, age, speed_now())


## 障碍到达结算线时结算一次。更新连击/分数/生命/道具资格并发信号。
## 返回结果字典供表现层与测试断言；道具发放由表现层在信号处理中调 grant_item，
## 保证「得到道具」飘字先于「+分」飘字（与原顺序一致）。
func resolve_obstacle(kind: String, cleared: bool, demo: bool, will_fail: bool,
		action_active: bool) -> Dictionary:
	var success := Judgement.resolve_success(demo, will_fail, cleared,
		action_active, glide_t > 0.0)
	var result := {"kind": kind, "success": success, "gain": 0,
		"combo": combo, "combo_milestone": false, "grant_eligible": false,
		"shield_blocked": false, "lives": lives}
	if success:
		combo += 1
		max_combo = maxi(max_combo, combo)
		success_count += 1
		var gain := Judgement.success_gain(combo, double_t > 0.0)
		score += gain
		result["gain"] = gain
		result["combo"] = combo
		result["combo_milestone"] = combo > 0 \
			and combo % Judgement.COMBO_MILESTONE == 0
		result["grant_eligible"] = Judgement.grant_eligible(kind, success_count)
	else:
		combo = 0
		result["combo"] = 0
		if shield:
			shield = false
			result["shield_blocked"] = true
		else:
			lives -= 1
		result["lives"] = lives
	obstacle_resolved.emit(result)
	return result


## 发放道具：已有道具时 +20 分不替换（RULES §10）。candidate_provider 只在
## 道具槽为空时调用（演示队列/随机抽取留在表现层，顺序与原逻辑一致）。
func grant_item(candidate_provider: Callable) -> Dictionary:
	var result: Dictionary
	if item != "":
		score += Judgement.ITEM_FULL_BONUS
		result = {"granted": false, "item": item, "bonus": Judgement.ITEM_FULL_BONUS}
	else:
		item = String(candidate_provider.call())
		result = {"granted": true, "item": item, "bonus": 0}
	item_granted.emit(result)
	return result


## 使用道具：清槽并施加计时/护盾状态，表现效果经 item_used 信号处理。
## 无道具返回 ""。attack 的对方加墙由表现层在信号里执行。
func use_item() -> String:
	if item == "":
		return ""
	var used := item
	item = ""
	match used:
		"glide":
			glide_t = Judgement.GLIDE_DURATION
		"shield":
			shield = true
		"double":
			double_t = Judgement.DOUBLE_DURATION
	item_used.emit(used)
	return used


func kcal() -> float:
	return Judgement.kcal(dist, max_combo)
