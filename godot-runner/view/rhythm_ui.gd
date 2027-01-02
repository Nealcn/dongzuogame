extends RefCounted
## 律动界面层（从 rhythm.gd 拆出，OpenSpec improve-game-experience 1.1）：
## Control 树构建、布局缩放、文案刷新、飘字/闪光/骨架预览绘制。
## 纯表现：只读取宿主（rhythm.gd）状态，不参与判定/计分/音频时钟。

var host = null
var ui_layer: CanvasLayer
var flash_rect: ColorRect
var hud_score: Label
var hud_combo: Label
var hud_panel: PanelContainer  # 左上分数面板（放相机状态胶囊下方，避免遮挡）
var hud_bpm: Label
var prompt_panel: PanelContainer
var prompt_label: Label
var prompt_key: Label
var popup_label: Label
var popup_t := 0.0
var count_label: Label
var panel: PanelContainer
var panel_title: Label
var panel_body: Label
var panel_hint: Label
var lane: PanelContainer
var ring: PanelContainer
var ring_label: Label
var pause_label: Label
var mode_label: Label
var lane_pool: Array = []
var arrow_l: Polygon2D
var arrow_r: Polygon2D
var arrow_l_label: Label
var arrow_r_label: Label
var arrow_flash := {"left": 0.0, "right": 0.0}
var preview_panel: PanelContainer
var preview_title: Label
var preview_sub: Label
var preview_area: Control  # 预览骨架绘制区（真实骨骼 / 模拟骨架共用）
var _pv_scale := 0.0  # 真实骨骼自适应取景（平滑）
var _pv_cx := 0.0
var _pv_cy := 0.0
var skel_lines: Array = []
var skel_joints: Array = []
var file_dialog: FileDialog
var _font: Font = null
var _font_regular: Font = null
var _layout_key := ""
var ui_scale := 0.0


func _ui_font() -> Font:
	if _font != null:
		return _font
	var f: FontFile = load(UIStyle.FONT_BOLD_PATH)
	if f != null:
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Noto Sans CJK SC", "Noto Sans SC",
			"Microsoft YaHei", "PingFang SC", "sans-serif"])
		sys.font_weight = 700
		f.fallbacks = [sys]
		_font = f
	else:
		var sys2 := SystemFont.new()
		sys2.font_names = PackedStringArray(["Noto Sans CJK SC", "Microsoft YaHei", "sans-serif"])
		sys2.font_weight = 700
		_font = sys2
	return _font


func _ui_font_regular() -> Font:
	if _font_regular != null:
		return _font_regular
	var f: FontFile = load(UIStyle.FONT_REGULAR_PATH)
	if f != null:
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Noto Sans CJK SC", "Noto Sans SC",
			"Microsoft YaHei", "PingFang SC", "sans-serif"])
		sys.font_weight = 400
		f.fallbacks = [sys]
		_font_regular = f
	else:
		var sys2 := SystemFont.new()
		sys2.font_names = PackedStringArray(["Noto Sans CJK SC", "Microsoft YaHei", "sans-serif"])
		sys2.font_weight = 400
		_font_regular = sys2
	return _font_regular


func _fmt_dur(sec: float) -> String:
	return "%d分%02d秒" % [int(sec) / 60, int(sec) % 60]


func _label(parent: Node, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	UIKit.style_label(l, size, color, align, _ui_font(), maxi(4, size / 8), Palettes.RHYTHM["panel"])
	parent.add_child(l)
	return l


func _panel_style(bg: Color, radius: int, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	return UIKit.stylebox(bg, radius, border, bw, 16, false)


func build(owner, on_import: Callable) -> void:
	# 从 rhythm.gd 原 _build_ui() 搬入：Control 树与节点引用归本模块持有
	host = owner
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	host.add_child(ui_layer)
	flash_rect = ColorRect.new()
	flash_rect.color = Color(1, 1, 1, 0)
	flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(flash_rect)
	# 左上分数面板
	var hp := PanelContainer.new()
	hp.position = Vector2(UIStyle.SAFE_MARGIN, UIStyle.SAFE_MARGIN)
	hp.add_theme_stylebox_override("panel",
		_panel_style(Color(Palettes.RHYTHM["void"], 0.78), 16, Palettes.RHYTHM["cyan"], 3))
	ui_layer.add_child(hp)
	var vb := VBoxContainer.new()
	hp.add_child(vb)
	hud_panel = hp
	hud_score = _label(vb, UIStyle.SIZE_DISPLAY, Palettes.RHYTHM["cream"], HORIZONTAL_ALIGNMENT_LEFT)
	# 连击读数：右侧独立显示（左侧面板只留分数；OpenSpec rhythm-hud）
	hud_combo = _label(ui_layer, UIStyle.SIZE_BODY, Palettes.RHYTHM["blue_pale"],
		HORIZONTAL_ALIGNMENT_RIGHT)
	hud_combo.anchor_left = 1.0; hud_combo.anchor_right = 1.0
	# 顶部 BPM
	hud_bpm = _label(ui_layer, UIStyle.SIZE_TITLE, Color.WHITE)
	hud_bpm.anchor_left = 0.5; hud_bpm.anchor_right = 0.5
	hud_bpm.offset_left = -280; hud_bpm.offset_right = 280
	hud_bpm.offset_top = UIStyle.SAFE_MARGIN; hud_bpm.offset_bottom = UIStyle.SAFE_MARGIN + 44
	# 右侧节拍轨道
	lane = PanelContainer.new()
	lane.add_theme_stylebox_override("panel",
		_panel_style(Color(Palettes.RHYTHM["panel"], 0.55), 28, Color(1, 1, 1, 0.35), 3))
	ui_layer.add_child(lane)
	ring = PanelContainer.new()
	var rsb := StyleBoxFlat.new()
	rsb.bg_color = Color(1, 1, 1, 0.10)
	rsb.set_corner_radius_all(52)
	rsb.set_border_width_all(7)
	rsb.border_color = Color.WHITE
	rsb.set_content_margin_all(0)
	ring.add_theme_stylebox_override("panel", rsb)
	ring.custom_minimum_size = Vector2(104, 104)
	ring.size = Vector2(104, 104)
	ui_layer.add_child(ring)
	ring_label = _label(ring, UIStyle.SIZE_TITLE, Color.WHITE)
	ring_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	ring_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# 儿童大提示（底部中央偏左，不挡轨道）
	prompt_panel = PanelContainer.new()
	prompt_panel.add_theme_stylebox_override("panel",
		_panel_style(Color(Palettes.RHYTHM["cream"], 0.97), 26, Palettes.RHYTHM["amber"], 5))
	ui_layer.add_child(prompt_panel)
	var pv := VBoxContainer.new()
	prompt_panel.add_child(pv)
	prompt_label = _label(pv, UIStyle.SIZE_DISPLAY, Palettes.RHYTHM["panel"])
	prompt_key = _label(pv, UIStyle.SIZE_SECONDARY, Palettes.RHYTHM["panel"])
	# 顶部中间里程碑提示（「太棒了！」，两种模式通用；判定词不再弹出）
	popup_label = _label(ui_layer, UIStyle.SIZE_DISPLAY, Palettes.RHYTHM["amber"])
	popup_label.anchor_left = 0.5; popup_label.anchor_right = 0.5
	popup_label.offset_left = -320; popup_label.offset_right = 320
	popup_label.offset_top = 90; popup_label.offset_bottom = 180
	popup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# 预备拍大字
	count_label = _label(ui_layer, 190, Color.WHITE)
	count_label.anchor_left = 0.5; count_label.anchor_right = 0.5
	count_label.anchor_top = 0.5; count_label.anchor_bottom = 0.5
	count_label.offset_left = -200; count_label.offset_right = 200
	count_label.offset_top = -140; count_label.offset_bottom = 140
	count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# 准备/结算面板
	panel = PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -340; panel.offset_right = 340
	panel.offset_top = -290; panel.offset_bottom = 290
	panel.add_theme_stylebox_override("panel",
		_panel_style(Color(Palettes.RHYTHM["void"], 0.94), 28, Palettes.RHYTHM["purple"], 4))
	ui_layer.add_child(panel)
	var pb := VBoxContainer.new()
	pb.add_theme_constant_override("separation", 14)
	panel.add_child(pb)
	panel_title = _label(pb, UIStyle.SIZE_DISPLAY, Palettes.RHYTHM["peach"])
	panel_body = _label(pb, UIStyle.SIZE_BODY, Color.WHITE)
	panel_body.add_theme_font_override("font", _ui_font_regular())
	panel_hint = _label(pb, UIStyle.SIZE_SECONDARY, Palettes.RHYTHM["blue_pale"])
	panel_hint.add_theme_font_override("font", _ui_font_regular())
	pause_label = _label(ui_layer, UIStyle.SIZE_DISPLAY, Color.WHITE)
	pause_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pause_label.text = UIStyle.PAUSE_TITLE + "\nEsc 继续 · B 回大厅"
	pause_label.visible = false
	mode_label = _label(ui_layer, UIStyle.SIZE_BODY, Palettes.RHYTHM["blue_pale"],
		HORIZONTAL_ALIGNMENT_RIGHT)
	mode_label.anchor_left = 1.0; mode_label.anchor_right = 1.0
	mode_label.offset_left = -300; mode_label.offset_right = -float(UIStyle.SAFE_MARGIN)
	mode_label.offset_top = UIStyle.SAFE_MARGIN; mode_label.offset_bottom = UIStyle.SAFE_MARGIN + 36
	mode_label.text = "V 领舞儿童模式"
	# 自选歌曲导入对话框（选歌页按 I）：选本地音频，导入后直接开玩
	file_dialog = FileDialog.new()
	file_dialog.title = "导入本地歌曲"
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(
		["*.mp3, *.wav, *.ogg ; 音频文件"])
	file_dialog.file_selected.connect(on_import)
	ui_layer.add_child(file_dialog)
	_build_fp_hud()
	_layout_ui()


func _build_fp_hud() -> void:
	# 左右大箭头提示：左青右粉，平时半透明，下一个动作在该侧时脉冲放大，命中闪光
	arrow_l = Polygon2D.new()
	arrow_l.polygon = PackedVector2Array([Vector2(-52, 0), Vector2(8, -58),
		Vector2(8, -24), Vector2(52, -24), Vector2(52, 24), Vector2(8, 24),
		Vector2(8, 58)])
	arrow_l.color = Color(Palettes.RHYTHM["cyan"], 0.30)
	ui_layer.add_child(arrow_l)
	arrow_r = Polygon2D.new()
	arrow_r.polygon = PackedVector2Array([Vector2(52, 0), Vector2(-8, -58),
		Vector2(-8, -24), Vector2(-52, -24), Vector2(-52, 24), Vector2(-8, 24),
		Vector2(-8, 58)])
	arrow_r.color = Color(Palettes.RHYTHM["pink"], 0.30)
	ui_layer.add_child(arrow_r)
	arrow_l_label = _label(ui_layer, 44, Palettes.RHYTHM["cyan_soft"])
	arrow_l_label.text = "左"
	arrow_r_label = _label(ui_layer, 44, Palettes.RHYTHM["pink"])
	arrow_r_label.text = "右"
	# 左下真实动作预留区：未来接摄像头真人画面/骨骼镜像，现在骨骼模拟演示占位
	preview_panel = PanelContainer.new()
	preview_panel.add_theme_stylebox_override("panel",
		_panel_style(Color(Palettes.RHYTHM["void"], 0.88), 14, Palettes.RHYTHM["cyan"], 3))
	ui_layer.add_child(preview_panel)
	var pvb := VBoxContainer.new()
	pvb.add_theme_constant_override("separation", 2)
	preview_panel.add_child(pvb)
	var title_row := HBoxContainer.new()
	pvb.add_child(title_row)
	preview_title = _label(title_row, 24, Palettes.RHYTHM["blue_pale"],
		HORIZONTAL_ALIGNMENT_LEFT)
	preview_title.text = "演示"
	preview_area = Control.new()
	preview_area.custom_minimum_size = Vector2(196, 218)
	preview_area.clip_contents = true
	pvb.add_child(preview_area)
	# 骨骼线：左青右粉躯干白（关节坐标在 update_preview 里算）
	var bone_specs := [
		["neck", "hip", Color.WHITE], ["neck", "sh_l", Palettes.RHYTHM["cyan_soft"]],
		["neck", "sh_r", Palettes.RHYTHM["pink"]],
		["sh_l", "el_l", Palettes.RHYTHM["cyan_soft"]], ["el_l", "wr_l", Palettes.RHYTHM["cyan_soft"]],
		["sh_r", "el_r", Palettes.RHYTHM["pink"]], ["el_r", "wr_r", Palettes.RHYTHM["pink"]],
		["hip", "kn_l", Palettes.RHYTHM["cyan_soft"]], ["kn_l", "ft_l", Palettes.RHYTHM["cyan_soft"]],
		["hip", "kn_r", Palettes.RHYTHM["pink"]], ["kn_r", "ft_r", Palettes.RHYTHM["pink"]]]
	for spec in bone_specs:
		var ln := Line2D.new()
		ln.width = 6.0
		ln.default_color = spec[2]
		ln.begin_cap_mode = Line2D.LINE_CAP_ROUND
		ln.end_cap_mode = Line2D.LINE_CAP_ROUND
		preview_area.add_child(ln)
		skel_lines.append({"line": ln, "a": spec[0], "b": spec[1]})
	for jname in ["head", "wr_l", "wr_r", "ft_l", "ft_r"]:
		var dot := Polygon2D.new()
		var pts := PackedVector2Array()
		for i in range(16):
			var a := TAU * float(i) / 16.0
			pts.append(Vector2(cos(a), sin(a)) * (13.0 if jname == "head" else 6.0))
		dot.polygon = pts
		dot.color = Color.WHITE if jname == "head" else \
			(Palettes.RHYTHM["cyan_soft"] if jname.ends_with("_l") else Palettes.RHYTHM["pink"])
		preview_area.add_child(dot)
		skel_joints.append({"dot": dot, "name": jname})
	preview_sub = _label(pvb, UIStyle.SIZE_SECONDARY, Palettes.RHYTHM["blue_pale"])
	preview_sub.text = ""
	preview_sub.visible = false  # 演示占位不再显示说明文字，只保留标题「演示」


func ensure_lane_pool() -> void:
	# 从 rhythm.gd _ensure_pools() 的 UI 部分搬入：节拍轨道方块池
	for i in range(16):
		var node := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(42)
		sb.set_border_width_all(5)
		sb.border_color = Color.WHITE
		sb.set_content_margin_all(0)
		node.add_theme_stylebox_override("panel", sb)
		node.custom_minimum_size = Vector2(84, 84)
		node.size = Vector2(84, 84)
		node.visible = false
		ui_layer.add_child(node)
		var gl := _label(node, UIStyle.SIZE_BODY, Color.WHITE)
		gl.set_anchors_preset(Control.PRESET_FULL_RECT)
		gl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lane_pool.append(node)


func _layout_ui() -> void:
	# UI 按 720p 设计，窗口/录制分辨率变化时整体缩放，避免小窗下提示面板占满屏。
	# 仅视口尺寸/模式变化时重排：旧实现每帧写几十个 Control 位置尺寸。
	var vp: Vector2 = host.get_viewport().get_visible_rect().size
	var layout_key: String = "%dx%d|%s" % [int(vp.x), int(vp.y), host.view_mode]
	if layout_key == _layout_key:
		return
	_layout_key = layout_key
	var s := clampf(vp.y / 720.0, 0.6, 1.6)
	# 左上分数面板放到 CameraStatus 胶囊（(SAFE_MARGIN,SAFE_MARGIN)，高约 50）下方，避免被盖住
	hud_panel.position = Vector2(UIStyle.SAFE_MARGIN * s, (UIStyle.SAFE_MARGIN + 56) * s)
	var lane_x := vp.x - 150.0 * s
	lane.position = Vector2(lane_x - 72 * s, 84 * s)
	lane.size = Vector2(144 * s, vp.y - 150 * s)
	ring.position = Vector2(lane_x - 52 * s, vp.y - 222 * s)
	ring.size = Vector2(104 * s, 104 * s)
	if arrow_l != null:
		arrow_l.position = Vector2(118 * s, vp.y * 0.42)
		arrow_r.position = Vector2(vp.x - 118 * s, vp.y * 0.42)
		arrow_l_label.position = Vector2(118 * s - 30 * s, vp.y * 0.42 - 124 * s)
		arrow_l_label.size = Vector2(60 * s, 52 * s)
		arrow_r_label.position = Vector2(vp.x - 118 * s - 30 * s, vp.y * 0.42 - 124 * s)
		arrow_r_label.size = Vector2(60 * s, 52 * s)
	if preview_panel != null:
		# 说明文字已去掉（只留「演示」），面板高度相应收紧
		preview_panel.position = Vector2(UIStyle.SAFE_MARGIN * s, vp.y - (UIStyle.SAFE_MARGIN + 274) * s)
		preview_panel.size = Vector2(232 * s, 274 * s)
	if host.view_mode == "fp":
		# 第一视角提示放顶部中央，不挡底部方块与迎面音符
		prompt_panel.position = Vector2(vp.x * 0.5 - 175 * s, 58 * s)
		prompt_panel.size = Vector2(350 * s, 112 * s)
	else:
		prompt_panel.position = Vector2(vp.x * 0.5 - 330 * s, vp.y - 196 * s)
		prompt_panel.size = Vector2(470 * s, 168 * s)
	# 连击读数：右侧（模式标注下方、右对齐）；领舞模式右侧有节拍轨道，读数让到轨道左侧
	if host.view_mode == "leader":
		hud_combo.offset_right = -(UIStyle.SAFE_MARGIN + 160.0) * s
		hud_combo.offset_left = hud_combo.offset_right - 360 * s
	else:
		hud_combo.offset_left = -360 * s; hud_combo.offset_right = -float(UIStyle.SAFE_MARGIN) * s
	hud_combo.offset_top = vp.y * 0.32; hud_combo.offset_bottom = vp.y * 0.32 + 78 * s
	# 顶部中间里程碑提示：固定位置、两种模式一致
	popup_label.anchor_left = 0.5; popup_label.anchor_right = 0.5
	popup_label.anchor_top = 0.0; popup_label.anchor_bottom = 0.0
	popup_label.offset_left = -320 * s; popup_label.offset_right = 320 * s
	popup_label.offset_top = UIStyle.SAFE_MARGIN + 68 * s
	popup_label.offset_bottom = UIStyle.SAFE_MARGIN + 68 * s + 96 * s
	popup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if absf(s - ui_scale) < 0.01:
		return
	ui_scale = s
	hud_score.add_theme_font_size_override("font_size", int(UIStyle.SIZE_DISPLAY * s))
	hud_combo.add_theme_font_size_override("font_size", int(54 * s))
	hud_bpm.add_theme_font_size_override("font_size", int(38 * s))
	prompt_label.add_theme_font_size_override("font_size", int(UIStyle.SIZE_DISPLAY * s))
	prompt_key.add_theme_font_size_override("font_size", int(UIStyle.SIZE_SECONDARY * s))
	popup_label.add_theme_font_size_override("font_size", int(76 * s))
	count_label.add_theme_font_size_override("font_size", int(190 * s))
	panel_title.add_theme_font_size_override("font_size", int(62 * s))
	panel_body.add_theme_font_size_override("font_size", int(30 * s))
	panel_hint.add_theme_font_size_override("font_size", int(22 * s))
	ring_label.add_theme_font_size_override("font_size", int(UIStyle.SIZE_TITLE * s))
	if mode_label != null:
		mode_label.add_theme_font_size_override("font_size", int(UIStyle.SIZE_BODY * s))
	if arrow_l_label != null:
		arrow_l_label.add_theme_font_size_override("font_size", int(UIStyle.SIZE_DISPLAY * s))
		arrow_r_label.add_theme_font_size_override("font_size", int(UIStyle.SIZE_DISPLAY * s))
		preview_title.add_theme_font_size_override("font_size", int(UIStyle.SIZE_BODY * s))
		preview_sub.add_theme_font_size_override("font_size", int(UIStyle.SIZE_SECONDARY * s))
	panel.offset_left = -410 * s; panel.offset_right = 410 * s
	panel.offset_top = -320 * s; panel.offset_bottom = 320 * s
	var rsb := ring.get_theme_stylebox("panel") as StyleBoxFlat
	rsb.set_corner_radius_all(int(52 * s))
	rsb.set_border_width_all(maxi(3, int(7 * s)))
	for node in lane_pool:
		var pc := node as PanelContainer
		pc.custom_minimum_size = Vector2(84 * s, 84 * s)
		pc.size = Vector2(84 * s, 84 * s)
		var sb := pc.get_theme_stylebox("panel") as StyleBoxFlat
		sb.set_corner_radius_all(int(42 * s))
		(pc.get_child(0) as Label).add_theme_font_size_override("font_size", int(UIStyle.SIZE_BODY * s))


func refresh_ready() -> void:
	# 原 rhythm.gd _refresh_ready_panel()：选歌/难度页文案
	var songs: Array = host.songs
	var song_idx: int = host.song_idx
	var diff_idx: int = host.diff_idx
	panel_title.text = "音乐律动跟练"
	var lines: Array = []
	# 曲目多时只显示选中项附近 5 行，面板高度固定不溢出
	var lo := clampi(song_idx - 2, 0, maxi(0, songs.size() - 5))
	for i in range(lo, mini(songs.size(), lo + 5)):
		var mark := "▶ " if i == song_idx else "　 "
		lines.append("%s%s · %s" % [mark, songs[i]["title"], songs[i]["style"]])
	var diff: Dictionary = RhythmData.difficulties()[diff_idx]
	var diff_line := ""
	for i in range(RhythmData.difficulties().size()):
		diff_line += ("【%s】" % RhythmData.difficulties()[i]["label"]) if i == diff_idx \
			else (" %s " % RhythmData.difficulties()[i]["label"])
	lines.append("")
	if songs[song_idx].get("custom", false):
		lines.append("难度 %s · 约%d BPM" % [diff_line, int(songs[song_idx]["peak"])])
	else:
		lines.append("难度 %s · %d BPM" % [diff_line, int(diff["bpm"])])
	lines.append(diff["desc"])
	lines.append("整首约 %s · 共 %d 个动作" % [_fmt_dur(host.song_dur), host.notes.size()])
	lines.append("最佳成绩  ★ %d" % int(host._best_for(song_idx, diff_idx).get("score", 0)))
	if host.import_msg != "":
		lines.append(host.import_msg)
	panel_body.text = "\n".join(lines)
	panel_hint.text = "←→ 选歌 · ↑↓ 难度 · 回车开始 · I 导入 · Esc 返回"


func set_prompt(text: String, key_text: String, color: Color) -> void:
	prompt_label.text = text
	prompt_label.add_theme_color_override("font_color", color)
	prompt_key.text = key_text


func update_hud(score_val: int, combo_val: int) -> void:
	hud_score.text = "★ %d" % score_val
	hud_combo.text = "连击 x%d" % combo_val


func show_milestone(text: String, color: Color) -> void:
	# 仅用于顶部中间连击里程碑（每 10 连击「太棒了！」）；判定词不再弹出
	popup_label.text = text
	popup_label.add_theme_color_override("font_color", color)
	popup_label.modulate.a = 1.0
	popup_label.pivot_offset = popup_label.size * 0.5
	popup_label.scale = Vector2.ONE * UIStyle.FEEDBACK_POPUP_SCALE_FROM
	var tw: Tween = host.create_tween().set_parallel(true)
	tw.tween_property(popup_label, "scale", Vector2.ONE, UIStyle.FEEDBACK_POPUP_SCALE_TIME) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	popup_t = UIStyle.FEEDBACK_POPUP_DURATION


func tick(delta: float) -> void:
	if popup_t > 0:
		popup_t -= delta
		popup_label.modulate.a = clampf(popup_t / UIStyle.FEEDBACK_POPUP_DURATION, 0, 1)


func flash_ring(c: Color) -> void:
	var sb := ring.get_theme_stylebox("panel") as StyleBoxFlat
	sb.border_color = c
	ring.pivot_offset = ring.size * 0.5
	ring.scale = Vector2.ONE * 1.18
	var tw: Tween = host.create_tween()
	tw.tween_property(ring, "scale", Vector2.ONE, 0.25)


func mouse_to_key(event: InputEventMouseButton, owner) -> bool:
	# 鼠标只用于菜单：左键 = 回车、右键 = Esc；游戏进行中（未暂停）忽略
	var mk := 0
	if event.button_index == MOUSE_BUTTON_LEFT:
		mk = KEY_ENTER
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		mk = KEY_ESCAPE
	if mk == 0:
		return false
	if owner.state == "play" and not owner.paused_game:
		return true
	var ev := InputEventKey.new()
	ev.keycode = mk
	ev.physical_keycode = mk
	ev.pressed = true
	owner._unhandled_input(ev)
	return true


func update_fp_hud(delta: float) -> void:
	# 目标圈命中闪光衰减 + 下一个手部音符的目标圈脉冲
	var nn0: Dictionary = host._next_note() if host.state == "play" else {}
	for key in host.fp_hand_flash:
		if float(host.fp_hand_flash[key]) > 0.0:
			host.fp_hand_flash[key] = maxf(0.0, float(host.fp_hand_flash[key]) - delta * 2.6)
			(host.fp_hand_mats[key] as ShaderMaterial).set_shader_parameter(
				"emission_energy", lerpf(1.4, 3.6, float(host.fp_hand_flash[key])))
		var hring2: Node3D = host.fp_hand_rings[key]
		if not nn0.is_empty() and nn0["action"] == key \
				and float(nn0["time"]) - host.song_t <= 60.0 / float(nn0["bpm"]):
			var hp := 0.80 * (1.0 + 0.10 * (0.5 + 0.5 * sin(host.t * 10.0)))
			if float(host.fp_hand_flash[key]) <= 0.0:
				hring2.scale = Vector3.ONE * hp
		elif float(host.fp_hand_flash[key]) <= 0.0 and hring2.scale.x > 0.801:
			hring2.scale = Vector3.ONE * 0.80
	# 方块命中闪光衰减
	for key in host.fp_pad_flash:
		if float(host.fp_pad_flash[key]) > 0.0:
			host.fp_pad_flash[key] = maxf(0.0, float(host.fp_pad_flash[key]) - delta * 2.6)
			(host.fp_pad_mats[key] as ShaderMaterial).set_shader_parameter(
				"emission_energy", lerpf(1.4, 3.4, float(host.fp_pad_flash[key])))
	# 左右大箭头：下一个动作在该侧且临近时脉冲，命中闪光
	var nn: Dictionary = host._next_note() if host.state == "play" else {}
	var near_left := false
	var near_right := false
	if not nn.is_empty() and float(nn["time"]) - host.song_t <= 60.0 / float(nn["bpm"]):
		near_left = nn["action"] in ["step_1", "step_2", "hand_lu", "hand_ld"]
		near_right = nn["action"] in ["step_3", "step_4", "hand_ru", "hand_rd"]
	for side in ["left", "right"]:
		arrow_flash[side] = maxf(0.0, float(arrow_flash[side]) - delta * 2.8)
	var pulse := 0.5 + 0.5 * sin(host.t * 9.0)
	var la := 0.30 + (0.55 * pulse if near_left else 0.0) + 0.45 * float(arrow_flash["left"])
	var ra := 0.30 + (0.55 * pulse if near_right else 0.0) + 0.45 * float(arrow_flash["right"])
	arrow_l.color = Color(Palettes.RHYTHM["cyan"], clampf(la, 0.0, 1.0))
	arrow_r.color = Color(Palettes.RHYTHM["pink"], clampf(ra, 0.0, 1.0))
	var ls := (1.22 if near_left else 1.0) + 0.25 * float(arrow_flash["left"])
	var rs := (1.22 if near_right else 1.0) + 0.25 * float(arrow_flash["right"])
	arrow_l.scale = Vector2.ONE * ls * maxf(ui_scale, 0.6)
	arrow_r.scale = Vector2.ONE * rs * maxf(ui_scale, 0.6)
	update_preview()


func update_preview() -> void:
	# 第一视角左下预览：仅第一视角且摄像头已连接时才展开；
	# 检测到人且有新鲜骨骼数据（≤0.5s）→ 画真实 13 点骨架（标题「真人」）；
	# 否则回退模拟骨架 + 领舞动作演示（标题「演示」）。
	if preview_panel == null:
		return
	var fp: bool = host.view_mode == "fp"
	var perception = host.perception
	var tracking: bool = perception != null and perception.conn_state() == "tracking"
	# 骨骼反馈开关：正式视图默认不画骨骼线（调试页 camera_check / 演示页不受影响）
	preview_panel.visible = fp and tracking and GameSettings.skeleton_feedback
	if not preview_panel.visible:
		return
	var dbg: Dictionary = perception.last_debug.get(0, {}) if perception != null else {}
	var pts3: PackedVector2Array = dbg.get("points", PackedVector2Array())
	var real: bool = pts3.size() >= 13 \
		and perception.now_game() - float(dbg.get("at", -99.0)) <= 0.5
	if preview_title != null:
		var title := "真人" if real else "演示"
		if preview_title.text != title:
			preview_title.text = title
	var pts := {}
	if real:
		# 真实骨骼：13 点图像归一化坐标 → 本地（镜像 + 按画面宽高比还原 + 包围盒居中自适应）
		var area := preview_area.size if preview_area != null else Vector2(196, 218)
		var aspect := clampf(float(dbg.get("aspect", 1.333)), 0.5, 2.5)
		var raw := PackedVector2Array()
		for i in 13:
			raw.append(Vector2((1.0 - pts3[i].x) * aspect, pts3[i].y))
		var minx := 1e9
		var maxx := -1e9
		var miny := 1e9
		var maxy := -1e9
		for p in raw:
			minx = minf(minx, p.x); maxx = maxf(maxx, p.x)
			miny = minf(miny, p.y); maxy = maxf(maxy, p.y)
		var target := minf(area.x / maxf(maxx - minx, 0.02),
			area.y / maxf(maxy - miny, 0.02)) * 0.88
		var tcx := (minx + maxx) * 0.5
		var tcy := (miny + maxy) * 0.5
		if _pv_scale <= 0.0:
			_pv_scale = target; _pv_cx = tcx; _pv_cy = tcy
		else:
			_pv_scale = lerpf(_pv_scale, target, 0.15)
			_pv_cx = lerpf(_pv_cx, tcx, 0.15)
			_pv_cy = lerpf(_pv_cy, tcy, 0.15)
		var loc := PackedVector2Array()
		for p in raw:
			loc.append(area * 0.5 + Vector2((p.x - _pv_cx) * _pv_scale,
				(p.y - _pv_cy) * _pv_scale))
		pts = {
			"head": loc[0], "sh_l": loc[1], "sh_r": loc[2],
			"el_l": loc[3], "el_r": loc[4], "wr_l": loc[5], "wr_r": loc[6],
			"hip": (loc[7] + loc[8]) * 0.5, "neck": (loc[1] + loc[2]) * 0.5,
			"kn_l": loc[9], "kn_r": loc[10], "ft_l": loc[11], "ft_r": loc[12],
		}
	else:
		_pv_scale = 0.0
		var cx := 98.0
		var sway := sin(host.t * 2.2) * 4.0
		var bob := absf(sin(host.t * 3.0)) * 5.0
		pts = {
			"head": Vector2(cx + sway, 34 - bob),
			"neck": Vector2(cx + sway, 54 - bob),
			"hip": Vector2(cx + sway * 0.6, 118 - bob),
			"sh_l": Vector2(cx - 34 + sway, 62 - bob),
			"sh_r": Vector2(cx + 34 + sway, 62 - bob),
			"el_l": Vector2(cx - 52 + sway, 94 - bob),
			"el_r": Vector2(cx + 52 + sway, 94 - bob),
			"wr_l": Vector2(cx - 58 + sway, 126 - bob),
			"wr_r": Vector2(cx + 58 + sway, 126 - bob),
			"kn_l": Vector2(cx - 20, 158),
			"kn_r": Vector2(cx + 20, 158),
			"ft_l": Vector2(cx - 24, 202),
			"ft_r": Vector2(cx + 24, 202),
		}
		var act: String = "" if host.paused_game else host.leader_action
		var k := 0.0
		if act != "":
			k = pow(sin(clampf(host.leader_t / host.leader_dur, 0.0, 1.0) * PI), 0.8)
		match act:
			"hand_lu":
				pts["el_l"] = pts["el_l"].lerp(Vector2(cx - 56, 34), k)
				pts["wr_l"] = pts["wr_l"].lerp(Vector2(cx - 66, 4), k)
			"hand_ld":
				pts["el_l"] = pts["el_l"].lerp(Vector2(cx - 62, 100), k)
				pts["wr_l"] = pts["wr_l"].lerp(Vector2(cx - 76, 138), k)
			"hand_ru":
				pts["el_r"] = pts["el_r"].lerp(Vector2(cx + 56, 34), k)
				pts["wr_r"] = pts["wr_r"].lerp(Vector2(cx + 66, 4), k)
			"hand_rd":
				pts["el_r"] = pts["el_r"].lerp(Vector2(cx + 62, 100), k)
				pts["wr_r"] = pts["wr_r"].lerp(Vector2(cx + 76, 138), k)
			"step_1", "step_2":
				var reach := 46.0 if act == "step_1" else 26.0
				pts["ft_l"] = pts["ft_l"].lerp(Vector2(cx - 24 - reach, 196), k)
				pts["kn_l"] = pts["kn_l"].lerp(Vector2(cx - 20 - reach * 0.7, 150), k)
				pts["hip"] = pts["hip"].lerp(Vector2(cx - reach * 0.35, 116), k)
			"step_3", "step_4":
				var reach2 := 26.0 if act == "step_3" else 46.0
				pts["ft_r"] = pts["ft_r"].lerp(Vector2(cx + 24 + reach2, 196), k)
				pts["kn_r"] = pts["kn_r"].lerp(Vector2(cx + 20 + reach2 * 0.7, 150), k)
				pts["hip"] = pts["hip"].lerp(Vector2(cx + reach2 * 0.35, 116), k)
	for rec in skel_lines:
		(rec["line"] as Line2D).points = PackedVector2Array([pts[rec["a"]], pts[rec["b"]]])
	for rec in skel_joints:
		(rec["dot"] as Polygon2D).position = pts[rec["name"]]
