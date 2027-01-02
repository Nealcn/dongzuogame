# DG_HERO_001 角色设定（v2，按用户参考图）

> 参考：用户提供的 3D 卡通男孩图（蓝连帽外套 + 白 T 恤 + 蓝运动裤 + 白蓝红球鞋 + 棕色蓬松短发 + 大蓝眼 + 圆脸、约 3 头身）。
> 对应 OpenSpec change：`add-original-3d-hero`

## 1. 定位

- 代号：`DG_HERO_001`
- 定位：活泼、运动、健康、亲和力强的 Q 版卡通 3D 男孩，作为跑酷 / 律动 / 篮球 / 太极的统一主角样板。
- 风格：3D 卡通（皮克斯/手游可爱风）；头大圆润、脸颊饱满、大蓝眼、微笑；约 **3 头身**（头高约占全身 1/3）。
- 首版只做男孩，后续 `DG_HERO_002` 女孩沿用同一骨架与动画命名。

## 2. 外形规格

| 部位 | 设定 |
|---|---|
| 头 | 圆润略宽的大头；脸颊饱满；肤色浅暖 |
| 头发 | 中棕（#5B3B24）蓬松短发：顶部向上翘的发束 + 前额斜刘海（向画面一侧扫） |
| 眼睛 | 大蓝眼：白色眼白 + 蓝色虹膜 + 深色瞳孔 + 白色高光；深棕上眼线/睫毛；棕色眉毛 |
| 面部 | 小鼻、张嘴微笑（露上排白牙）；耳朵小 |
| 上衣 | 蓝色连帽外套（#2F7FD6）敞开，内搭白色 T 恤（#F7F8FB），胸前圆形 Logo（蓝白）+ 小盾形徽章（橙）；衣襟橙色拉链/抽绳白；袖口蓝色罗纹；背后连帽 |
| 下装 | 蓝色运动长裤（同 #2F7FD6），裤侧白色细条，裤脚蓝色收口 |
| 鞋 | 白色鞋面 + 蓝色包边 + 红橙色鞋侧与鞋底细节，白色鞋带 |
| 手 | 肤色手掌 + 简化手指（小圆球） |
| 身型 | 头大身小、四肢圆润短壮 |

配色（6 个材质）：

| 材质 | 颜色 | 用途 |
|---|---|---|
| MAT_Skin | #F7CDB0 | 脸、颈、手、手指 |
| MAT_Hair | #5B3B24 | 头发、眉毛、眼线/瞳孔、嘴内 |
| MAT_White | #F7F8FB | T 恤、鞋面、鞋带/鞋底、裤侧条、Logo 底 |
| MAT_Blue | #2F7FD6 | 连帽外套、运动裤、鞋蓝边、虹膜、Logo 蓝 |
| MAT_Navy | #1F3F6B | 鞋深蓝细节、裤脚收口 |
| MAT_Orange | #F29A2E | 拉链/徽章/鞋红橙点缀/Logo 橙点 |

## 3. 尺寸与预算（Blender 单位 = 米，Z 向上）

- 总身高：**约 1.62 m**（含头发）；头高 ≈ 0.54（约 3 头身）；肩高 ≈ 1.0；髋高 ≈ 0.58。
- 三角面：目标 **8,000–15,000**（全部部件合计）。
- 材质：6 个（上表）。
- 原点：双脚落在地面 Z=0；角色正面朝 **-Y**（Blender 前视）。
- 动画：14 个 clip，30 fps，见 §5。

## 4. 骨架（Armature `ARM_DG_HERO_001`）

Humanoid 标准名（与 `godot-runner/avatar.gd` 的 `ALIASES` 对应）：

`hips` → `spine` → `chest` → `neck` → `head`
`chest` → `leftShoulder` → `leftUpperArm` → `leftLowerArm` → `leftHand`
`chest` → `rightShoulder` → `rightUpperArm` → `rightLowerArm` → `rightHand`
`hips` → `leftUpperLeg` → `leftLowerLeg` → `leftFoot` → `leftToes`
`hips` → `rightUpperLeg` → `rightLowerLeg` → `rightFoot` → `rightToes`

绑定：刚性分件权重（每个部件绑定到对应骨骼，关节用重叠球体遮盖），避免蒙皮拉伸。

## 5. 动画清单（14 个，30 fps）

| 动画 | 帧数 | 循环 | 内容 |
|---|---|---|---|
| idle | 60 | 是 | 站立呼吸，双臂自然下垂微摆 |
| run | 20 | 是 | 原地跑（in-place），对侧手脚摆动、躯干前倾 |
| jump | 24 | 否 | 屈膝预备 → 起跳伸臂 → 空中收腿 |
| crouch | 24 | 否 | 下蹲，双臂前收 |
| dodge_left | 18 | 否 | 向左侧闪避 |
| dodge_right | 18 | 否 | 向右侧闪避 |
| punch | 16 | 否 | 右手直拳 |
| reach_left | 24 | 否 | 左手向上够取 |
| reach_right | 24 | 否 | 右手向上够取 |
| balance | 40 | 是 | 单脚平衡、双臂展开 |
| high_knees | 30 | 是 | 原地高抬腿 |
| land | 16 | 否 | 落地缓冲 |
| victory | 40 | 否 | 欢呼举臂 |
| fail | 30 | 否 | 低头沮丧 |

跑酷 `MODEL_ANIMS` 6 个键映射：`idle→idle`、`run→run`、`jump→jump`、`punch→punch`、`star→reach_right`、`squat→crouch`。

## 6. 预览

- Blender QA 渲染（v3，760×760，3/4 视角）：见同目录 `DG_HERO_001_concept_v3.png`（12548 三角面）。
- v1 平面三视图 `DG_HERO_001_turnaround.png` 已作废（被用户否决），仅保留留档；正式三视图待 Blender 渲染后替换。

## 7. 评审

- 造型/配色按用户参考图 v2；细化程度取决于 Blender 程序化建模质量，目标为「同造型同配色的可爱 Q 版」，不追求与参考渲染 1:1。
