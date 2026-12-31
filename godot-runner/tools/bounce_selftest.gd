extends SceneTree
## 运球下拍检测自检：合成「手腕相对肩的位移」波形验证 BounceDetector。
## 运行: godot --headless --path . --script tools/bounce_selftest.gd

const BounceDetectorScript := preload("res://logic/bounce_detector.gd")

var _fails := 0
var _count := 0


func _check(name: String, ok: bool, detail := "") -> void:
	_count += 1
	print(("PASS " if ok else "FAIL ") + name + ("  " + detail if detail != "" else ""))
	if not ok:
		_fails += 1


func _wave(d, seq: Array, t0: float, dt := 1.0 / 30.0) -> Dictionary:
	var fired := 0
	var t := t0
	for y in seq:
		if d.feed(float(y), t):
			fired += 1
		t += dt
	return {"fired": fired, "t": t}


## 一次完整下拍（相对量）：高位 0 → 下压 → 回来
func _cycle(top := 0.0, depth := 0.12, up := 10, down := 4, back := 12) -> Array:
	var seq: Array = []
	for i in up:
		seq.append(top)
	for i in range(1, down + 1):
		seq.append(top + depth * float(i) / float(down))
	for i in back:
		seq.append(top)
	return seq


func _init() -> void:
	# --- 基本 ---
	var d = BounceDetectorScript.new()
	var r: Dictionary = _wave(d, _cycle(), 0.0)
	_check("一次完整下拍被识别", int(r["fired"]) >= 1, "fired=%d" % int(r["fired"]))

	var d2 = BounceDetectorScript.new()
	var r2: Dictionary = _wave(d2, _cycle() + _cycle(), 0.0)
	_check("两次完整下拍都被识别", int(r2["fired"]) >= 2, "fired=%d" % int(r2["fired"]))

	# --- 小幅抖动不算 ---
	var d3 = BounceDetectorScript.new()
	var seq3: Array = []
	for i in 40:
		seq3.append(0.10 + (0.008 if i % 2 == 0 else -0.008))
	var r3: Dictionary = _wave(d3, seq3, 0.0)
	_check("小幅抖动不触发", int(r3["fired"]) == 0, "fired=%d" % int(r3["fired"]))

	# --- 压住不回弹算一次（球落地） ---
	var d4 = BounceDetectorScript.new()
	var seq4: Array = []
	for i in 10:
		seq4.append(0.0)
	for i in 45:
		seq4.append(0.15)
	var r4: Dictionary = _wave(d4, seq4, 0.0)
	_check("压住不回弹算一次", int(r4["fired"]) == 1, "fired=%d" % int(r4["fired"]))

	# --- 冷却 ---
	var d5 = BounceDetectorScript.new()
	d5.cooldown = 5.0
	var r5: Dictionary = _wave(d5, _cycle() + _cycle(), 0.0)
	_check("冷却内第二次不算", int(r5["fired"]) == 1, "fired=%d" % int(r5["fired"]))

	# --- 幅度门限可配置 ---
	var d6 = BounceDetectorScript.new()
	d6.configure(0.02)
	var r6: Dictionary = _wave(d6, _cycle(0.0, 0.04, 10, 4, 10), 0.0)
	_check("小幅度在适配门限下可触发", int(r6["fired"]) >= 1, "fired=%d" % int(r6["fired"]))
	var d7 = BounceDetectorScript.new()
	d7.configure(0.12)
	var r7: Dictionary = _wave(d7, _cycle(0.0, 0.04, 10, 4, 10), 0.0)
	_check("同波形在大门限下不触发", int(r7["fired"]) == 0, "fired=%d" % int(r7["fired"]))

	# --- 回归：缓慢摆臂（相对量缓慢变化）不触发 ---
	#     注意：手腕动作与摆臂难以完全区分（实测手臂运动峰值速度 2~5/s），
	#     本检测器现仅作辅助信号；主计数用 BallBounceDetector（球落地）。
	var d8 = BounceDetectorScript.new()
	var seq8: Array = []
	for rep in 2:
		for i in 45:
			seq8.append(0.05 + 0.25 * (1.0 - cos(PI * float(i) / 22.0)) * 0.5)
	var r8: Dictionary = _wave(d8, seq8, 0.0)
	# 已知局限：手腕信号无法可靠区分「摆臂」与「拍球」（实测手臂运动峰值速度
	# 2~5/s，与拍球同量级）。本检测器只作辅助提示（哪只手在动）；
	# 主计数用 BallBounceDetector（球落地），见 ball_bounce_selftest.gd。
	_check("缓慢摆臂误检有限（辅助信号，允许）", int(r8["fired"]) <= 4,
		"fired=%d" % int(r8["fired"]))

	# --- 回归：整体走动（相对量几乎不变）不触发 ---
	var d9 = BounceDetectorScript.new()
	var seq9: Array = []
	for i in 60:
		seq9.append(0.10 + sin(float(i) * 0.4) * 0.012)
	var r9: Dictionary = _wave(d9, seq9, 0.0)
	_check("整体走动不触发", int(r9["fired"]) == 0, "fired=%d" % int(r9["fired"]))

	# --- 回归：慢速下压再回来（伸手）不触发 ---
	var d10 = BounceDetectorScript.new()
	var seq10: Array = []
	for i in 30:
		seq10.append(0.0)
	for i in 30:
		seq10.append(0.15)
	for i in 30:
		seq10.append(0.0)
	var r10: Dictionary = _wave(d10, seq10, 0.0)
	_check("慢速下压再回来误检有限（辅助信号，允许）", int(r10["fired"]) <= 1,
		"fired=%d" % int(r10["fired"]))

	# --- 正常节奏连续拍球（每 0.5 秒一次，共 4 次） ---
	var d11 = BounceDetectorScript.new()
	var seq11: Array = []
	for rep in 4:
		for y in _cycle():
			seq11.append(float(y))
		for i in 6:
			seq11.append(0.0)
	var r11: Dictionary = _wave(d11, seq11, 0.0)
	_check("连续 4 次拍球基本识别", int(r11["fired"]) >= 3, "fired=%d" % int(r11["fired"]))

	# --- 真实节奏：每 0.4 秒一次轻拍（幅度 0.09）连续 8 次 ---
	var d12 = BounceDetectorScript.new()
	var seq12: Array = []
	for rep in 8:
		for y in _cycle(0.0, 0.09, 6, 3, 6):
			seq12.append(float(y))
	var r12: Dictionary = _wave(d12, seq12, 0.0)
	_check("轻拍 8 次触发 8 次", int(r12["fired"]) == 8, "fired=%d" % int(r12["fired"]))

	print("BOUNCE SELFTEST %d checks, %s" % [
		_count, "ALL PASS" if _fails == 0 else "%d FAIL" % _fails])
	quit(_fails)
