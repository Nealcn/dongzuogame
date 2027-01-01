extends SceneTree
## 色板合规自检（架构阶段5）：RULES.md §11「全局色板 16 色内，新增颜色先入板」
## 与验收标准「色板外颜色为零」的自动检查。
## 运行: godot --headless --path . --script tools/palette_selftest.gd
##
## 规则：
## 1. 色板本身（data/runner_data.gd PALETTE）必须 <= 16 色（硬上限，RULES §11）。
## 2. data/ 层除色板外的颜色字面量视为违规（数据层不该有裸 Color）。
## 3. 表现层/逻辑层里的裸 Color() 必须逐个等于色板中的某个颜色，
##    否则算「色板外颜色」，报出文件:行号与该颜色。
## 4. 例外白名单：纯黑纯白/透明与灰阶中性色不计额度；
##    尚未收敛的历史色与演示页配色登记在白名单里，
##    每收敛一处删一行，白名单清空即达成「色板外颜色为零」。

const PALETTE := RunnerData.PALETTE

## 允许的裸色白名单：每项 "文件名|行号|原因"
## 行号随代码变动会漂移，因此也支持 "文件名|*|原因" 表示该文件内所有剩余颜色。
## 用数组而非字典：GDScript 的字面量里不能写注释。
const ALLOWLIST := [
	"basketball_casual_demo.gd|*|演示场景独立配色",
	"home_demo.gd|*|演示场景独立配色",
	"main.gd|*|遗留原型（待删除）",
	"camera_check.gd|*|摄像头验证页专用配色",
	"view/camera_check_view.gd|*|摄像头验证页专用配色（原 camera_check.gd 豁免随拆分迁移）",
	"perception_demo.gd|*|感知演示页专用配色",
	"avatar_demo.gd|*|角色演示页专用配色",
	"view/runner_scene.gd|*|场景细节色待收敛",
	"rhythm.gd|*|律动霓虹主题色待收敛",
	"view/rhythm_ui.gd|*|律动霓虹主题色待收敛（原 rhythm.gd 豁免随拆分迁移）",
	"fruit_slice.gd|*|切水果霓虹主题色待收敛",
	"basketball.gd|*|篮球霓虹主题色待收敛",
	"view/runner_hud_fx.gd|*|HUD 动效色待收敛",
	"view/runner_menus.gd|*|菜单色待统一",
	"home.gd|*|大厅配色待统一",
	"view/home_pages.gd|*|大厅配色待统一（原 home.gd 豁免随拆分迁移）",
	"core/match_controller.gd|*|双人面板色待统一",
	"core/camera_status.gd|*|摄像头状态色待统一",
	"core/gesture_nav.gd|*|手势导航色待统一",
	"core/latency_calib.gd|*|延迟校准色待统一",
	"avatar.gd|*|角色材质色待统一",
	"data/rhythm_data.gd|*|律动动作色待收敛",
	"runner3d.gd|*|跑酷主脚本色待统一",
]

var _fails := 0
var _count := 0


func _check(name: String, ok: bool, detail := "") -> void:
	_count += 1
	print(("PASS " if ok else "FAIL ") + name + (" " + detail if detail != "" else ""))
	if not ok:
		_fails += 1


## 收集某文件里的裸 Color( 字面量（跳过注释行）
func _scan_file(path: String) -> Array:
	var out: Array = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var text := f.get_as_text()
	f.close()
	var lines := text.split("\n")
	for i in range(lines.size()):
		var line: String = lines[i]
		if line.strip_edges().begins_with("#"):
			continue
		var idx := 0
		while true:
			var at := line.find("Color(", idx)
			if at < 0:
				break
			var end := at + 6
			var depth := 1
			var args := ""
			while end < line.length() and depth > 0:
				var ch := line[end]
				if ch == "(":
					depth += 1
				elif ch == ")":
					depth -= 1
					if depth == 0:
						break
				args += ch
				end += 1
			out.append({"line": i + 1, "args": args})
			idx = end + 1
	return out


func _parse_color(args: String) -> Color:
	## 解析 Color(a,b,c) / Color(a,b,c,d) —— 与 Godot 语义一致
	var parts := args.split(",")
	if parts.size() < 3:
		return Color(0, 0, 0, 0)
	var v := []
	for p in parts:
		v.append(float(p.strip_edges()))
	var c := Color(v[0], v[1], v[2])
	if v.size() >= 4:
		c.a = v[3]
	return c


func _is_neutral(c: Color) -> bool:
	## 纯黑/纯白/全透明/灰阶：中性色不算色板额度
	if c.a == 0.0:
		return true
	if is_equal_approx(c.r, c.g) and is_equal_approx(c.g, c.b):
		return true
	return false


func _in_palette(c: Color) -> bool:
	for k in PALETTE:
		var p: Color = PALETTE[k]
		if p.is_equal_approx(c):
			return true
	return false


func _allowed(rel_path: String, line: int) -> bool:
	for key in ALLOWLIST:
		var parts: PackedStringArray = key.split("|")
		if parts[0] != rel_path:
			continue
		if parts[1] == "*":
			return true
		if parts[1].to_int() == line:
			return true
	return false


func _init() -> void:
	# 1. 色板容量：RULES.md §11 硬上限 16 色
	var palette_size := PALETTE.size()
	_check("palette <= 16 colors", palette_size <= 16, "got %d" % palette_size)
	_check("palette non-empty", palette_size > 0, "got %d" % palette_size)

	# 2. 色板键名非空
	var empty_keys: Array = []
	for k in PALETTE:
		if str(k).strip_edges() == "":
			empty_keys.append(k)
	_check("palette keys non-empty", empty_keys.is_empty())

	# 3. 色板内颜色不重复（避免两个键同色浪费额度）
	var seen := {}
	var dupes: Array = []
	for k in PALETTE:
		var key: String = PALETTE[k].to_html()
		if seen.has(key):
			dupes.append("%s/%s" % [seen[key], k])
		seen[key] = k
	_check("palette colors unique", dupes.is_empty(), str(dupes))

	# 4. 扫描游戏代码里的裸 Color
	var root := "res://"
	var violations: Array = []
	var scanned := 0
	var total_colors := 0
	var allowed_count := 0
	for path in _gd_files("res://"):
		var rel: String = path.trim_prefix(root)
		if rel.begins_with("addons/") or rel.begins_with("tools/"):
			continue
		scanned += 1
		for hit in _scan_file(path):
			total_colors += 1
			var c := _parse_color(hit["args"])
			if _in_palette(c) or _is_neutral(c):
				continue
			if _allowed(rel, int(hit["line"])):
				allowed_count += 1
				continue
			violations.append("%s:%d %s" % [rel, int(hit["line"]), c.to_html(false)])
	_check("scanned game scripts", scanned > 0, "%d files, %d colors" % [scanned, total_colors])
	_check("no out-of-palette colors", violations.is_empty(),
		"%d allowed, %d violations: %s" % [allowed_count, violations.size(),
			str(violations.slice(0, 8))])

	# 5. 数据层的派生色表必须全部引用色板（本次重构的核心：KIND_COLORS /
	#    KENNEY_RECOLOR 不再是裸 Color，而是 PALETTE 的引用）
	var kind_outside: Array = []
	for k in RunnerData.KIND_COLORS:
		if not _in_palette(RunnerData.KIND_COLORS[k]):
			kind_outside.append(k)
	_check("KIND_COLORS references palette", kind_outside.is_empty(), str(kind_outside))
	var kenney_outside: Array = []
	for k in RunnerData.KENNEY_RECOLOR:
		if not _in_palette(RunnerData.KENNEY_RECOLOR[k]):
			kenney_outside.append(k)
	_check("KENNEY_RECOLOR references palette", kenney_outside.is_empty(),
		str(kenney_outside))

	# 6. 白名单条目对应的文件必须仍存在（防止白名单掩盖整文件删除）
	var dead_allow: Array = []
	for key in ALLOWLIST:
		var parts: PackedStringArray = key.split("|")
		if not FileAccess.file_exists(root + parts[0]):
			dead_allow.append(parts[0])
	_check("allowlist entries exist", dead_allow.is_empty(), str(dead_allow))

	print("PALETTE SELFTEST %d checks, %d failures" % [_count, _fails])
	quit(1 if _fails > 0 else 0)


func _gd_files(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if d.current_is_dir():
			if name != "addons" and name != ".godot":
				out.append_array(_gd_files(dir_path.path_join(name)))
		elif name.ends_with(".gd"):
			out.append(dir_path.path_join(name))
		name = d.get_next()
	d.list_dir_end()
	return out
