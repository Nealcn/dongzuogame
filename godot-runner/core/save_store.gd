class_name SaveStore
extends RefCounted
## 存档服务（架构阶段4）：带版本号的 JSON 存档，旧格式自动迁移，损坏回退默认值不崩溃。
## 格式: {"version": 1, "data": {...}}；无 version 的旧文件视为 v0 直接作 data。
## 写入走临时文件 + 原子改名，并保留 .bak：断电/崩溃不会把唯一存档截断成半截 JSON。

const CURRENT_VERSION := 1
const MAX_SAVE_BYTES := 1024 * 1024  # 档案/设置远小于此；超限视为损坏，防异常文件拖垮启动

static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_SAVE_BYTES:
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else null

static func load_data(path: String, defaults: Dictionary) -> Dictionary:
	var parsed = _read_json(path)
	if not (parsed is Dictionary):
		parsed = _read_json(path + ".bak")  # 主文件损坏/截断时回退上一份完整存档
	if not (parsed is Dictionary):
		return defaults.duplicate(true)
	var data: Variant = parsed.get("data", parsed) if parsed.has("version") else parsed
	if not (data is Dictionary):
		return defaults.duplicate(true)
	var out := defaults.duplicate(true)
	for k in data:
		out[k] = data[k]
	return out

static func save_data(path: String, data: Dictionary) -> bool:
	var text := JSON.stringify({"version": CURRENT_VERSION, "data": data})
	if text.to_utf8_buffer().size() > MAX_SAVE_BYTES:
		push_error("SaveStore: refuse oversized save " + path)
		return false
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("SaveStore: cannot open temp save " + tmp)
		return false
	f.store_string(text)
	f.flush()
	f.close()
	# 先把旧主文件轮换为 .bak，再原子改名临时文件；任一步失败都不丢旧存档。
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path + ".bak")
		var bak_err := DirAccess.rename_absolute(path, path + ".bak")
		if bak_err != OK:
			DirAccess.remove_absolute(tmp)
			push_error("SaveStore: backup rotate failed %s (%s)" % [path, bak_err])
			return false
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		if FileAccess.file_exists(path + ".bak") and not FileAccess.file_exists(path):
			DirAccess.rename_absolute(path + ".bak", path)
		DirAccess.remove_absolute(tmp)
		push_error("SaveStore: atomic rename failed %s (%s)" % [path, err])
		return false
	return true
