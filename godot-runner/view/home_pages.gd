extends RefCounted
## 首页页面绘制层（从 home.gd 拆出，OpenSpec improve-game-experience 1.2）：
## 首页滚轮卡片 + 更多 / 档案 / 成就 / 周报 / 设置页绘制与鼠标命中区登记。
## 纯表现：只读宿主（home.gd）状态并把命中区写入 host._hits；不处理输入 / 存档 / 流程。

var host = null


func _sb(c: Color, r: int = 16, border: Color = Color.TRANSPARENT, bw: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	s.shadow_color = Color(0, 0, 0, 0.06)
	s.shadow_size = 6
	s.shadow_offset = Vector2(0, 2)
	return s

func _rect(r: Rect2, c: Color, rad: int = 16, border: Color = Color.TRANSPARENT, bw: int = 0) -> void:
	host.draw_style_box(_sb(c, rad, border, bw), r)

func _font_for(size: int) -> Font:
	# 字号标尺（core/ui_style.gd）：只有 TITLE/DISPLAY 用 Bold，
	# BODY/SECONDARY/CAPTION 一律 Regular，避免全站都是粗体。
	return host.font if size >= UIStyle.SIZE_TITLE else host.font_regular

func _txt(t: String, p: Vector2, size: int, c: Color = host.INK) -> void:
	host.draw_string(_font_for(size), p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c)

func _txt_c(t: String, cx: float, y: float, size: int, c: Color = host.INK) -> void:
	var w := _font_for(size).get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_txt(t, Vector2(cx - w / 2.0, y), size, c)

func _avatar(center: Vector2, r: float) -> void:
	host.draw_circle(center, r, host.ACCENT)
	var initial := str(host.profile.get("name", "N")).substr(0, 1).to_upper()
	_txt_c(initial, center.x, center.y + r * 0.38, int(r * 1.05), Color.WHITE)

func _motif(id: int, r: Rect2, locked: bool) -> void:
	var a := 0.35 if locked else 0.85
	var w := Color(1, 1, 1, a)
	var c := r.get_center()
	match id:
		0:
			for i in 3:
				var x := c.x - 44.0 + i * 44.0
				var pts := PackedVector2Array([Vector2(x - 14, c.y - 26), Vector2(x + 16, c.y), Vector2(x - 14, c.y + 26), Vector2(x - 2, c.y)])
				host.draw_colored_polygon(pts, Color(1, 1, 1, a - i * 0.18))
		1:
			var hs := [34.0, 58.0, 44.0, 66.0, 38.0]
			for i in 5:
				var x := c.x - 56.0 + i * 28.0
				host.draw_rect(Rect2(x - 7, c.y - hs[i] / 2.0, 14, hs[i]), w)
		2:
			host.draw_arc(c, 34, 0, TAU, 48, w, 4.0)
			host.draw_line(c + Vector2(-34, 0), c + Vector2(34, 0), w, 3.0)
			host.draw_line(c + Vector2(0, -34), c + Vector2(0, 34), w, 3.0)
			host.draw_arc(c + Vector2(-52, 0), 40, -0.9, 0.9, 24, w, 3.0)
			host.draw_arc(c + Vector2(52, 0), 40, PI - 0.9, PI + 0.9, 24, w, 3.0)
		3:
			host.draw_arc(c, 34, 0, TAU, 48, w, 4.0)
			host.draw_circle(c + Vector2(0, -17), 17, w)
			host.draw_circle(c + Vector2(0, 17), 17, Color(1, 1, 1, a * 0.35))
			host.draw_circle(c + Vector2(0, -17), 5, Color(0.52, 0.6, 0.52, a))
			host.draw_circle(c + Vector2(0, 17), 5, w)
		4:
			# 切水果：圆果 + 高光 + 叶片 + 斜切一刀
			host.draw_circle(c, 30, Color(1, 1, 1, a))

			host.draw_circle(c + Vector2(-10, -10), 6, Color(1, 1, 1, a * 0.55))
			host.draw_line(c + Vector2(0, -30), c + Vector2(6, -46), Color(1, 1, 1, a), 3.0)
			host.draw_colored_polygon(PackedVector2Array([c + Vector2(4, -44),
				c + Vector2(30, -52), c + Vector2(22, -30)]), Color(1, 1, 1, a * 0.75))
			host.draw_line(c + Vector2(-30, 22), c + Vector2(30, -22), Color(0.72, 0.32, 0.36, a), 5.0)

func _game_card(r: Rect2, idx: int) -> void:
	# 滚轮中间那一张：最大 + 高亮边框 + 操作提示
	var g: Array = host.GAMES[idx]
	if host.shake_t > 0.0:
		r.position.x += sin(host.shake_t * 60.0) * 5.0 * host.shake_t / 0.35
	_rect(r, host.CARD, 22, host.ACCENT, 6)
	var cover := Rect2(r.position + Vector2(16, 16), Vector2(r.size.x - 32, r.size.y * 0.42))
	var cc: Color = g[2]
	if g[3]:
		cc = cc.lerp(Color(0.75, 0.76, 0.78), 0.55)
	_rect(cover, cc, 14)
	_motif(g[4], cover, g[3])
	if g[3]:
		var tag := Rect2(cover.position + Vector2(12, 12), Vector2(152, 34))
		_rect(tag, Color(0, 0, 0, 0.35), 17)
		_txt_c("锁定 · 敬请期待", tag.get_center().x, tag.get_center().y + 7,
			UIStyle.SIZE_CAPTION, Color.WHITE)
	var x := r.position.x + 24
	var y := cover.end.y + 40
	_txt(g[0], Vector2(x, y), UIStyle.SIZE_TITLE, host.INK)
	var lines: PackedStringArray = String(g[1]).split("\n")
	_txt(lines[0], Vector2(x, y + 30), UIStyle.SIZE_SECONDARY, host.MUTED)
	var best := 0
	match idx:
		0: best = host.best_runner
		1: best = host.best_rhythm
		2: best = host.best_basketball
		4: best = host.best_fruit
	var best_txt := "最佳成绩 %d" % best if best > 0 else "尚未游玩"
	var bw := _font_for(UIStyle.SIZE_SECONDARY).get_string_size(
		best_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, UIStyle.SIZE_SECONDARY).x
	_txt(best_txt, Vector2(r.end.x - 24 - bw, y + 30), UIStyle.SIZE_SECONDARY, host.ACCENT)
	# 大号操作提示：中间卡底部「双手上举 · 开始」
	var bar := Rect2(r.position.x + 18, r.end.y - 54, r.size.x - 36, 36)
	_rect(bar, host.ACCENT, 18)
	_txt_c("敬请期待 · 开发中" if g[3] else "双手上举 · 开始",
		bar.get_center().x, bar.get_center().y + 8, UIStyle.SIZE_BODY, Color.WHITE)

func _more_card(r: Rect2) -> void:
	_rect(r, host.CARD, 22, host.ACCENT, 6)
	var cover := Rect2(r.position + Vector2(16, 16), Vector2(r.size.x - 32, r.size.y * 0.42))
	_rect(cover, Color(0.55, 0.58, 0.66), 14)
	for i in 4:
		var col := i % 2
		var rowi := i / 2
		var cr := Rect2(cover.position + Vector2(40 + col * 150, 16 + rowi * 52),
			Vector2(140, 44))
		_rect(cr, Color(1, 1, 1, 0.16), 10)
		_txt_c(host.ENTRIES[i], cr.get_center().x, cr.get_center().y + 8,
			UIStyle.SIZE_BODY, Color(1, 1, 1, 0.92))
	var x := r.position.x + 24
	var y := cover.end.y + 40
	_txt("更多", Vector2(x, y), UIStyle.SIZE_TITLE, host.INK)
	_txt("档案 · 成就 · 周报 · 设置", Vector2(x, y + 30), UIStyle.SIZE_SECONDARY, host.MUTED)
	var bar := Rect2(r.position.x + 18, r.end.y - 54, r.size.x - 36, 36)
	_rect(bar, host.ACCENT, 18)
	_txt_c("双手上举 · 打开", bar.get_center().x, bar.get_center().y + 8,
		UIStyle.SIZE_BODY, Color.WHITE)

func _side_card(r: Rect2, i: int) -> void:
	# 滚轮左右邻项：缩小、变淡，只露封面和名字
	var slot: int = host.WHEEL[i]
	var nm := "更多"
	var cc := Color(0.55, 0.58, 0.66)
	var locked := true
	var motif := -1
	if slot >= 0:
		var g: Array = host.GAMES[slot]
		nm = g[0]; cc = g[2]; locked = g[3]; motif = g[4]
		if locked:
			cc = cc.lerp(Color(0.75, 0.76, 0.78), 0.55)
	_rect(r, host.CARD, 20, host.LINE, 1)
	var cover := Rect2(r.position + Vector2(14, 14), Vector2(r.size.x - 28, r.size.y * 0.52))
	_rect(cover, cc.lerp(host.BG, 0.42), 14)
	if motif >= 0:
		_motif(motif, cover, true)
	else:
		_txt_c("…", cover.get_center().x, cover.get_center().y + 12, 44, Color(1, 1, 1, 0.8))
	_txt_c(nm, r.get_center().x, r.end.y - 26, UIStyle.SIZE_BODY, host.MUTED)

func draw_all() -> void:
	host._hits.clear()  # 鼠标命中区每次重绘重建
	host.draw_rect(Rect2(Vector2.ZERO, host.size), host.BG)
	# A 顶部数据条：账号 + 今日数据
	_rect(Rect2(40, 26, 1200, 100), host.CARD, 18, host.LINE, 1)
	_avatar(Vector2(102, 76), 33)
	_txt(str(host.profile.get("name", "Neal")), Vector2(152, 72), UIStyle.SIZE_TITLE)
	_txt("等级 Lv.%d" % int(host.profile.get("level", 1)), Vector2(152, 104),
		UIStyle.SIZE_SECONDARY, host.MUTED)
	var td: Dictionary = ProfileStore.today(host.profile)
	var stats := [["今日运动", "%d 分钟" % int(td["minutes"])],
		["消耗热量", "%d 千卡" % int(td["kcal"])],
		["连续运动", "%d 天" % int(td["streak"])]]
	for i in stats.size():
		var sx := 620.0 + i * 205.0
		_txt(stats[i][0], Vector2(sx, 62), UIStyle.SIZE_CAPTION, host.MUTED)
		_txt(stats[i][1], Vector2(sx, 98), UIStyle.SIZE_BODY, host.INK)
	# B 大标题 + 摄像头状态（体感友好：看不清人时页面上直接告诉你）
	_txt("体感健身", Vector2(44, 186), UIStyle.SIZE_DISPLAY)
	_draw_cam_status(Rect2(700, 138, 540, 62))
	# C 滚轮：中间放大的就是当前选择，左右邻项缩小排开（循环）
	# 有页面遮罩（更多/设置/档案…）时，滚轮与圆点不再登记鼠标命中——
	# 否则悬停/点击会命中遮罩下面的大卡片（之前「更多」页那个大蓝框就是这个）。
	var ui_live: bool = host.page == ""
	for d in [-1, 1]:
		var i: int = (host.focus + d + host.WHEEL_SIZE) % host.WHEEL_SIZE
		var sr := Rect2(640.0 + d * 470.0 - 200.0, 248.0, 400.0, 300.0)
		_side_card(sr, i)
		if ui_live:
			host._hits.append({"rect": sr, "kind": "wheel", "id": i})
	var rc := Rect2(640.0 - 260.0, 214.0, 520.0, 372.0)
	if int(host.WHEEL[host.focus]) < 0:
		_more_card(rc)
	else:
		_game_card(rc, int(host.WHEEL[host.focus]))
	if ui_live:
		host._hits.append({"rect": rc, "kind": "wheel", "id": host.focus})
	# 页码圆点（WHEEL_SIZE 项滚轮当前位置）
	for i in host.WHEEL_SIZE:
		var dx: float = 640.0 + (i - host.WHEEL_SIZE / 2.0) * 26.0
		host.draw_circle(Vector2(dx, 612.0), 7.0 if i == host.focus else 4.0,
			host.ACCENT if i == host.focus else Color(0, 0, 0, 0.16))
		if ui_live:
			host._hits.append({"rect": Rect2(dx - 14, 598, 28, 28), "kind": "dot", "id": i})
	if host.toast_t > 0.0:
		var tw := _font_for(UIStyle.SIZE_BODY).get_string_size(
			host.toast, HORIZONTAL_ALIGNMENT_LEFT, -1, UIStyle.SIZE_BODY).x + 56.0
		var tr := Rect2((host.size.x - tw) / 2.0, 500, tw, 56)
		_rect(tr, Color(0.13, 0.15, 0.17, clampf(host.toast_t, 0.0, 1.0) * 0.88), 28)
		_txt_c(host.toast, host.size.x / 2.0, 537, UIStyle.SIZE_BODY, Color.WHITE)
	if host.page != "":
		_draw_page()
	# 鼠标悬停：给命中的元素描一圈淡色（取最上层命中：后登记的优先）
	if host._hover.x >= 0.0:
		for i in range(host._hits.size() - 1, -1, -1):
			var hr: Rect2 = host._hits[i]["rect"]
			if hr.has_point(host._hover):
				host.draw_rect(hr, Color(host.ACCENT, 0.55), false, 2.0)
				break

func _draw_cam_status(r: Rect2) -> void:
	# 首页常驻摄像头状态胶囊：能不能被看见、在不在校准，一眼就知道
	if host.perception == null:
		return
	var state: String = host.perception.conn_state()
	var text: String = CameraStatus.TEXTS.get(state, state)
	var col: Color = CameraStatus.COLORS.get(state, Color.GRAY)
	if state == "calibrating":
		text = "%s %d%%" % [text, int(host.perception.calib_progress(0) * 100)]
	var override := PerceptionSupervisor.status_override()
	if override != "" and state == "disconnected":
		text = override
	var fs := UIStyle.SIZE_BODY
	var tw := _font_for(fs).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pw := tw + 70.0
	var pr := Rect2(r.end.x - pw, r.position.y + 8, pw, 46)
	_rect(pr, host.CARD, 23, host.LINE, 1)
	host.draw_circle(Vector2(pr.position.x + 26, pr.get_center().y), 9, col)
	_txt(text, Vector2(pr.position.x + 44, pr.get_center().y + 8), fs, host.INK)

func _draw_page() -> void:
	host.draw_rect(Rect2(Vector2.ZERO, host.size), Color(0.05, 0.07, 0.1, 0.45))
	var panel := Rect2(290, 70, 700, 580)
	_rect(panel, host.CARD, 24, host.LINE, 1)
	if host.page == "profiles":
		_draw_profiles(panel)
	elif host.page == "settings":
		_txt_c("设置", 640, 150, UIStyle.SIZE_DISPLAY)
		var rows := [
			"音乐音量　◀ %d ▶" % GameSettings.music_volume,
			"音效音量　◀ %d ▶" % GameSettings.sfx_volume,
			"画质档位　◀ %s ▶" % ["低", "中", "高"][GameSettings.quality],
			"自适应画质　◀ %s ▶" % ("开" if GameSettings.auto_quality else "关"),
			"关卡主题　◀ %s ▶" % ("未来赛道" if GameSettings.theme_choice == "future" else "田园"),
			"开发半速　◀ %s ▶" % ("开" if GameSettings.dev_slow else "关"),
			"镜像上身　◀ %d%% ▶" % GameSettings.mirror_upper,
			"镜像下身　◀ %d%% ▶" % GameSettings.mirror_lower,
			"摄像头自动启动　◀ %s ▶" % ("开" if GameSettings.perception_autostart else "关"),
			"手势导航　◀ %s ▶" % ("开" if GameSettings.gesture_nav else "关"),
			"延迟校准　回车进入（当前 %d ms）" % GameSettings.latency_offset_ms,
			"摄像头验证　回车进入",
			"导出日志包　回车导出",
			"日志目录　%s" % GameLog.log_dir_path(),
			"关闭",
		]
		for i in rows.size():
			var y := 186.0 + i * 29.0
			host._hits.append({"rect": Rect2(370, y - 34, 540, 46), "kind": "set", "id": i})
			if i == host.settings_idx:
				_rect(Rect2(370, y - 34, 540, 46), Color(0.92, 0.94, 0.96), 12)
			_txt_c(rows[i], 640, y, UIStyle.SIZE_CAPTION if i == 13 else UIStyle.SIZE_BODY,
				host.ACCENT if i == host.settings_idx else host.INK)
		_txt_c(host.log_msg if host.log_msg != "" else "↑↓选择 · ←→调整 · Esc返回",
			640, 628, UIStyle.SIZE_SECONDARY, host.MUTED)
	elif host.page == "achieve":
		_draw_achieve(panel)
	elif host.page == "more":
		_draw_more(panel)
	else:
		_draw_report(panel)
	# 页面底部返回带（鼠标点这里 = Esc）
	host._hits.append({"rect": Rect2(panel.position.x, panel.end.y - 52, panel.size.x, 52),
		"kind": "back", "id": 0})

func _draw_more(panel: Rect2) -> void:
	# 「更多」页：四入口大卡一字排开，手势左右即可选，双手上举进入
	_txt_c("更多", 640, panel.position.y + 64, UIStyle.SIZE_DISPLAY)
	_txt_c("举左手/右手 切换 · 双手上举 进入 · 交叉双臂 返回", 640,
		panel.position.y + 104, UIStyle.SIZE_SECONDARY, host.MUTED)
	for i in 4:
		var r := Rect2(panel.position.x + 49 + i * 154, panel.position.y + 150, 140, 220)
		var foc: bool = i == host.more_idx
		host._hits.append({"rect": r, "kind": "more", "id": i})
		_rect(r, Color(0.92, 0.95, 0.97) if foc else Color(0.97, 0.97, 0.98), 16,
			host.ACCENT if foc else host.LINE, 4 if foc else 1)
		_txt_c(host.ENTRIES[i], r.get_center().x, r.position.y + 104, UIStyle.SIZE_TITLE,
			host.ACCENT if foc else host.INK)
		if foc:
			_txt_c("双手上举", r.get_center().x, r.position.y + 176,
				UIStyle.SIZE_CAPTION, host.ACCENT)
	_txt_c("Esc 返回首页", 640, panel.end.y - 24, UIStyle.SIZE_SECONDARY, host.MUTED)

func _draw_profiles(panel: Rect2) -> void:
	_txt_c("选择档案", 640, panel.position.y + 64, UIStyle.SIZE_DISPLAY)
	for i in range(host.profiles.size()):
		var pr: Dictionary = host.profiles[i]
		var r := Rect2(panel.position.x + 70, panel.position.y + 92 + i * 62, 560, 52)
		host._hits.append({"rect": r, "kind": "profile", "id": i})
		var is_active: bool = pr.get("id", "") == host.profile.get("id", "")
		_rect(r, Color(0.92, 0.95, 0.97) if i == host.profile_idx else Color(0.97, 0.97, 0.98),
			14, host.ACCENT if i == host.profile_idx else host.LINE, 3 if i == host.profile_idx else 1)
		var saved = host.profile
		host.profile = pr
		_avatar(r.position + Vector2(34, 26), 19)
		host.profile = saved
		_txt(str(pr.get("name", "")), r.position + Vector2(66, 35), UIStyle.SIZE_BODY, host.INK)
		_txt("等级 Lv.%d" % int(pr.get("level", 1)), r.position + Vector2(210, 35),
			UIStyle.SIZE_SECONDARY, host.MUTED)
		var br := int(pr.get("best_runner", {}).get("score", 0))
		_txt("跑酷最佳 %d" % br if br > 0 else "尚未游玩",
			r.position + Vector2(330, 35), UIStyle.SIZE_SECONDARY, host.MUTED)
		if is_active:
			_txt("当前", r.position + Vector2(492, 35), UIStyle.SIZE_SECONDARY, host.ACCENT)
	_txt_c("↑↓选择 · 回车切换 · N 新建档案 · Esc 返回", 640, panel.end.y - 24,
		UIStyle.SIZE_SECONDARY, host.MUTED)

func _draw_achieve(panel: Rect2) -> void:
	_txt_c("成就", 640, panel.position.y + 64, UIStyle.SIZE_DISPLAY)
	var list: Array = ProfileStore.achievements(host.profile)
	for i in list.size():
		var a: Dictionary = list[i]
		var col := i % 2
		var rowi := i / 2
		var r := Rect2(panel.position.x + 36 + col * 324, panel.position.y + 96 + rowi * 92, 308, 80)
		_rect(r, Color(0.94, 0.97, 0.94) if a["unlocked"] else Color(0.96, 0.96, 0.97), 14,
			Color(0.42, 0.62, 0.55) if a["unlocked"] else host.LINE, 2 if a["unlocked"] else 1)
		_txt(("★ " if a["unlocked"] else "☆ ") + a["name"],
			r.position + Vector2(16, 32), UIStyle.SIZE_BODY, host.INK if a["unlocked"] else host.MUTED)
		_txt(a["desc"], r.position + Vector2(16, 58), UIStyle.SIZE_CAPTION, host.MUTED)
		_txt("%d / %d" % [mini(int(a["progress"]), int(a["target"])), int(a["target"])],
			r.position + Vector2(232, 32), UIStyle.SIZE_CAPTION, host.ACCENT)
	_txt_c("Esc 返回首页", 640, panel.end.y - 24, UIStyle.SIZE_SECONDARY, host.MUTED)

func _draw_report(panel: Rect2) -> void:
	_txt_c("本周运动周报", 640, panel.position.y + 64, UIStyle.SIZE_DISPLAY)
	var wk: Array = ProfileStore.week(host.profile)
	var tot_min := 0.0
	var tot_kcal := 0.0
	var tot_sess := 0
	var max_min := 1.0
	for d in wk:
		tot_min += float(d["minutes"]); tot_kcal += float(d["kcal"])
		tot_sess += int(d["sessions"]); max_min = maxf(max_min, float(d["minutes"]))
	_txt_c("本周 %d 分钟 · %d 千卡 · %d 次" % [int(tot_min), int(tot_kcal), tot_sess],
		640, panel.position.y + 108, UIStyle.SIZE_BODY, host.ACCENT)
	var base_y := panel.position.y + 400.0
	for i in 7:
		var d: Dictionary = wk[i]
		var x := panel.position.x + 70 + i * 84.0
		var h := 220.0 * float(d["minutes"]) / max_min
		_rect(Rect2(x, base_y - h, 52, maxf(h, 4.0)),
			Color(0.42, 0.62, 0.55) if h > 4.0 else host.LINE, 8)
		_txt_c("%d" % int(d["minutes"]), x + 26, base_y - h - 12, UIStyle.SIZE_SECONDARY, host.INK)
		_txt_c(d["label"], x + 26, base_y + 32, UIStyle.SIZE_SECONDARY, host.MUTED)
	_txt_c("单位：分钟 · Esc 返回首页", 640, panel.end.y - 24, UIStyle.SIZE_SECONDARY, host.MUTED)
