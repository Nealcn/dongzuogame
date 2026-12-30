class_name SaveStore
extends RefCounted
## 存档服务（架构阶段4）：带版本号的 JSON 存档，旧格式自动迁移，损坏回退默认值不崩溃。
## 格式: {"version": 1, "data": {...}}；无 version 的旧文件视为 v0 直接作 data。

const CURRENT_VERSION := 1

static func load_data(path: String, defaults: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(path):
		return defaults.duplicate(true)
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return defaults.duplicate(true)
	var data: Dictionary = parsed.get("data", parsed) if parsed.has("version") else parsed
	if not (data is Dictionary):
		return defaults.duplicate(true)
	var out := defaults.duplicate(true)
	for k in data:
		out[k] = data[k]
	return out

static func save_data(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"version": CURRENT_VERSION, "data": data}))
