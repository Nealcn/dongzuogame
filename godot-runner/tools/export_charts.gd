extends SceneTree
## 导出全部曲目 x 难度的谱面（时间/动作）→ data/charts_export.json。
## 供 tools/make_rhythm_bgm.py 生成“动作提示音层”：让每个音符在音乐里都有一声对齐的提示，
## 玩家听见“这声”就该做动作。谱面生成是确定性的（同种子同结果），因此导出结果与运行时一致。
##
## 用法：godot --headless --path <项目> --script res://tools/export_charts.gd

func _init() -> void:
	var data = preload("res://data/rhythm_data.gd")
	var gen = preload("res://logic/chart_generator.gd")
	var out := {}
	for song in data.songs():
		var per := {}
		for diff in data.difficulties():
			var chart: Dictionary = gen.generate(song, diff)
			var notes: Array = []
			for n in chart["notes"]:
				notes.append([float(n["time"]), String(n["action"])])
			per[diff["id"]] = notes
		out[song["id"]] = per
	var f := FileAccess.open("res://data/charts_export.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	print("charts exported: songs=%d" % out.size())
	quit()
