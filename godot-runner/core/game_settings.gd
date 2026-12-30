class_name GameSettings
extends RefCounted
## 设置服务（架构阶段4）：单一来源读写 user://settings.json（经 SaveStore 版本化）。
## 首页/跑酷/律动共用；static 字段跨场景重载保留（主题切换 reload）。

static var music_volume := 80
static var sfx_volume := 90
static var quality := 1
static var theme_choice := "pastoral"
static var dev_slow := false
static var tutorial_done := false
static var settings_reopen := false
static var game_choice := "runner"
static var _loaded := false

static func load_all() -> void:
	if _loaded:
		return
	_loaded = true
	var d := SaveStore.load_data("user://settings.json", {})
	if d.is_empty():
		return
	music_volume = clampi(int(d.get("music_volume", music_volume)), 0, 100)
	sfx_volume = clampi(int(d.get("sfx_volume", sfx_volume)), 0, 100)
	quality = clampi(int(d.get("quality", quality)), 0, 2)
	theme_choice = str(d.get("theme", theme_choice))
	dev_slow = bool(d.get("dev_slow", dev_slow))
	tutorial_done = bool(d.get("tutorial_done", false))

static func save_all() -> void:
	SaveStore.save_data("user://settings.json", {
		"music_volume": music_volume, "sfx_volume": sfx_volume,
		"quality": quality, "theme": theme_choice,
		"dev_slow": dev_slow, "tutorial_done": tutorial_done})
