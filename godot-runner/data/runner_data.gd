class_name RunnerData
extends RefCounted
## 跑酷数据资源（架构阶段4）：角色/障碍/道具/教学数据单一来源。
## 新增角色/障碍只改这里（+障碍建模函数），不改主循环。

# 角色组（2026-12-29 v21）：KayKit 为默认主角组（与低多边形背景同风格），
# Quaternius 现代装补充，VRM/机器人/雪人保留可选
const MODELS := ["游侠", "骑士", "休闲女孩", "休闲男孩", "活力少女", "Fumiriya", "机器人", "雪人", "Q版少女"]
const MODEL_PATHS := ["res://assets/characters/KayKit_Rogue.glb",
	"res://assets/characters/KayKit_Knight.glb",
	"res://assets/characters/Casual_Female.gltf",
	"res://assets/characters/Casual_Male.gltf",
	"res://assets/AvatarSample_A.vrm", "res://assets/Fumiriya.vrm",
	"res://assets/Robot.glb", "res://assets/Yeti.gltf", "res://assets/AvatarSample_A.vrm"]
const MODEL_NOTES := ["CC0 · KayKit", "CC0 · KayKit", "CC0 · Quaternius", "CC0 · Quaternius",
	"", "CC0 · VRoid Project", "CC0 · Quaternius", "CC0 · Quaternius", "比例演示"]
# 模型原生身高不一（KayKit/Quaternius 约3.3m/机器人约3m/雪人约2.1m），缩放至约1.6m占屏
const MODEL_SCALES := [Vector3.ONE * 0.62, Vector3.ONE * 0.62,
	Vector3.ONE * 0.505, Vector3.ONE * 0.487,
	Vector3.ONE, Vector3.ONE, Vector3.ONE * 0.42,
	Vector3.ONE * 0.68, Vector3(1.15, 0.95, 1.15)]
# 非 VRM 描边宽度（本地单位；机器人网格厘米级）
const MODEL_OUTLINE := [0.018, 0.018, 0.022, 0.022, 0.0, 0.0, 0.00012, 0.012, 0.0]
const MODEL_HIPS_SCALE := [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.01, 1.0, 1.0]
# 非 VRM 骨骼与动捕片段约定不同，改用模型自带动画 + 程序叠加
const MODEL_NATIVE := [true, true, true, true, false, false, true, true, false]
# native 模型脚底偏移（缩放后米）：KayKit 原点在脚下约0.16m
const MODEL_Y_OFFSET := [0.16, 0.16, 0.01, 0.01, 0.0, 0.0, 0.0, 0.0, 0.0]
# 鞋底贴路面顶（y=0）时最低脚踝骨的世界 y（tools/dev/ground_probe.gd 实测 idle）：
# KayKit 脚踝骨在靴筒高处、Quaternius 脚骨近鞋底，不能共用一个 ankle 常量
const MODEL_ANKLE_Y := [0.250, 0.250, 0.021, 0.021, 0.090, 0.090, 0.010, 0.028, 0.090]
const Q_IDX := 8  # Q版少女下标
# native 动作映射：跑/跳/出拳/摘星用自带 clip，蹲无 clip 的程序叠加（squat=""）
const MODEL_ANIMS := [
	{"idle": "Idle", "run": "Running_A", "jump": "Jump_Full_Short",
		"punch": "Unarmed_Melee_Attack_Punch_A", "star": "Cheer", "squat": ""},
	{"idle": "Idle", "run": "Running_A", "jump": "Jump_Full_Short",
		"punch": "Unarmed_Melee_Attack_Punch_A", "star": "Cheer", "squat": ""},
	{"idle": "Idle", "run": "Run", "jump": "Jump", "punch": "Punch",
		"star": "Victory", "squat": ""},
	{"idle": "Idle", "run": "Run", "jump": "Jump", "punch": "Punch",
		"star": "Victory", "squat": ""},
	{}, {},
	{"idle": "Idle", "run": "Running", "jump": "Jump", "punch": "Punch",
		"star": "Wave", "squat": ""},
	{"idle": "Idle", "run": "Run", "jump": "Jump", "punch": "Punch",
		"star": "Wave", "squat": "Duck"},
	{}]

const SPEED := 8.5
const KINDS := ["mudpit", "bar", "star_left", "brick", "beam", "puddle", "star_right", "mudpit"]
const LABELS := {"mudpit": "跳过泥坑！", "bar": "下蹲！",
	"star_left": "左手摘星！", "star_right": "右手摘星！",
	"brick": "出拳！", "beam": "单脚平衡！", "puddle": "高抬腿过水洼！"}
# 单字徽章（v29 引入，v30 起仅教学模式显示）：正式跑酷去掉跳/蹲/拳等
# 徽章与文字标签提示，靠地面动作色垫 + 障碍形状/颜色区分；教学保留提示
const BADGES := {"mudpit": "跳", "bar": "蹲", "star_left": "左",
	"star_right": "右", "brick": "拳", "beam": "衡", "puddle": "抬"}
# 判定事件名（与 perception 协议对齐）
const EVENTS := {"mudpit": "JUMP", "bar": "SQUAT", "star_left": "RAISE_LEFT",
	"star_right": "RAISE_RIGHT", "brick": "PUNCH", "beam": "BALANCE",
	"puddle": "HIGH_KNEE"}
# 感知事件 -> 判定 kind。感知端斜上伸手只发 HAND_LEFT_UP/HAND_RIGHT_UP
# （不再同时发 RAISE_*，避免律动双触发），跑酷里等同 RAISE_LEFT/RIGHT 抓星。
# 感知事件->kind 映射在 core/input_router.gd（阶段3 单一来源）
# 障碍颜色编码（标签/HUD 同色）：跳=橙 蹲=红 拳=紫 星=金 单脚=青 高抬腿=蓝
# v28 六技调色：拳由橙改紫，与跳的橙拉开（RULES §3/§11 同步）；
# 泥坑必须与浅水洼拉开（RULES §3 硬规则）：田园=暖棕，未来=品红能量坑（见 _kind_color）
# 跑酷色板（16 色内，v28；全站分模式色板见 data/palettes.gd）：跑酷场景/障碍取色以此为准，新增颜色先入板再用
# 架构阶段5：色板集中到 data/ 层（单一来源），表现层只读不改；
# tools/palette_selftest.gd 按文件归属检查「色板外颜色为零」（分模式色板，见 RULES §37）。
const PALETTE := {
	"sky": Color(0.30, 0.60, 0.92), "horizon": Color(0.78, 0.92, 0.98),
	"grass": Color(0.25, 0.59, 0.32), "grass_dark": Color(0.20, 0.53, 0.30),
	"dirt": Color(0.79, 0.61, 0.42), "dirt_dark": Color(0.71, 0.53, 0.36),
	"cream": Color(0.98, 0.94, 0.84), "wood": Color(0.62, 0.44, 0.30),
	"jump_orange": Color(0.95, 0.55, 0.18), "squat_red": Color(0.96, 0.30, 0.32),
	"punch_purple": Color(0.62, 0.36, 0.96), "star_gold": Color(1.0, 0.78, 0.16),
	"balance_teal": Color(0.16, 0.85, 0.80), "knee_blue": Color(0.22, 0.62, 1.0),
	"slate": Color(0.27, 0.32, 0.44), "neon": Color(0.16, 0.72, 1.0)}
# 障碍 kind 取色：全部引用色板，禁止裸写 Color
const KIND_COLORS := {"mudpit": PALETTE["jump_orange"], "bar": PALETTE["squat_red"],
	"star_left": PALETTE["star_gold"], "star_right": PALETTE["star_gold"],
	"brick": PALETTE["punch_purple"], "beam": PALETTE["balance_teal"],
	"puddle": PALETTE["knee_blue"]}
# Kenney 青绿 -> 奶油色系（按材质名校正），也统一从色板取
const KENNEY_RECOLOR := {"leafsGreen": PALETTE["grass"],
	"leafsDark": PALETTE["grass_dark"], "grass": PALETTE["grass"],
	"woodBark": PALETTE["wood"], "woodBarkDark": PALETTE["dirt_dark"],
	"dirt": PALETTE["dirt"]}

const ITEM_NAMES := {"glide": "滑行路", "attack": "加砖墙", "shield": "护盾", "double": "双倍分"}

const TUTORIAL_KINDS := ["mudpit", "bar", "star_left", "star_right", "brick", "beam", "puddle"]
const TUTORIAL_KEYS := {"mudpit": "W", "bar": "S", "star_left": "Q", "star_right": "E",
	"brick": "F", "beam": "R", "puddle": "T"}
const TUTORIAL_TIPS := {"mudpit": "跳起来，越过泥坑", "bar": "蹲下，躲过横杆",
	"star_left": "举起左手，摘下金星", "star_right": "举起右手，摘下金星",
	"brick": "向前出拳，打碎砖墙", "beam": "单脚站稳，保持平衡",
	"puddle": "快速高抬腿，踏过水洼"}
