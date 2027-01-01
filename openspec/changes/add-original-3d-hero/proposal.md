# Proposal

## Why

项目现有角色全部是外部 CC0 资产（`assets/characters/` 的 `KayKit_Rogue.glb`、`KayKit_Knight.glb`、`Casual_Female.gltf`、`Casual_Male.gltf`，以及 VRM / 机器人 / 雪人），头身比、骨骼与动画命名各不相同，只能靠 `data/runner_data.gd` 的 `MODEL_SCALES` / `MODEL_Y_OFFSET` / `MODEL_ANIMS` 等数组逐个适配，辨识度也有限。需要一个原创男孩角色 `DG_HERO_001`，并把「设计 → Blender 建模 → 绑骨 → 动画 → GLB → Godot 接入」沉淀为可复用流程，作为后续女孩角色（`DG_HERO_002`）和多模式换装的样板。

已核对现状（2026-12-31）：

- 运行时角色统一由 `godot-runner/avatar.gd`（`class_name Avatar`）加载：`load_model(path)` 支持 glTF/GLB/VRM，按 `ALIASES` 映射标准骨骼名，材质转卡通、隐藏武器；`native_player` + `play_native()/advance_native()` 播放模型自带 `AnimationPlayer` 剪辑（`MODEL_NATIVE = true` 的角色）；`load_clips("res://assets/anim_clips.json")`（run/jog/jump/crouch/punch/idle 6 个 mocap 片段）与 `set_pose()/set_bone_direction()` 供感知骨骼镜像驱动。
- 使用点：`view/runner_scene.gd` 的 `sel_idx` 选人 + `avatar.load_model(RunnerData.MODEL_PATHS[sel_idx])` + 各模型的缩放/偏移/描边/动画映射（`RunnerData.MODEL_*`）；`rhythm.gd` 领舞写死 `KayKit_Rogue.glb`；`camera_check.gd` 用 `RunnerData.MODEL_PATHS[0]`。
- 仓库里没有任何 `.blend` 源文件；本机 Blender 未安装（dsh-blender 插件已装，`blender_status` 报 `spawn blender ENOENT`）——制作阶段需先安装 Blender。
- 动作事件名（协议 v2，已在 `fitness-platform/perception/mediapipe_source.py`）：`SQUAT`、`JUMP`、`RAISE_LEFT/RIGHT`、`HAND_*_UP/DOWN`、`STEP_1..4`、`PUNCH`、`BALANCE`、`HIGH_KNEE`、`PAUSE`。

**美术方向参考**：用户提供的《dongzuogame 最新版本游戏美术风格专业建议》（2027-01-01）——`DG_HERO_001` 定为「明亮卡通运动世界」的统一主角：3–3.5 头身、统一 Toon Shader 与受控描边、鞋底接地、动作动画有预备/峰值/回收三个节奏阶段；不同模式允许换服装但不换骨架；实时骨骼镜像反馈可开关（正式玩家视图与调试视图分离）。详见 design.md §D1。

## What Changes

- 制作首个原创男孩角色 **`DG_HERO_001`**（约 3.2 头身、蓝白运动服、深棕短发、运动鞋）：Blender 建模 → 拓扑/UV → 卡通材质 → Humanoid 骨骼绑定 → 14 个动画 → GLB 导出。
- 建立 `hero-animation`：标准动画集 `idle`、`run`、`jump`、`crouch`、`dodge_left`、`dodge_right`、`punch`、`reach_left`、`reach_right`、`balance`、`high_knees`、`land`、`victory`、`fail`；`run` 用 in-place。
- 建立 `hero-asset-pipeline`：Blender 源文件、GLB 导出规范、导入前检查清单（面数 8000–15000 tris、材质 4–6、贴图目标 2048、骨骼/权重/动画/导入结果）。
- 接入 `hero-character`：在 `data/runner_data.gd` 登记新角色（模型路径、缩放、脚底偏移、描边、原生动画映射 `idle/run/jump/punch/star/squat`），`view/runner_scene.gd` 选人可选到 `DG_HERO_001`；旧角色全部保留；`load_model()` 失败时回退旧角色并报错。
- 动画只做视觉表现：实际位移、速度、碰撞、判定仍由现有 `RunSession` / `JudgementSystem` / `runner3d.gd` / `runner_scene.gd` 控制；**不修改**动作识别算法与阈值、跑道速度、碰撞规则、胜负判定。

**不在本次范围**：女孩 `DG_HERO_002`、多角色批量生产、律动领舞角色替换、实时骨骼驱动新角色（沿用现有 `set_pose` 镜像机制）、UI 改版、发布打包。

## Capabilities

### New Capabilities

- `hero-character`: 原创 3D 角色资产的加载、可替换性、回退与玩法不变性。
- `hero-animation`: 标准动画集、动画状态切换与「动画不参与判定」的表现边界。
- `hero-asset-pipeline`: Blender 源文件 → GLB → Godot 的生产与校验流程。

### Modified Capabilities

（无）

## Impact

- `godot-runner/assets/characters/`：新增 `DG_HERO_001` GLB 与贴图（Blender 源文件放仓库内可维护位置，如 `assets/characters/source/`，不进运行时资源）。
- `godot-runner/data/runner_data.gd`：`MODELS/MODEL_PATHS/MODEL_SCALES/MODEL_OUTLINE/MODEL_HIPS_SCALE/MODEL_NATIVE/MODEL_Y_OFFSET/MODEL_ANKLE_Y/MODEL_ANIMS` 追加一项。
- `godot-runner/view/runner_scene.gd`：选人、加载与失败回退路径。
- `godot-runner/avatar.gd`：如需骨骼别名/回退辅助，只做增量。
- 不改：`fitness-platform/perception/`（识别算法/阈值）、`logic/`（`RunSession`/`JudgementSystem`/`rhythm_judgement`）、`runner3d.gd` 的判定与位移逻辑。
- 新增自检（角色资源加载/回退/动画映射）沿用 `godot-runner/tools/*_selftest.gd` headless 形式。
