class_name AdaptiveQuality
extends RefCounted
## 性能自适应画质（纯逻辑，可无头测试）：帧率持续低自动降档，
## 持续高自动升档（不超用户设定上限）；冷却防抖，设置可关。

const DOWN_FPS := 45.0
const UP_FPS := 57.0
const DOWN_HOLD := 2.0   # 低帧率持续秒数才降档
const UP_HOLD := 8.0     # 高帧率持续秒数才升档（升档保守）
const COOLDOWN := 3.0    # 每次调整后冷却

var effective := 1
var _low_t := 0.0
var _high_t := 0.0
var _cooldown := 0.0


func reset(ceiling: int) -> void:
	effective = clampi(ceiling, 0, 2)
	_low_t = 0.0
	_high_t = 0.0
	_cooldown = 0.0


## 喂一帧帧率与真实流逝秒数；返回是否发生档位变化。
func sample(fps: float, delta: float, ceiling: int, enabled: bool) -> bool:
	ceiling = clampi(ceiling, 0, 2)
	if not enabled:
		_low_t = 0.0
		_high_t = 0.0
		if effective != ceiling:
			effective = ceiling
			return true
		return false
	if effective > ceiling:
		effective = ceiling
		_cooldown = COOLDOWN
		return true
	if _cooldown > 0.0:
		_cooldown -= delta
		return false
	if fps < DOWN_FPS and effective > 0:
		_low_t += delta
		_high_t = 0.0
		if _low_t >= DOWN_HOLD:
			effective -= 1
			_low_t = 0.0
			_cooldown = COOLDOWN
			return true
	elif fps > UP_FPS and effective < ceiling:
		_high_t += delta
		_low_t = 0.0
		if _high_t >= UP_HOLD:
			effective += 1
			_high_t = 0.0
			_cooldown = COOLDOWN
			return true
	else:
		_low_t = 0.0
		_high_t = 0.0
	return false
