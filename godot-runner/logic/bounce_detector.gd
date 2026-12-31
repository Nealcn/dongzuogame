class_name BounceDetector
extends RefCounted
## 运球「手腕下拍」检测（纯逻辑，可无头自检）。
##
## 输入：手腕相对肩的位移 rel = 手腕y - 肩y（正值 = 手比肩低）。
## 一次下拍 = rel 的一次**短促往复**：
##   - 下压幅度 ≥ amp（rel 变大 = 手相对身体往下）
##   - 下压段时长 ≤ max_down（真实拍球很快；伸手/摆臂慢）
##   - 下压后需要回弹（rel 回到顶点的 return_ratio 以内）才算完成，
##     避免单向下移反复触发
##   - cooldown 防抖
##
## 注意：手腕动作本身与摆臂难以完全区分（实测手臂运动峰值速度 2~5/s，
## 与拍球同量级），因此主玩法用 BallBounceDetector（球落地）计数，
## 本检测器只作为辅助信号（例如判断是哪只手在下压）。

var amp := 0.06
var cooldown := 0.25
var bounces := 0

## 下压段的最长时长（秒）：真实拍球下压很快；慢速伸手/摆臂会被排除
var max_down := 0.35
## 回弹必须回到顶点的这个比例以内才算「回来了」
var return_ratio := 0.45
## 顶/底之间必须至少有的滞回带宽（相对 amp），防止噪声反复触发
var hysteresis := 0.5
## 两次下拍之间的最短间隔（秒）
var min_gap := 0.12
## 下压到底后等待回弹的最长时间；超时仍算一次（球已落地，手还压着）
var rebound_grace := 1.2

var _started := false
var _smooth := 0.0
var _top := 0.0        # 本轮顶点（rel 最小 = 手相对身体最高）
var _bottom := 0.0     # 本轮底点（rel 最大 = 手相对身体最低）
var _down_start_t := 0.0
var _down_t := -99.0
var _counted := false
var _last_fire_t := -99.0


func configure(amp_v: float) -> void:
	amp = clampf(amp_v, 0.02, 0.2)


func reset() -> void:
	_started = false
	_counted = false
	_down_t = -99.0
	_last_fire_t = -99.0
	bounces = 0


## 喂一帧手腕相对肩的位移 rel（图像归一化，正值=手比肩低）与时间。
## 返回本次是否检测到一次下拍。
func feed(rel: float, t: float) -> bool:
	if not _started:
		_started = true
		_smooth = rel
		_top = rel
		_bottom = rel
		return false

	_smooth = _smooth + (rel - _smooth) * 0.7
	var fired := false
	var need := amp * hysteresis

	# 顶点/底点跟踪
	if _smooth > _bottom:
		_bottom = _smooth
	else:
		# 手在高位（上升或静止）→ 刷新下压计时起点
		if _smooth < _top:
			_top = _smooth
		_down_start_t = t

	# 判一次下压：幅度够 + 下压用时够短
	if not _counted and _smooth - _top >= amp:
		# 下压用时：从「最后一次上升/静止」算起。慢速下移时手一直下降，
		# 计时起点不会刷新 → 用时长长 → 判为慢速移动。
		if t - _down_start_t <= max_down:
			_counted = true
			_down_t = t
			if t - _last_fire_t >= cooldown and t - _last_fire_t >= min_gap:
				_last_fire_t = t
				bounces += 1
				fired = true
		else:
			# 太慢 → 以当前位置为新顶点继续观察
			_top = _smooth
			_down_start_t = t
			_bottom = _smooth

	# 回弹判定 → 本轮结束
	if _counted:
		var back := _top + (_bottom - _top) * return_ratio
		if _smooth <= back:
			_counted = false
			_top = _smooth
			_down_start_t = t
		elif t - _down_t > rebound_grace:
			_counted = false
			_top = _smooth
			_down_start_t = t
	return fired
