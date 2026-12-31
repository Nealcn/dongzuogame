class_name BallBounceDetector
extends RefCounted
## 篮球弹跳计数检测（纯逻辑，可无头自检）。
##
## 思路：拍球时球会周期性地「落到最低点 → 弹起」。一次「快速下落到低点」= 一次拍球。
## 用球心图像 y（0 上 / 1 下）追踪（y 变大 = 球往下）：
##   - 记录最近一次的最高点（y 最小）
##   - 球从最高点**快速**下落到落差 ≥ amp → 确认一次拍球（球落地）
##   - 球回弹到接近最高点（落差回到 reset_ratio 以内）→ 复位，可计下一次
##   - 冷却时间避免同一次落地被重复计数
##
## 比手腕动作可靠得多：球落地是明确的物理事件，与手臂怎么动无关。
## 「哪只手」由调用方判断（球在左手/右手附近）。

## 触发一次拍球所需的落差（归一化图像高度）
var amp := 0.05
## 两次拍球之间的最短间隔（秒）
var cooldown := 0.20
## 球弹回多少比例算「复位」（相对落差）
var reset_ratio := 0.55
## 球心跟踪的平滑系数
var smooth_k := 0.6
## 下落速度下限（归一化/秒）：球落地是快速的；被人拿着缓缓移动不会触发
var min_speed := 0.25

var bounces := 0
var _started := false
var _y := 0.0
var _peak := 0.0      # 最近的最高点（y 最小）
var _armed := false   # 是否已确认过一次落地
var _last_fire_t := -99.0
var _drop_start_y := 0.0
var _drop_start_t := 0.0
var _dropping := false
var _fire_drop := 0.0   # 本次落地时的落差（用于判断回弹到位）


func configure(amp_v: float) -> void:
	amp = clampf(amp_v, 0.015, 0.3)


func reset() -> void:
	_started = false
	_armed = false
	_dropping = false
	_last_fire_t = -99.0
	bounces = 0


## 喂一帧球心 y（图像归一化）与时间；返回本次是否检测到一次拍球（球落地）。
func feed(y: float, t: float) -> bool:
	if not _started:
		_started = true
		_y = y
		_peak = y
		_drop_start_y = y
		_drop_start_t = t
		return false
	_y = _y + (y - _y) * smooth_k
	var fired := false
	var drop := _y - _peak   # 相对最高点的落差（正 = 球在下落）

	if drop <= 0.0:
		# 球在上行或静止 → 最高点前移
		_peak = _y
		_dropping = false
		_drop_start_y = _y
		_drop_start_t = t
		if _armed:
			# 回弹到位 → 复位，可计下一次
			_armed = false
	elif _armed and (_y - _peak) <= _fire_drop * reset_ratio:
		# 回弹到位（落差缩回本次落地的 reset_ratio 以内）→ 复位，可计下一次
		_armed = false
		_dropping = false
		_drop_start_y = _y
		_drop_start_t = t
	elif not _dropping:
		# 刚开始下落
		_dropping = true
		_drop_start_y = _y
		_drop_start_t = t
	elif drop >= amp and not _armed and t - _last_fire_t >= cooldown:
		# 下落够深且够快 → 球落地 = 一次拍球
		var dur := maxf(1e-3, t - _drop_start_t)
		if (_y - _drop_start_y) / dur >= min_speed:
			_armed = true
			_fire_drop = drop
			_last_fire_t = t
			bounces += 1
			fired = true
	return fired
