class_name MatchController
extends Node
## 双人对局协调器（架构阶段3）：持有两份 RunnerView（各一份 RunSession）+ 分屏层。
## 单人 = 1 份 RunnerView 直接跑；双人由本控制器建分屏、计时、结算、输入路由。
## RunnerView 不再自己实例化自己做协调——协调逻辑全在这里。

signal match_finished(winner_text: String)

var layer: CanvasLayer = null
var players: Array = []  # 两份 RunnerView
var done := false
var t := 0.0
var result_t := 0.0
var record_mode := false
var timer_label: Label
var result_panel: PanelContainer
var result_body: Label
var _host: Node = null  # 宿主 RunnerView（提供字体/主题/音效/选角）

func is_active() -> bool:
	return layer != null

func start(host: Node) -> void:
	_host = host
	if layer != null:
		layer.queue_free()
		layer = null
		players.clear()
	layer = CanvasLayer.new()
	layer.layer = 20
	host.add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.08, 0.2) if host._is_future() else Color(0.74, 0.83, 0.78)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var scene: PackedScene = load("res://runner3d.tscn")
	for i in range(2):
		var cont := SubViewportContainer.new()
		cont.anchor_left = 0.5 * i
		cont.anchor_right = 0.5 * (i + 1)
		cont.anchor_top = 0.0
		cont.anchor_bottom = 1.0
		cont.stretch = true
		layer.add_child(cont)
		var vp := SubViewport.new()
		var ws := host.get_viewport().get_visible_rect().size
		vp.size = Vector2i(int(ws.x / 2), int(ws.y))
		vp.own_world_3d = true
		vp.msaa_3d = Viewport.MSAA_DISABLED if (host.record2p or host.quality == 0) else Viewport.MSAA_2X
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if host.quality == 0 else Viewport.SCREEN_SPACE_AA_FXAA
		vp.scaling_3d_scale = 0.85 if host.quality == 0 else 1.0
		vp.handle_input_locally = false
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		cont.add_child(vp)
		var pl: Node = scene.instantiate()
		pl.split_view = true
		pl.player_id = i
		pl.demo = host.demo
		pl.record2p = host.record2p
		pl.sel_idx = host.sel_idx if i == 0 else (host.sel2_idx if host.sel2_idx >= 0 else (host.sel_idx + 1) % host.MODELS.size())
		pl.demo_item_queue = ["attack", "double", "shield"] if i == 0 else ["glide", "attack", "shield"]
		vp.add_child(pl)
		players.append(pl)
	players[0].peer = players[1]
	players[1].peer = players[0]
	var divider := ColorRect.new()
	divider.color = Color(0.99, 0.96, 0.88, 0.55)
	divider.anchor_left = 0.5
	divider.anchor_right = 0.5
	divider.anchor_top = 0.0
	divider.anchor_bottom = 1.0
	divider.offset_left = -2
	divider.offset_right = 2
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(divider)
	for i in range(2):
		var lab := Label.new()
		lab.text = "P%d" % (i + 1)
		lab.add_theme_font_override("font", host._ui_font())
		lab.add_theme_font_size_override("font_size", 34)
		lab.add_theme_color_override("font_color", Color(0.35, 0.62, 0.95) if i == 0 else Color(0.98, 0.58, 0.28))
		lab.add_theme_color_override("font_outline_color", Color(0.99, 0.96, 0.88))
		lab.add_theme_constant_override("outline_size", 10)
		lab.anchor_left = 0.25 + 0.5 * i
		lab.anchor_right = 0.25 + 0.5 * i
		lab.anchor_top = 1.0
		lab.anchor_bottom = 1.0
		lab.offset_left = -24
		lab.offset_top = -52
		layer.add_child(lab)
	var timer_panel := PanelContainer.new()
	timer_panel.anchor_left = 0.5; timer_panel.anchor_right = 0.5
	timer_panel.offset_left = -54; timer_panel.offset_right = 54
	timer_panel.offset_top = 168; timer_panel.offset_bottom = 218
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(1.0, 1.0, 1.0, 0.96)
	tsb.set_corner_radius_all(25)
	tsb.border_width_bottom = 4
	tsb.border_color = Color(0.45, 0.68, 0.48)
	timer_panel.add_theme_stylebox_override("panel", tsb)
	timer_panel.z_index = 10
	layer.add_child(timer_panel)
	timer_label = Label.new()
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	timer_label.add_theme_font_override("font", host._ui_font())
	timer_label.add_theme_font_size_override("font_size", 30)
	timer_label.add_theme_color_override("font_color", Color(0.16, 0.32, 0.3))
	timer_panel.add_child(timer_label)
	result_panel = PanelContainer.new()
	result_panel.anchor_left = 0.5; result_panel.anchor_right = 0.5
	result_panel.anchor_top = 0.5; result_panel.anchor_bottom = 0.5
	result_panel.offset_left = -360; result_panel.offset_right = 360
	result_panel.offset_top = -250; result_panel.offset_bottom = 250
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 1.0, 1.0, 0.97)
	sb.set_corner_radius_all(28)
	sb.set_content_margin_all(36)
	result_panel.add_theme_stylebox_override("panel", sb)
	result_panel.visible = false
	layer.add_child(result_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 20)
	result_panel.add_child(vb)
	var title := Label.new()
	title.text = "双人结算"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", host._ui_font())
	title.add_theme_font_size_override("font_size", 56)
	title.add_theme_color_override("font_color", Color(0.16, 0.36, 0.42))
	vb.add_child(title)
	result_body = Label.new()
	result_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_body.add_theme_font_override("font", host._ui_font())
	result_body.add_theme_font_size_override("font_size", 36)
	result_body.add_theme_color_override("font_color", Color(0.3, 0.24, 0.16))
	vb.add_child(result_body)
	var hint := Label.new()
	hint.text = "回车再来一局 · Esc 回大厅"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_override("font", host._ui_font())
	hint.add_theme_font_size_override("font_size", 28)
	hint.add_theme_color_override("font_color", Color(0.45, 0.55, 0.5))
	vb.add_child(hint)
	done = false
	t = 0.0
	result_t = 0.0
	record_mode = host.record2p

func route_key(keycode: int) -> void:
	if done:
		return
	for pl in players:
		if is_instance_valid(pl):
			pl.handle_key(keycode)

func route_perception(player_id: int, kind: String, t_event_game: float) -> void:
	# 双人感知按 player_id 路由（协议 v2 players[] 到来前默认 P1）
	if done or players.is_empty():
		return
	var idx := clampi(player_id, 0, players.size() - 1)
	players[idx]._do_action(kind, t_event_game)

func tick(delta: float) -> void:
	if not is_active():
		return
	if done:
		result_t += delta
		if record_mode and result_t > 2.6:
			get_tree().quit()
		return
	if players.size() != 2 or not is_instance_valid(players[0]) or not is_instance_valid(players[1]):
		return
	var limit := 15.5 if record_mode else 90.0
	if players[0].state_name() == "play":
		t += delta
	timer_label.text = "%ds" % int(ceil(max(limit - t, 0.0)))
	if players[0].lives <= 0 or players[1].lives <= 0 or t >= limit:
		finish()

func finish() -> void:
	if done or players.size() != 2:
		return  # 幂等：重复 finish 不重复结算/信号
	done = true
	result_t = 0.0
	var p1: Node = players[0]
	var p2: Node = players[1]
	for pl in players:
		if pl.state_name() == "play":
			pl._enter_state("result")
	var winner := ""
	if p1.lives <= 0 and p2.lives > 0:
		winner = "P2 获胜！"
	elif p2.lives <= 0 and p1.lives > 0:
		winner = "P1 获胜！"
	elif p1.score != p2.score:
		winner = "P1 获胜！" if p1.score > p2.score else "P2 获胜！"
	elif int(p1.dist) != int(p2.dist):
		winner = "P1 获胜！" if p1.dist > p2.dist else "P2 获胜！"
	else:
		winner = "平局！"
	result_body.text = "%s\n\nP1  ★ %d   %dm   连击 x%d   %s\nP2  ★ %d   %dm   连击 x%d   %s" % [
		winner,
		p1.score, int(p1.dist), p1.max_combo, "♥".repeat(max(p1.lives, 0)),
		p2.score, int(p2.dist), p2.max_combo, "♥".repeat(max(p2.lives, 0))]
	result_panel.visible = true
	result_panel.pivot_offset = Vector2(360, 250)
	result_panel.scale = Vector2.ONE * 0.92
	var tw := create_tween()
	tw.tween_property(result_panel, "scale", Vector2.ONE, 0.45) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_host.play_sfx("milestone", 1.0, -6.0)
	match_finished.emit(winner)

func stop() -> void:
	if layer != null:
		layer.queue_free()
		layer = null
	players.clear()  # 节点随 layer 延迟释放，引用立即清掉防路由到垂死节点
	done = false
	t = 0.0
