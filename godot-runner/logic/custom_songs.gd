class_name CustomSongs
extends RefCounted
## 自选歌曲包（律动 MVP）：扫描 user://custom_songs/<歌名>/{audio.*,chart.json}，
## 谱面由 tools/import_song.py 离线生成（节拍检测+三档谱面），游戏只负责加载游玩，
## 判定/计分走现有 RhythmSession，玩法数值不变。规则见 RULES-rhythm.md §12。

const ChartGeneratorScript := preload("res://logic/chart_generator.gd")
const CUSTOM_DIR := "user://custom_songs"
const VALID_ACTIONS := ["step_1", "step_2", "step_3", "step_4",
	"hand_lu", "hand_ld", "hand_ru", "hand_rd"]


## 扫描歌曲包，返回与 RhythmData.songs() 同构的条目数组（多 custom/audio_path/chart 字段）。
static func scan() -> Array:
	var out: Array = []
	var dir := DirAccess.open(CUSTOM_DIR)
	if dir == null:
		return out
	var names := dir.get_directories()
	names.sort()
	for name in names:
		var entry := _load_entry(CUSTOM_DIR + "/" + name)
		if not entry.is_empty():
			out.append(entry)
	return out


static func _load_entry(pack_dir: String) -> Dictionary:
	var chart_path := pack_dir + "/chart.json"
	if not FileAccess.file_exists(chart_path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(chart_path))
	if not (parsed is Dictionary):
		return {}
	var chart: Dictionary = parsed
	var audio_file := String(chart.get("audio_file", ""))
	var audio_path := pack_dir + "/" + audio_file
	if audio_file == "" or not FileAccess.file_exists(audio_path):
		return {}
	if not (chart.get("charts") is Dictionary):
		return {}
	var bpm := float(chart.get("bpm", 100.0))
	var slug := pack_dir.get_file()
	return {"id": "custom:" + slug,
		"title": String(chart.get("title", slug)),
		"style": "自选歌曲 · 约%d BPM" % int(round(bpm)),
		"peak": int(round(bpm)), "custom": true,
		"audio_path": audio_path, "chart": chart}


## 把歌曲包谱面转成与 ChartGenerator.generate() 同构的运行时谱面。
static func build_chart(entry: Dictionary, diff_id: String) -> Dictionary:
	var chart: Dictionary = entry.get("chart", {})
	var bpm := clampf(float(chart.get("bpm", 100.0)), 40.0, 220.0)
	var duration := float(chart.get("duration", 0.0))
	var beats: Array = []
	for b in chart.get("beats", []):
		beats.append(float(b))
	if beats.is_empty():  # 无拍点表时按 BPM 生成网格兜底
		var t := 0.0
		while t < duration:
			beats.append(t)
			t += 60.0 / bpm
	var notes: Array = []
	var raw: Array = (chart.get("charts", {}) as Dictionary).get(diff_id, [])
	for n in raw:
		if not (n is Dictionary):
			continue
		var action := String(n.get("action", ""))
		var time := float(n.get("time", -1.0))
		if action in VALID_ACTIONS and time >= 0.0 and time < duration:
			notes.append({"action": action, "time": time, "bpm": int(round(bpm)),
				"section": 0, "judged": ""})
	notes.sort_custom(func(a, b): return float(a["time"]) < float(b["time"]))
	var sections := [{"name": "自选歌曲", "kind": "chorus", "bpm": int(round(bpm)),
		"beats": beats.size(), "spb": 60.0 / bpm, "start": 0.0}]
	return {"sections": sections, "beat_times": beats, "notes": notes,
		"song_dur": duration, "validation": ChartGeneratorScript.validate(notes)}


## 按扩展名从文件系统加载音频流（user:// 或绝对路径均可）。
static func load_audio_stream(path: String) -> AudioStream:
	var global := ProjectSettings.globalize_path(path)
	match path.get_extension().to_lower():
		"ogg":
			return AudioStreamOggVorbis.load_from_file(global)
		"mp3":  # 4.3 无 load_from_file，手动塞字节
			var mp3 := AudioStreamMP3.new()
			mp3.data = FileAccess.get_file_as_bytes(global)
			return mp3 if mp3.data.size() > 0 else null
		"wav":
			return _load_wav(global)
	return null


## 最小 WAV 解析（PCM 8/16/24/32 与 float32），供未转码的歌曲包兜底。
static func _load_wav(path: String) -> AudioStream:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 44 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF":
		return null
	var channels := 1
	var rate := 44100
	var bits := 16
	var is_float := false
	var data := PackedByteArray()
	var pos := 12
	while pos + 8 <= bytes.size():
		var chunk := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var size := bytes.decode_u32(pos + 4)
		if chunk == "fmt " and pos + 8 + 16 <= bytes.size():
			is_float = bytes.decode_u16(pos + 8) == 3
			channels = bytes.decode_u16(pos + 10)
			rate = bytes.decode_u32(pos + 12)
			bits = bytes.decode_u16(pos + 22)
		elif chunk == "data":
			data = bytes.slice(pos + 8, mini(bytes.size(), pos + 8 + size))
			break
		pos += 8 + size + (size % 2)
	if data.is_empty():
		return null
	var stream := AudioStreamWAV.new()
	stream.mix_rate = rate
	stream.stereo = channels >= 2
	if is_float and bits == 32:  # float32 -> 16bit PCM
		var pcm := PackedByteArray()
		pcm.resize(data.size() / 2)
		for i in range(data.size() / 4):
			var v := clampi(int(data.decode_float(i * 4) * 32767.0), -32768, 32767)
			pcm.encode_s16(i * 2, v)
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.data = pcm
	elif bits == 8:
		stream.format = AudioStreamWAV.FORMAT_8_BITS
		stream.data = data
	elif bits == 16:
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.data = data
	else:
		return null
	return stream


## 导入本地音频：同目录有 chart.json 时直接导入歌曲包；
## 否则尝试调用本机 Python 工具 tools/import_song.py 现场生成（开发环境/已装
## Python+ffmpeg 时可用；导出包内无工具时返回说明，不假装成功）。
## 返回 {ok: bool, id: String, message: String}。
static func import_pack(audio_path: String) -> Dictionary:
	var ext := audio_path.get_extension().to_lower()
	if ext not in ["mp3", "wav", "ogg"]:
		return {"ok": false, "message": "只支持 mp3 / wav / ogg 音频"}
	var title := audio_path.get_file().get_basename()
	var sibling_chart := audio_path.get_base_dir() + "/chart.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CUSTOM_DIR))
	var slug := _slug(title)
	var pack_dir := CUSTOM_DIR + "/" + slug
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(pack_dir))
	if FileAccess.file_exists(sibling_chart):
		var err1 := DirAccess.copy_absolute(audio_path,
			ProjectSettings.globalize_path(pack_dir + "/audio." + ext))
		var err2 := DirAccess.copy_absolute(sibling_chart,
			ProjectSettings.globalize_path(pack_dir + "/chart.json"))
		if err1 != OK or err2 != OK:
			return {"ok": false, "message": "复制歌曲包失败"}
		# chart.json 里的 audio_file 可能与实际扩展名不一致，修正后回写
		var entry := _load_entry(pack_dir)
		if entry.is_empty():
			_fix_audio_file(pack_dir, ext)
			entry = _load_entry(pack_dir)
		if entry.is_empty():
			return {"ok": false, "message": "谱面文件读不出来，请重新生成"}
		return {"ok": true, "id": entry["id"], "message": "导入成功"}
	# 无现成谱面：找 Python 工具现场分析
	var script := _find_import_script()
	if script == "":
		return {"ok": false, "message": "还没生成谱面：请先用 import_song.py 分析这首歌"}
	var output: Array = []
	var code := -1
	for python in ["python3", "python"]:
		code = OS.execute(python, [script, audio_path, "--out-dir",
			ProjectSettings.globalize_path(pack_dir)], output, true)
		if code == 0:
			break
	if code != 0:
		return {"ok": false, "message": "自动分析失败（需要 Python 和 ffmpeg）"}
	var entry2 := _load_entry(pack_dir)
	if entry2.is_empty():
		return {"ok": false, "message": "分析完成但谱面读不出来"}
	return {"ok": true, "id": entry2["id"], "message": "导入成功"}


static func _find_import_script() -> String:
	var candidates := [
		ProjectSettings.globalize_path("res://tools/import_song.py"),
		OS.get_executable_path().get_base_dir() + "/tools/import_song.py",
		OS.get_executable_path().get_base_dir() + "/import_song.py"]
	for c in candidates:
		if FileAccess.file_exists(c):
			return c
	return ""


static func _fix_audio_file(pack_dir: String, ext: String) -> void:
	var chart_path := pack_dir + "/chart.json"
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(chart_path))
	if parsed is Dictionary:
		parsed["audio_file"] = "audio." + ext
		var f := FileAccess.open(chart_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(parsed, "\t"))
			f.close()


static func _slug(title: String) -> String:
	var s := title.strip_edges()
	for bad in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
		s = s.replace(bad, "_")
	return s if s != "" else "custom_song"
