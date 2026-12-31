extends SceneTree
## 球弹跳计数自检：合成球心 y 波形验证 BallBounceDetector。
## 运行: godot --headless --path . --script tools/ball_bounce_selftest.gd

const BallBounceScript := preload("res://logic/ball_bounce_detector.gd")

var _fails := 0
var _count := 0


func _check(name: String, ok: bool, detail := "") -> void:
	_count += 1
	print(("PASS " if ok else "FAIL ") + name + ("  " + detail if detail != "" else ""))
	if not ok:
		_fails += 1


func _wave(d, seq: Array, t0: float, dt := 1.0 / 30.0) -> int:
	var fired := 0
	var t := t0
	for y in seq:
		if d.feed(float(y), t):
			fired += 1
		t += dt
	return fired


## 一次弹跳：球从高处（0.3）落到低处（0.55）再弹回
func _bounce(high := 0.30, low := 0.55, up := 6, down := 4, back := 8) -> Array:
	var seq: Array = []
	for i in up:
		seq.append(high)
	for i in range(1, down + 1):
		seq.append(high + (low - high) * float(i) / float(down))
	for i in back:
		seq.append(high)
	return seq


func _init() -> void:
	# --- 一次弹跳算一次 ---
	var d = BallBounceScript.new()
	var f1 := _wave(d, _bounce(), 0.0)
	_check("一次弹跳触发一次", f1 == 1, "fired=%d" % f1)

	# --- 连续三次 ---
	var d2 = BallBounceScript.new()
	var f2 := _wave(d2, _bounce() + _bounce() + _bounce(), 0.0)
	_check("连续三次弹跳触发三次", f2 == 3, "fired=%d" % f2)

	# --- 球静止不动不算 ---
	var d3 = BallBounceScript.new()
	var seq3: Array = []
	for i in 40:
		seq3.append(0.40)
	_check("球静止不触发", _wave(d3, seq3, 0.0) == 0)

	# --- 球被拿着缓缓下移不算（无落地回弹） ---
	var d4 = BallBounceScript.new()
	var seq4: Array = []
	for i in 40:
		seq4.append(0.30 + float(i) * 0.006)
	_check("缓慢下移不触发", _wave(d4, seq4, 0.0) == 0)

	# --- 小幅抖动不算 ---
	var d5 = BallBounceScript.new()
	var seq5: Array = []
	for i in 40:
		seq5.append(0.40 + (0.006 if i % 2 == 0 else -0.006))
	_check("小幅抖动不触发", _wave(d5, seq5, 0.0) == 0)

	# --- 一次落地不应被重复计数（球停在低点） ---
	var d6 = BallBounceScript.new()
	var seq6: Array = []
	for i in 6:
		seq6.append(0.30)
	for i in 30:
		seq6.append(0.55)
	_check("球停住只计一次", _wave(d6, seq6, 0.0) == 1)

	# --- 冷却内连续两次落地只计一次 ---
	var d7 = BallBounceScript.new()
	d7.cooldown = 5.0
	_check("冷却内只计一次", _wave(d7, _bounce() + _bounce(), 0.0) == 1)

	# --- 幅度门限可配置 ---
	var d8 = BallBounceScript.new()
	d8.configure(0.02)
	_check("小落差在适配门限下可触发", _wave(d8, _bounce(0.40, 0.44, 6, 3, 8), 0.0) == 1)
	var d9 = BallBounceScript.new()
	d9.configure(0.12)
	_check("同波形在大门限下不触发", _wave(d9, _bounce(0.40, 0.44, 6, 3, 8), 0.0) == 0)

	print("BALL BOUNCE SELFTEST %d checks, %s" % [
		_count, "ALL PASS" if _fails == 0 else "%d FAIL" % _fails])
	quit(_fails)
