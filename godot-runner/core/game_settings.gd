class_name GameSettings
extends RefCounted
## 设置服务（架构阶段4）：单一来源读写 user://settings.json（经 SaveStore 版本化）。
## 首页/跑酷/律动共用；static 字段跨场景重载保留（主题切换 reload）。

static var music_volume := 80
static var sfx_volume := 90
static var quality := 1
static var auto_quality := true  # 自适应画质：帧率低自动降档（不超 quality 上限）
static var theme_choice := "pastoral"
static var dev_slow := false
static var tutorial_done := false
static var latency_offset_ms := 0  # 延迟校准结果：判定补偿（事件时刻提前此 ms）
static var mirror_upper := 100  # 镜像混合：上身镜像比例 %（0=纯程序动画）
static var mirror_lower := 30   # 镜像混合：下身镜像比例 %（下身深度不准，默认低）
static var perception_autostart := true  # 游戏自动拉起感知进程（守护）
static var perception_camera := 0       # 摄像头序号
static var gesture_nav := true          # 手势导航（首页/选人/选歌举手操作）
static var skeleton_feedback := false   # 骨骼反馈：正式视图画实时骨骼线（默认关；验证页/演示页调试不受影响）
static var settings_reopen := false
static var game_choice := "runner"
static var _loaded := false

# 存档是外部输入：类型不对（手改/旧版/损坏）一律回退默认，绝不 int(dict) 之类崩溃，
# 也不把字符串 "false" 当 true。
static func _safe_int(v: Variant, fallback: int, lo: int, hi: int) -> int:
	if v is int or v is float:
		var f := float(v)
		if is_finite(f):
			return clampi(int(f), lo, hi)
	return fallback

static func _safe_bool(v: Variant, fallback: bool) -> bool:
	return v if v is bool else fallback

static func load_all() -> void:
	if _loaded:
		return
	_loaded = true
	var d := SaveStore.load_data("user://settings.json", {})
	if d.is_empty():
		return
	music_volume = _safe_int(d.get("music_volume"), music_volume, 0, 100)
	sfx_volume = _safe_int(d.get("sfx_volume"), sfx_volume, 0, 100)
	quality = _safe_int(d.get("quality"), quality, 0, 2)
	auto_quality = _safe_bool(d.get("auto_quality"), true)
	var theme_v: Variant = d.get("theme", theme_choice)
	theme_choice = theme_v if theme_v in ["pastoral", "future"] else "pastoral"
	dev_slow = _safe_bool(d.get("dev_slow"), dev_slow)
	tutorial_done = _safe_bool(d.get("tutorial_done"), false)
	latency_offset_ms = _safe_int(d.get("latency_offset_ms"), 0, -300, 300)
	mirror_upper = _safe_int(d.get("mirror_upper"), 100, 0, 100)
	mirror_lower = _safe_int(d.get("mirror_lower"), 30, 0, 100)
	perception_autostart = _safe_bool(d.get("perception_autostart"), true)
	perception_camera = _safe_int(d.get("perception_camera"), 0, 0, 9)
	gesture_nav = _safe_bool(d.get("gesture_nav"), true)
	skeleton_feedback = _safe_bool(d.get("skeleton_feedback"), skeleton_feedback)

static func save_all() -> void:
	SaveStore.save_data("user://settings.json", {
		"music_volume": music_volume, "sfx_volume": sfx_volume,
		"quality": quality, "auto_quality": auto_quality,
		"theme": theme_choice,
		"dev_slow": dev_slow, "tutorial_done": tutorial_done,
		"latency_offset_ms": latency_offset_ms,
		"mirror_upper": mirror_upper, "mirror_lower": mirror_lower,
		"perception_autostart": perception_autostart,
		"perception_camera": perception_camera, "gesture_nav": gesture_nav,
		"skeleton_feedback": skeleton_feedback})
