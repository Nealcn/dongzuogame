extends SceneTree
## 分模式色板合规自检（OpenSpec improve-game-experience 2.4；RULES §37）
## 规则：
## 1. 每个模式色板（Palettes.* + RunnerData.PALETTE）≤16 色、键非空、色不重复；
## 2. 游戏代码里的裸 Color() 必须属于「该文件模式归属」的色板，或为共享中性灰/透明；
##    文件归属见 FILE_GROUPS（首页/验证页/通用服务→UI，角色→CHARACTER，跑酷→RUNNER，
##    律动→RHYTHM，篮球→BASKETBALL，切水果→FRUIT，太极→TAICHI 预留）；
## 3. 白名单只剩演示页（*_demo.gd）与遗留 main.gd，每项写原因；每收敛一处删一行；
## 4. 色板定义文件 data/palettes.gd 与 data/runner_data.gd 的色板字面量本身允许（属并集）。
## 运行: godot --headless --path . --script tools/palette_selftest.gd

const RUNNER_PALETTE := RunnerData.PALETTE
const MODE_GROUPS := ["UI", "CHARACTER", "RHYTHM", "BASKETBALL", "FRUIT", "TAICHI"]

## 文件（相对 res://）→ 允许的模式色板组
const FILE_GROUPS := {
	"home.gd": ["UI"],
	"camera_check.gd": ["UI"],
	"view/home_pages.gd": ["UI"],
	"view/camera_check_view.gd": ["UI"],
	"core/camera_status.gd": ["UI"],
	"core/gesture_nav.gd": ["UI"],
	"core/latency_calib.gd": ["UI"],
	"core/match_controller.gd": ["UI"],
	"core/ui_style.gd": ["UI"],
	"core/ui_kit.gd": ["UI"],
	"avatar.gd": ["CHARACTER"],
	"rhythm.gd": ["RHYTHM"],
	"view/rhythm_ui.gd": ["RHYTHM"],
	"data/rhythm_data.gd": ["RHYTHM"],
	"runner3d.gd": ["RUNNER"],
	"view/runner_scene.gd": ["RUNNER"],
	"view/runner_menus.gd": ["RUNNER"],
	"view/runner_hud_fx.gd": ["RUNNER"],
	"data/runner_data.gd": ["RUNNER"],
	"basketball.gd": ["BASKETBALL"],
	"fruit_slice.gd": ["FRUIT"],
}

## 允许的裸色白名单：仅演示页与遗留原型（每项 "文件|*|原因"）
const ALLOWLIST := [
	"basketball_casual_demo.gd|*|演示场景独立配色",
	"home_demo.gd|*|演示场景独立配色",
	"main.gd|*|遗留原型（待删除）",
	"perception_demo.gd|*|感知演示页专用配色",
	"avatar_demo.gd|*|角色演示页专用配色",
	"ink_fruit_demo.gd|*|水墨切水果独立 Demo（自带贴图配色）",
	"neon_fruit_demo.gd|*|霓虹切水果独立 Demo（自带贴图配色）",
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
		var s := p.strip_edges()
		if not s.is_valid_float():
			# 形如 Color(Palettes.UI["x"], alpha) / Color(COLOR_CONST, a)：不是裸色字面量
			return Color(0, 0, 0, 0)
		v.append(float(s))
	var c := Color(v[0], v[1], v[2])
	if v.size() >= 4:
		c.a = v[3]
	return c


func _is_neutral(c: Color) -> bool:
	## 纯黑/纯白/全透明/灰阶：中性色不占色板额度（共享中性灰）
	if c.a == 0.0:
		return true
	if is_equal_approx(c.r, c.g) and is_equal_approx(c.g, c.b):
		return true
	return false


func _in_palette_list(c: Color, palettes: Array) -> bool:
	for pal in palettes:
		for k in pal:
			var p: Color = pal[k]
			if p.is_equal_approx(c):
				return true
	return false


func _palettes_for(rel: String) -> Array:
	## 登记文件按归属严格查；未登记文件（暂未归类的页面/新文件）按全部色板并集兜底
	var out: Array = []
	if FILE_GROUPS.has(rel):
		for g in FILE_GROUPS[rel]:
			out.append(Palettes.group(g))
		return out
	for g in MODE_GROUPS:
		out.append(Palettes.group(g))
	out.append(RUNNER_PALETTE)
	return out


func _allowed(rel_path: String) -> bool:
	for key in ALLOWLIST:
		var parts: PackedStringArray = key.split("|")
		if parts[0] == rel_path:
			return true
	return false


func _palette_checks() -> void:
	# 每个模式色板：≤16 色、键非空、色不重复
	for g in MODE_GROUPS + ["RUNNER"]:
		var pal: Dictionary = Palettes.group(g)
		var size := pal.size()
		_check("palette %s <= 16 colors" % g, size <= 16, "got %d" % size)
		_check("palette %s non-empty" % g, size > 0, "got %d" % size)
		var empty_keys: Array = []
		var seen := {}
		var dupes: Array = []
		for k in pal:
			if str(k).strip_edges() == "":
				empty_keys.append(k)
			var key: String = pal[k].to_html()
			if seen.has(key):
				dupes.append("%s/%s" % [seen[key], k])
			seen[key] = k
		_check("palette %s keys non-empty" % g, empty_keys.is_empty())
		_check("palette %s colors unique" % g, dupes.is_empty(), str(dupes))


func _init() -> void:
	_palette_checks()

	# 扫描游戏代码里的裸 Color：按文件模式归属校验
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
		var palettes := _palettes_for(rel)
		for hit in _scan_file(path):
			total_colors += 1
			var c := _parse_color(hit["args"])
			if _is_neutral(c) or _in_palette_list(c, palettes):
				continue
			if _allowed(rel):
				allowed_count += 1
				continue
			violations.append("%s:%d %s" % [rel, int(hit["line"]), c.to_html(false)])
	_check("scanned game scripts", scanned > 0, "%d files, %d colors" % [scanned, total_colors])
	_check("no out-of-palette colors", violations.is_empty(),
		"%d allowed, %d violations: %s" % [allowed_count, violations.size(),
			str(violations.slice(0, 8))])
	_check("only demos/legacy allowlisted", ALLOWLIST.size() <= 8, "%d entries" % ALLOWLIST.size())

	# 数据层的派生色表必须全部引用色板
	var kind_outside: Array = []
	for k in RunnerData.KIND_COLORS:
		if not _in_palette_list(RunnerData.KIND_COLORS[k], [RUNNER_PALETTE]):
			kind_outside.append(k)
	_check("KIND_COLORS references palette", kind_outside.is_empty(), str(kind_outside))
	var kenney_outside: Array = []
	for k in RunnerData.KENNEY_RECOLOR:
		if not _in_palette_list(RunnerData.KENNEY_RECOLOR[k], [RUNNER_PALETTE]):
			kenney_outside.append(k)
	_check("KENNEY_RECOLOR references palette", kenney_outside.is_empty(),
		str(kenney_outside))

	# 白名单条目对应的文件必须仍存在（防止白名单掩盖整文件删除）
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
