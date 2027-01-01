extends RefCounted
## 摄像头验证页绘制层（从 camera_check.gd 拆出，OpenSpec improve-game-experience 1.3）：
## 骨骼叠加 + 指标/阈值条 + 判定统计绘制。纯表现：只读宿主状态；不处理输入/感知。

var host = null


# ---------- 绘制 ----------
func _rect(r: Rect2, c: Color, rad: int = 16, border: Color = Color.TRANSPARENT, bw: int = 0) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(rad)
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	host.draw_style_box(s, r)

func _txt(t: String, p: Vector2, sz: int, c: Color = host.INK) -> void:
	host.draw_string(host.font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, c)

func _txt_c(t: String, cx: float, y: float, sz: int, c: Color = host.INK) -> void:
	var w: float = host.font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	_txt(t, Vector2(cx - w / 2.0, y), sz, c)

func _draw_skeleton(r: Rect2, pid: int, alpha: float) -> void:
	var dbg: Dictionary = host._debug(pid)
	var pts: PackedVector2Array = dbg.get("points", PackedVector2Array())
	if pts.size() < 13:
		return
	# 自适应取景：按 13 点包围盒居中 + 等比缩放（适配人的高矮/体型/离镜头远近）。
	# 归一化坐标来自的是宽幅画面：x 先乘 aspect 还原比例，再镜像（与面对镜子一致），
	# 否则人站在画面下半部时骨架会画到框的下半部、且被压扁。
	var aspect: float = clampf(float(dbg.get("aspect", 1.333)), 0.5, 2.5)
	var minx := 1e9
	var maxx := -1e9
	var miny := 1e9
	var maxy := -1e9
	for pt in pts:
		var mx0 := (1.0 - pt.x) * aspect
		minx = minf(minx, mx0)
		maxx = maxf(maxx, mx0)
		miny = minf(miny, pt.y)
		maxy = maxf(maxy, pt.y)
	var target := minf(r.size.x / maxf(maxx - minx, 0.02),
		r.size.y / maxf(maxy - miny, 0.02)) * 0.88
	var tcx := (minx + maxx) * 0.5
	var tcy := (miny + maxy) * 0.5
	if host._skel_scale <= 0.0:
		host._skel_scale = target
		host._skel_cx = tcx
		host._skel_cy = tcy
	else:
		# 平滑过渡，避免每帧重算导致骨架整体跳动
		host._skel_scale = lerpf(host._skel_scale, target, 0.15)
		host._skel_cx = lerpf(host._skel_cx, tcx, 0.15)
		host._skel_cy = lerpf(host._skel_cy, tcy, 0.15)
	var mapped := PackedVector2Array()
	for pt in pts:
		mapped.append(r.get_center() + Vector2(
			((1.0 - pt.x) * aspect - host._skel_cx) * host._skel_scale,
			(pt.y - host._skel_cy) * host._skel_scale))
	for link in host.LINKS:
		var a: int = link[0]
		var b: int = link[1]
		var col := Color(0.92, 0.92, 0.92, alpha)
		if a in host.LEFT_PTS and b in host.LEFT_PTS:
			col = Color(host.GREEN, alpha)
		elif a not in host.LEFT_PTS and b not in host.LEFT_PTS and a != 0:
			col = Color(host.ORANGE, alpha)
		host.draw_line(mapped[a], mapped[b], col, 4.0, true)
	for i in mapped.size():
		var col := Color(host.GREEN, alpha) if i in host.LEFT_PTS else Color(host.ORANGE, alpha)
		if i == 0:
			col = Color(1, 1, 1, alpha)
		host.draw_circle(mapped[i], 6.0, col)

func _bar(x: float, y: float, w: float, label: String, value: float,
		vmin: float, vmax: float, thresh: float, unit: String) -> void:
	_txt(label, Vector2(x, y + 16), 16, host.MUTED)
	var bx := x + 92.0
	var bw := w - 190.0
	_rect(Rect2(bx, y, bw, 16), Color(0.90, 0.92, 0.94), 8)
	var frac := clampf((value - vmin) / (vmax - vmin), 0.0, 1.0)
	var hit := value >= thresh if thresh >= 0.0 else value <= thresh
	_rect(Rect2(bx, y, maxf(bw * frac, 6.0), 16), host.GREEN if hit else host.ACCENT, 8)
	var tx := bx + bw * clampf((thresh - vmin) / (vmax - vmin), 0.0, 1.0)
	host.draw_line(Vector2(tx, y - 3), Vector2(tx, y + 19), host.ORANGE, 3.0)
	_txt("%.2f%s" % [value, unit], Vector2(bx + bw + 10, y + 16), 16, host.INK)

func draw_all() -> void:
	host.draw_rect(Rect2(Vector2.ZERO, host.size), host.BG)
	_txt("摄像头验证", Vector2(40, 54), 36)
	var state: String = "tracking" if host.demo else ("disconnected" if host.perception == null else host.perception.conn_state())
	var state_col: Color = host.GREEN if state == "tracking" else host.ORANGE
	host.draw_circle(Vector2(252, 42), 9, state_col)
	_txt(host.STATE_TEXT.get(state, state), Vector2(272, 54), 22, host.MUTED)
	_txt("Esc 返回 · R 清空计数 · Tab 单/双人 · T 重启感知", Vector2(796, 54), 18, host.MUTED)
	# 左：骨骼叠加
	var panel := Rect2(40, 84, 600, 430)
	_rect(panel, Color(0.10, 0.13, 0.18), 18)
	_txt("骨骼叠加（绿左 · 橙右）", panel.position + Vector2(18, 34), 18, Color(0.85, 0.88, 0.92))
	var view := Rect2(panel.position + Vector2(110, 40), Vector2(380, 320))
	# 取景参考框：全身应完整落在框内
	host.draw_rect(view, Color(1, 1, 1, 0.25), false, 2.0)
	_draw_skeleton(view, 1, 0.45)
	_draw_skeleton(view, 0, 1.0)
	if host._debug(0).is_empty():
		_txt_c("等待骨骼数据", panel.get_center().x, panel.get_center().y - 30, 26, Color(0.8, 0.84, 0.9))
		_txt_c("站到镜头前约 1.5 米，全身入框", panel.get_center().x, panel.get_center().y + 8, 18, Color(0.65, 0.7, 0.78))
	# 站位 + 提示条（面板底部）：可执行提示 + 重试入口
	var stance: Array = host._stance_hint()
	_rect(Rect2(panel.position + Vector2(12, 368), Vector2(576, 52)), Color(1, 1, 1, 0.07), 12)
	_txt(str(stance[0]), panel.position + Vector2(26, 390), 16,
		Color(0.55, 0.95, 0.65) if stance[1] else Color(1.0, 0.78, 0.45))
	_txt(host._diagnosis_text(state, host._diagnostics(), bool(stance[1])),
		panel.position + Vector2(26, 412), 16, Color(0.85, 0.88, 0.92))
	host._retry_rect = Rect2(panel.position + Vector2(412, 376), Vector2(164, 36))
	_rect(host._retry_rect, host.ACCENT, 18)
	_txt_c("T 重启感知", host._retry_rect.get_center().x, host._retry_rect.get_center().y + 6, 16, Color.WHITE)
	# 右：镜像标题（3D 视口在上方）
	_txt("角色镜像", Vector2(678, 116), 18, Color.WHITE)
	# 底部：计数 + 指标 + 阈值
	var stats := {}
	var latency := -1.0
	var frames := 0
	var dropped := 0
	var calib := 1.0
	if host.demo:
		stats = {"fps": 29.8, "infer_ms": 18.4, "drop": 0}
		latency = 86.0
		frames = 1842
	elif host.perception != null:
		stats = host.perception.stats
		latency = host.perception.last_latency_ms
		frames = host.perception.frames_received
		dropped = host.perception.frames_dropped
		calib = host.perception.calib_progress(0)
	var m: Dictionary = host._debug(0).get("metrics", {})
	var diag: Dictionary = host._diagnostics()
	var sub: Dictionary = host._subsystem()
	var fps: float = host._as_float(diag.get("fps"), host._as_float(stats.get("fps"), 0.0))
	var infer: float = host._as_float(diag.get("infer_ms"), host._as_float(stats.get("infer_ms"), 0.0))
	_txt("%.1f FPS · 推理 %.1f ms · 延迟 %s · 帧 %d · 丢 %d · 校准 %d%%" % [
		fps, infer,
		("%.0f ms" % latency) if latency >= 0.0 else "--",
		frames, dropped, int(calib * 100)],
		Vector2(40, 686), 18, host.INK)
	var rate: float = host._as_float(diag.get("event_rate"), NAN)
	_txt("事件 %s/秒 · 序号缺口 %s · 错序 %s · 人像丢失 %s · 协议错误 %s · 躯干 %.2fm" % [
		("--" if not is_finite(rate) else "%.1f" % rate),
		host._fmt_count(diag.get("seq_gaps")), host._fmt_count(diag.get("seq_out_of_order")),
		host._fmt_count(diag.get("tracking_lost_count")),
		host._fmt_count(diag.get("protocol_errors")), float(m.get("torso", 0.0))],
		Vector2(40, 712), 17, host.MUTED)
	# 最近事件质量（3.1）+ 设备状态（4.2），缺失显示未知/--
	var phase_text: String = {"started": "开始", "peak": "峰值",
		"completed": "完成"}.get(host.last_phase, host.last_phase if host.last_phase != "" else "未知")
	var source_text: String = {"camera": "摄像头", "simulator": "模拟器"}.get(host.last_source, "")
	_txt("最近 %s · 置信 %s · 阶段 %s · 可见 %s%s" % [
		host.last_action if host.last_action != "" else "--",
		("--" if host.last_confidence < 0.0 else "%.2f" % host.last_confidence), phase_text,
		("--" if host.last_visibility < 0.0 else "%.2f" % host.last_visibility),
		(" · " + source_text) if source_text != "" else ""],
		Vector2(678, 686), 18, host.ORANGE if host.last_flash > 0.0 else host.INK)
	_txt("设备 %s · 帧 %s · 读取超时 %s" % [host._device_text(state, diag, sub),
		host._frame_size_text(diag), host._read_timeout_text(diag)],
		Vector2(678, 712), 17, host.MUTED)
	# 动作计数（右下两列）
	var cx := 678.0
	for i in host.ACTIONS.size():
		var col: int = i % 4
		var rowi: int = i / 4
		var x: float = cx + col * 142.0
		var y: float = 540.0 + rowi * 40.0
		var action: String = host.ACTIONS[i][0]
		var flash: bool = action == host.last_action and host.last_flash > 0.0
		if flash:
			_rect(Rect2(x - 8, y - 24, 132, 34), Color(host.ORANGE, 0.25 + 0.5 * host.last_flash), 10)
		_txt("%s %d" % [host.ACTIONS[i][1], int(host.counts.get(action, 0))],
			Vector2(x, y), 20, host.ORANGE if flash else host.INK)
	# 阈值条（左下，橙线=触发阈值）
	_bar(40, 536, 600, "髋高", float(m.get("hips_y", 0.0)), -0.5, 0.5, -0.18, "m")
	_bar(40, 572, 600, "左腕过肩", float(m.get("wrist_l", 0.0)), -0.6, 0.8, 0.25, "m")
	_bar(40, 608, 600, "右腕过肩", float(m.get("wrist_r", 0.0)), -0.6, 0.8, 0.25, "m")
	_bar(40, 644, 600, "踝离地", maxf(float(m.get("ankle_l", 0.0)), float(m.get("ankle_r", 0.0))), 0.0, 0.3, 0.06, "m")
