class_name Palettes
extends RefCounted
## 分模式色板（2026-12-31，OpenSpec improve-game-experience 2.4；RULES §37）。
## 规则：共享中性灰（r=g=b / 白 / 黑 / 透明，色板自检豁免）+ 每个模式一套 ≤16 色。
## 有彩色一律引用本模式色板，不写裸 Color()；新颜色先入该模式色板再用。
## 模式归属：UI（首页/验证页/通用服务/选人菜单）、CHARACTER（角色材质）、
## RUNNER（跑酷，沿用 RunnerData.PALETTE，田园 + 未来主题共用）、
## RHYTHM（律动）、BASKETBALL（篮球）、FRUIT（切水果）、TAICHI（太极，预留）。
## 演示页（*_demo.gd）与遗留 main.gd 另行白名单，不计入收敛范围。

## 通用界面 / 首页 / 验证页 / 选人菜单（16 色）
const UI := {
	"bg": Color(0.949, 0.953, 0.961),
	"ink": Color(0.133, 0.149, 0.169),
	"muted": Color(0.478, 0.51, 0.557),
	"line": Color(0.878, 0.89, 0.902),
	"accent": Color(0.357, 0.486, 0.6),
	"cover_runner": Color(0.42, 0.62, 0.55),
	"cover_rhythm": Color(0.45, 0.47, 0.65),
	"cover_basketball": Color(0.72, 0.5, 0.38),
	"cover_taichi": Color(0.52, 0.6, 0.52),
	"cover_fruit": Color(0.72, 0.32, 0.36),
	"green": Color(0.16, 0.72, 0.38),
	"green_soft": Color(0.45, 0.9, 0.58),
	"orange": Color(0.95, 0.55, 0.18),
	"cyan": Color(0.25, 0.8, 0.9),
	"yellow": Color(0.95, 0.7, 0.15),
	"blue": Color(0.35, 0.62, 0.95),
}

## 角色材质（avatar.gd，12 色）：皮肤/头发/服装/描边等
const CHARACTER := {
	"blue": Color(0.25, 0.45, 0.95),
	"hair_dark": Color(0.30, 0.24, 0.22),
	"navy": Color(0.30, 0.34, 0.48),
	"purple": Color(0.34, 0.27, 0.36),
	"brown": Color(0.34, 0.29, 0.24),
	"gray": Color(0.42, 0.38, 0.35),
	"violet": Color(0.42, 0.40, 0.66),
	"lavender": Color(0.45, 0.42, 0.62),
	"rose": Color(0.80, 0.60, 0.58),
	"skin": Color(0.87, 0.68, 0.66),
	"red": Color(0.98, 0.40, 0.36),
	"shine": Color(1.35, 1.38, 1.5),
}

## 音乐律动（16 色）：午夜蓝底 / 电光青 / 玫粉（左青右粉固定）
const RHYTHM := {
	"void": Color(0.02, 0.02, 0.06),
	"panel": Color(0.10, 0.16, 0.30),
	"cyan": Color(0.143, 0.841, 0.994),
	"cyan_soft": Color(0.365, 0.874, 0.99),
	"blue": Color(0.24, 0.526, 0.945),
	"periwinkle": Color(0.58, 0.64, 0.98),
	"blue_pale": Color(0.749, 0.849, 0.986),
	"purple": Color(0.55, 0.31, 0.981),
	"lavender": Color(0.85, 0.65, 1.0),
	"magenta": Color(0.9, 0.2, 0.95),
	"pink": Color(0.988, 0.397, 0.782),
	"cream": Color(0.997, 0.955, 0.863),
	"peach": Color(0.98, 0.81, 0.65),
	"amber": Color(0.99, 0.718, 0.302),
	"coral": Color(0.95, 0.55, 0.35),
	"green": Color(0.525, 0.925, 0.55),
}

## 篮球运球（16 色）：球场蓝 / 木地板橙 / 奶油白；左手青右手粉
const BASKETBALL := {
	"bg": Color(0.013, 0.022, 0.053),
	"cyan": Color(0.14, 0.857, 1.0),
	"navy": Color(0.18, 0.24, 0.32),
	"steel": Color(0.35, 0.67, 0.86),
	"blue": Color(0.35, 0.75, 1.0),
	"cyan_soft": Color(0.47, 0.9, 1.0),
	"slate_blue": Color(0.525, 0.63, 0.75),
	"pale_cyan": Color(0.62, 0.88, 1.0),
	"pale": Color(0.634, 0.737, 0.846),
	"purple": Color(0.78, 0.55, 1.0),
	"ice": Color(0.848, 0.922, 0.988),
	"gold": Color(0.978, 0.833, 0.484),
	"pink": Color(1.0, 0.317, 0.74),
	"pink_soft": Color(1.0, 0.525, 0.81),
	"orange": Color(1.0, 0.62, 0.278),
	"yellow": Color(1.0, 0.833, 0.317),
}

## 切水果（16 色）：深靛蓝 / 柑橘橙 / 青柠绿 / 冰青刀光
const FRUIT := {
	"bg": Color(0.023, 0.016, 0.043),
	"cyan": Color(0.10, 0.85, 1.0),
	"slate": Color(0.25, 0.25, 0.30),
	"blue": Color(0.35, 0.75, 1.0),
	"periwinkle": Color(0.5, 0.7, 1.0),
	"green": Color(0.55, 0.9, 0.45),
	"green_soft": Color(0.55, 0.95, 0.6),
	"pale": Color(0.637, 0.733, 0.837),
	"ice": Color(0.836, 0.922, 0.992),
	"purple": Color(0.85, 0.45, 1.0),
	"coral": Color(0.95, 0.475, 0.4),
	"gold": Color(0.988, 0.849, 0.5),
	"red": Color(0.992, 0.317, 0.35),
	"magenta": Color(1.0, 0.25, 0.72),
	"orange": Color(1.0, 0.62, 0.25),
	"yellow": Color(1.0, 0.88, 0.3),
}

## 太极八段锦（10 色，入口锁定，预留）：松石绿 / 米白 / 淡金 / 新中式山水
const TAICHI := {
	"turquoise": Color(0.16, 0.85, 0.80),
	"teal_deep": Color(0.10, 0.55, 0.52),
	"water": Color(0.35, 0.72, 0.78),
	"mist": Color(0.93, 0.97, 0.96),
	"sky": Color(0.75, 0.88, 0.92),
	"bamboo": Color(0.45, 0.65, 0.45),
	"stone": Color(0.62, 0.68, 0.66),
	"gold": Color(0.98, 0.85, 0.55),
	"sun": Color(1.0, 0.92, 0.72),
	"ink": Color(0.16, 0.22, 0.22),
}


## 按模式名取色板（"RUNNER" 输出 RunnerData.PALETTE：跑酷唯一色板，田园/未来共用）
static func group(name: String) -> Dictionary:
	match name:
		"UI":
			return UI
		"CHARACTER":
			return CHARACTER
		"RHYTHM":
			return RHYTHM
		"BASKETBALL":
			return BASKETBALL
		"FRUIT":
			return FRUIT
		"TAICHI":
			return TAICHI
		"RUNNER":
			return RunnerData.PALETTE
	return UI
