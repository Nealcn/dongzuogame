class_name GameLog
extends Node
## 结构化日志（测试排查用）：落盘 user://logs/ 按日轮转，等级分级。
## 行格式: 2026-12-30T19:40:01.123 [INFO ] [perception] 消息
## 用法: GameLog.info("perception", "...") / warn / error / debug
## ensure(tree) 挂根节点跨场景：记启动头、帧率异常（长帧/持续低帧）、退出。
## Godot 4.3 无自定义 Logger API，引擎自身错误仍走控制台；关键路径手动埋点。

enum Level { DEBUG, INFO, WARN, ERROR }

const DIR := "user://logs"
const KEEP_DAYS := 14
const MAX_FILE_BYTES := 2 * 1024 * 1024  # 单日超限轮转为 .1，再超丢弃旧的
const LONG_FRAME_MS := 120.0             # 单帧超过记 WARN（节流 5 秒一条）
const LOW_FPS := 28.0                    # 持续低帧记 WARN（节流 30 秒一条）

static var _instance: GameLog
static var _file: FileAccess
static var _file_date := ""
static var _min_level: int = Level.INFO
static var _booted := false

var _long_frame_cooldown := 0.0
var _low_fps_time := 0.0
var _low_fps_cooldown := 0.0

static func ensure(tree: SceneTree) -> GameLog:
	if _instance != null and is_instance_valid(_instance):
		return _instance
	_instance = GameLog.new()
	_instance.name = "GameLog"
	tree.root.add_child.call_deferred(_instance)
	_boot()
	return _instance

static func _boot() -> void:
	if _booted:
		return
	_booted = true
	_min_level = Level.DEBUG if OS.is_debug_build() else Level.INFO
	DirAccess.make_dir_recursive_absolute(DIR)
	_prune_old()
	info("boot", "=== 启动 %s | Godot %s | %s | debug=%s ===" % [
		ProjectSettings.get_setting("application/config/name", "game"),
		Engine.get_version_info()["string"], OS.get_name(), OS.is_debug_build()])

# ---------- 对外 API ----------

static func debug(tag: String, msg: String) -> void:
	_write(Level.DEBUG, tag, msg)

static func info(tag: String, msg: String) -> void:
	_write(Level.INFO, tag, msg)

static func warn(tag: String, msg: String) -> void:
	_write(Level.WARN, tag, msg)

static func error(tag: String, msg: String) -> void:
	_write(Level.ERROR, tag, msg)

static func log_dir_path() -> String:
	return ProjectSettings.globalize_path(DIR)

static func today_path() -> String:
	return DIR + "/game-%s.log" % _date_key()

## 打包全部日志 + 环境信息到 user:// 下的 zip，返回路径（失败返回 ""）。
static func export_bundle() -> String:
	_boot()
	if _file != null:
		_file.flush()
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	var out := "user://logs-export-%s.zip" % stamp
	var zip := ZIPPacker.new()
	if zip.open(out) != OK:
		error("log", "导出日志包失败: 无法创建 " + out)
		return ""
	var meta := "导出时间: %s\n系统: %s\nGodot: %s\n日志目录: %s\n" % [
		Time.get_datetime_string_from_system(), OS.get_name(),
		Engine.get_version_info()["string"], log_dir_path()]
	zip.start_file("说明.txt")
	zip.write_file(meta.to_utf8_buffer())
	zip.close_file()
	var count := 0
	var dir := DirAccess.open(DIR)
	if dir != null:
		for fn in dir.get_files():
			if not (fn.begins_with("game-") or fn.begins_with("godot")):  # 含引擎自身日志
				continue
			var f := FileAccess.open(DIR + "/" + fn, FileAccess.READ)
			if f == null:
				continue
			zip.start_file(fn)
			zip.write_file(f.get_buffer(f.get_length()))
			zip.close_file()
			count += 1
	zip.close()
	info("log", "日志包已导出 %s（%d 个日志文件）" % [out, count])
	return out

# ---------- 内部 ----------

static func _date_key() -> String:
	var d := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [d["year"], d["month"], d["day"]]

static func _timestamp() -> String:
	var t := Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02dT%02d:%02d:%02d.%03d" % [
		t["year"], t["month"], t["day"], t["hour"], t["minute"], t["second"],
		Time.get_ticks_msec() % 1000]

static func _level_name(level: int) -> String:
	return ["DEBUG", "INFO ", "WARN ", "ERROR"][clampi(level, 0, 3)]

static func _write(level: int, tag: String, msg: String) -> void:
	if not _booted:
		_boot()
	if level < _min_level:
		return
	var line := "%s [%s] [%s] %s" % [_timestamp(), _level_name(level), tag, msg]
	if level >= Level.ERROR:
		printerr(line)
	else:
		print(line)
	_open_today()
	if _file == null:
		return
	_file.store_line(line)
	_file.flush()  # 崩溃前最后一行也要落盘；日志量低，逐行 flush 可接受

static func _open_today() -> void:
	var today := _date_key()
	if _file != null and _file_date == today:
		if _file.get_length() < MAX_FILE_BYTES:
			return
		# 单日超限：轮转 .1 后重开
		_file.close()
		_file = null
		var p := today_path()
		DirAccess.remove_absolute(p + ".1")
		DirAccess.rename_absolute(p, p + ".1")
	if _file != null:
		_file.close()
		_file = null
	var path := today_path()
	_file = FileAccess.open(path, FileAccess.READ_WRITE)  # 追加：定位到末尾
	if _file == null:
		_file = FileAccess.open(path, FileAccess.WRITE)
	if _file != null:
		_file.seek_end()
		_file_date = today

static func _prune_old() -> void:
	var dir := DirAccess.open(DIR)
	if dir == null:
		return
	var cutoff := Time.get_unix_time_from_system() - KEEP_DAYS * 86400
	for fn in dir.get_files():
		if not (fn.begins_with("game-") or fn.begins_with("godot")):  # 含引擎自身日志
			continue
		var p := DIR + "/" + fn
		if FileAccess.get_modified_time(p) < cutoff:
			DirAccess.remove_absolute(p)

# ---------- 帧率异常监测（ensure 挂根节点后生效） ----------

func _process(delta: float) -> void:
	_long_frame_cooldown = maxf(0.0, _long_frame_cooldown - delta)
	_low_fps_cooldown = maxf(0.0, _low_fps_cooldown - delta)
	var frame_ms := delta * 1000.0
	if frame_ms > LONG_FRAME_MS and _long_frame_cooldown <= 0.0:
		_long_frame_cooldown = 5.0
		warn("perf", "长帧 %.0fms（场景 %s）" % [frame_ms, _scene_name()])
	var fps := float(Engine.get_frames_per_second())
	if fps > 0.0 and fps < LOW_FPS:
		_low_fps_time += delta
		if _low_fps_time > 3.0 and _low_fps_cooldown <= 0.0:
			_low_fps_cooldown = 30.0
			_low_fps_time = 0.0
			warn("perf", "持续低帧 fps=%.0f（场景 %s）" % [fps, _scene_name()])
	else:
		_low_fps_time = 0.0

func _scene_name() -> String:
	var s := get_tree().current_scene
	return s.name if s != null else "?"

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		info("boot", "=== 窗口关闭，退出 ===")
	elif what == NOTIFICATION_EXIT_TREE and _instance == self:
		_instance = null
