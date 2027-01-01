# Design

## Context

见 proposal.md - Why 的现状。与实现直接相关的现状（2026-12-31 已核对）：

- `godot-runner/avatar.gd`（`class_name Avatar`，Node3D）：
  - `load_model(path)` 清旧模型 → 优先 `load(path).instantiate()`，否则 `GLTFDocument` 运行时加载（VRM 即 glTF）；`_find_anim_player()` 得到 `native_player`，`_find_skeleton()` 得到 `Skeleton3D`，按 `ALIASES` 映射标准骨骼名（hips/spine/chest/neck/head/leftUpperArm/...）。
  - `play_native(name, blend)` / `seek_native(t)` / `advance_native(delta)` 驱动模型自带 `AnimationPlayer`（`MODEL_NATIVE = true` 的角色；`runner3d.gd` 用 `_native_anim("idle"/"run"/"jump"/"punch"/"star"/"squat")` 取剪辑）。
  - `load_clips("res://assets/anim_clips.json")` 加载 6 个 mocap 片段（run/jog/jump/crouch/punch/idle），`overlay_euler()` 可叠加程序姿态；`set_pose()/set_bone_direction()/set_arm_directions()` 供感知镜像驱动。
- `godot-runner/data/runner_data.gd` 是角色单一来源：`MODELS`/`MODEL_PATHS`/`MODEL_NOTES`/`MODEL_SCALES`/`MODEL_OUTLINE`/`MODEL_HIPS_SCALE`/`MODEL_NATIVE`/`MODEL_Y_OFFSET`/`MODEL_ANKLE_Y`/`MODEL_ANIMS`（每角色一项并行数组）。
- `godot-runner/view/runner_scene.gd`：`sel_idx`（选人下标；`--model=` 可指定）→ `avatar.load_model(MODEL_PATHS[sel_idx])` → `avatar.scale`、`avatar.position.y`、`avatar.outline_width` 等；`runner3d.gd` 用 `MODEL_NATIVE[sel_idx]` 分支与 `_update_native_avatar()` 播放原生剪辑。`rhythm.gd` 领舞写死 `KayKit_Rogue.glb`；`camera_check.gd` 用 `MODEL_PATHS[0]`。
- `assets/anim_clips.json` 只有 6 个片段；仓库无 `.blend` 文件；本机 Blender 未安装（`blender_status` 报 `spawn blender ENOENT`；dsh-blender 插件已装，可在安装 Blender 后用于建模/渲染/导出与校验）。
- 感知动作事件：`SQUAT/JUMP/RAISE_LEFT|RIGHT/HAND_*_UP|DOWN/STEP_1..4/PUNCH/BALANCE/HIGH_KNEE/PAUSE`（带 `confidence/phase/quality/source`）。

## Goals / Non-Goals

**Goals:**
- 产出可用的 `DG_HERO_001` GLB（建模+骨骼+14 动画）与可编辑 Blender 源文件。
- 新角色按现有 `RunnerData` + `avatar.gd` 机制接入，跑酷选人可选，旧角色保留，加载失败可回退。
- 动画只做表现：不触碰动作识别/阈值/速度/碰撞/胜负判定。

**Non-Goals:**
- 女孩 `DG_HERO_002`、批量多角色生产；
- 替换律动领舞角色（`rhythm.gd` 仍用 KayKit_Rogue，本次不改）；
- 实时骨骼驱动新角色（复用现有 `set_pose` 镜像，不新增驱动方式）；
- 修改 UI、美术主题、发布打包；
- 改动 `fitness-platform/` 感知算法。

## Decisions

### D1 角色设定（沿用上游设计 + 美术方向）
`DG_HERO_001`：男孩，约 3.2 头身，健康轻运动体型，头部略大圆润，深棕蓬松短发，蓝白运动服、深蓝短裤、蓝白运动鞋、少量橙色运动元素；卡通风格，轮廓清晰。首版预算：单角色；8000–15000 三角面；贴图目标 2048；材质 4–6；Humanoid 骨架；GLB。

美术方向（《dongzuogame 最新版本游戏美术风格专业建议》，2027-01-01）：定位为「明亮卡通运动世界」的统一主角——3–3.5 头身、统一 Toon Shader 与受控描边（不用纯黑）、鞋底接地/手脚不穿模；动作动画具备预备/峰值/回收三阶段；不同模式允许换服装、不换骨架；实时骨骼镜像反馈可开关（正式玩家视图与调试视图分离）；低端设备优先（共享材质、Fewer 透明叠层）。该方向只约束外观与表现，不改变判定。

### D2 Blender 生产流程与前置条件
流程：三视图设计 → 基础建模（头/躯干/四肢/手/鞋/服装/头发）→ 关节处拓扑 + UV → 卡通材质 → Humanoid 骨架（躯干/头/左右臂/手/左右腿/脚，满足跑跳蹲与平衡动作）→ 14 动画 → GLB 导出。
- 本机未安装 Blender：实施前需安装（或配置 `dsh-blender` 的 `blenderExecutable`）；dsh-blender 插件可承担建模/预览/导出/校验辅助。
- 源文件约定放 `godot-runner/assets/characters/source/DG_HERO_001.blend`（不进运行时资源；`.blend` 过大时可按需不入库并记录获取方式，但 MUST 保留可编辑源）。**注意**：仓库目前没有源文件目录，这是新增约定。

### D3 GLB 导出规范
- 单一 GLB：`godot-runner/assets/characters/DG_HERO_001.glb`；贴图若外置放同目录并在 `runner_data` 里登记（或内嵌 GLB，按体积定）。
- 原点在脚下、朝向与现有 KayKit 角色约定一致（`runner_scene` 里对 `avatar.rotation_degrees.y = 180` 的朝向约定）；缩放由 `MODEL_SCALES` 统一到约 1.6m 占屏（现有基准）。
- 动画名必须与 D4 的 14 个标准名一致；`run` in-place；循环标记：`idle/run` 循环，其余按单次。
- 材质：卡通/Toon 风格，颜色干净，避免过复杂高光；4–6 个材质。
- 导出前检查：比例、原点、朝向、骨骼层级、动画名/时长/循环、材质、贴图。

### D4 动画清单与动作映射

`DG_HERO_001` 动画（GLB 内 `AnimationPlayer` 的 clip 名）：
`idle`、`run`、`jump`、`crouch`、`dodge_left`、`dodge_right`、`punch`、`reach_left`、`reach_right`、`balance`、`high_knees`、`land`、`victory`、`fail`。

跑酷现有 `MODEL_ANIMS` 只用 6 个键（`idle/run/jump/punch/star/squat`，见 `runner3d.gd:_native_anim`），`DG_HERO_001` 的映射：
`idle→idle`、`run→run`、`jump→jump`、`punch→punch`、`star→reach_right`（摘星=右手够取）、`squat→crouch`。
其余动画（land/dodge_left/dodge_right/reach_left/balance/high_knees/victory/fail）预留给动作事件与后续模式：
`JUMP→jump`、`SQUAT→crouch`、`RAISE_LEFT/HAND_LEFT_UP→reach_left`、`RAISE_RIGHT/HAND_RIGHT_UP→reach_right`、`PUNCH→punch`、`BALANCE→balance`、`HIGH_KNEE→high_knees`、`STEP_*→run/idle`（沿用现有表现），`PAUSE` 不映射动画。
本 change 只要求 `idle/run/jump/punch/star/squat` 六个键在跑酷中生效；其余动画随 GLB 交付并可在验证时预览。

### D5 Godot 接入：沿用现有 `RunnerData` + `Avatar`，不改动逻辑层
- 在 `runner_data.gd` 各并行数组追加一项 `DG_HERO_001`：`MODELS` 加显示名；`MODEL_PATHS` 加 `res://assets/characters/DG_HERO_001.glb`；`MODEL_SCALES` 按模型实际高度定（基准约 1.6m 占屏）；`MODEL_OUTLINE`/`MODEL_HIPS_SCALE`/`MODEL_Y_OFFSET`/`MODEL_ANKLE_Y` 按实测填；`MODEL_NATIVE = true`；`MODEL_ANIMS` 按 D4 填 6 键；`MODEL_NOTES` 写「原创 · DG_HERO_001」。
- 运行路径不变：`view/runner_scene.gd` 的 `sel_idx` 选人 → `avatar.load_model(MODEL_PATHS[sel_idx])` → `runner3d.gd` 的 `MODEL_NATIVE[sel_idx]` 分支 → `avatar.play_native(_native_anim(key))`。**不新增** `DGHero*` 类或场景，避免与现有 `Avatar` 重复（上游 design 的 `DGHeroVisual/AnimationController/MotionAdapter` 对应现有 `Avatar` + `runner3d` 的原生动画分支 + `RunnerData.MODEL_ANIMS`，不强行新增脚本）。
- 律动领舞（`rhythm.gd` 写死 `KayKit_Rogue.glb`）与 `camera_check.gd`（`MODEL_PATHS[0]`）本次不动；它们是后续「多模式换角色」的接入点。

### D6 回退与错误处理
`Avatar.load_model(path)` 现在失败时 `push_error` 并返回 `false`（调用方未处理）。在 `runner_scene.gd` 加载 `MODEL_PATHS[sel_idx]` 后检查返回值：失败则记录错误并回退到 `MODEL_PATHS[0]`，同时把 `sel_idx` 置 0、沿用回退角色的缩放/偏移/描边；回退后游戏可继续。若回退也失败，保持现有行为（不新增崩溃路径）。
- 换人（`sel_idx` 变化）时旧模型已在 `load_model()` 内释放，回退后不得留下旧节点（沿用现有清理逻辑）。

### D7 行为不变的保证
- 不触碰 `fitness-platform/perception/`、`logic/run_session.gd`、`logic/judgement_system.gd`、`runner3d.gd` 的判定与位移、`view/runner_scene.gd` 的判定逻辑；只加角色登记/加载/回退/动画映射。
- 现有 selftest 作为回归网：`tools/rules_selftest.gd`、`tools/arch_selftest.gd`、`tools/palette_selftest.gd`、`tools/perception_selftest.gd` 等保持通过；新增 `tools/hero_asset_selftest.gd`（`DG_HERO_001.glb` 可加载、清单含 14 动画、加载失败回退逻辑可用）。

## Risks / Trade-offs

- [本机无 Blender] → 实施第一步先安装 Blender 或配置 `dsh-blender` 的 `blenderExecutable`；安装前阻塞建模任务。
- [Blender 资产质量不可控（AI/手工建模）] → 按 §1.2/§1.6 的预算与校验清单验收；先做 mini 验证（头/躯干基础网格 + 骨架 + run 循环）再投产全部动画。
- [新增角色会影响现有选人/加载逻辑] → 只追加数组项 + 失败回退；自检 + 手动开启跑酷选人验证。
- [动画与逻辑混淆] → 明确「动画只做表现」；不修改判定。
- [文件体积/性能] → 面数 8k–15k、贴图 2048、材质 4–6；单角色 GLB 应接近现有 KayKit（约 3.6MB）量级；超预算时降贴图/面数。
- [旧模型回退后下拉数组不同步] → 回退时同时重置 `sel_idx` 并重新应用缩放/偏移。
- [GLB 导出坐标/朝向与现有基准不一致] → 导出检查步骤 + 验证页/跑酷中目视核对；必要时在 `MODEL_SCALES`/`MODEL_Y_OFFSET` 调整。

## Migration Plan

- 纯增量：新增资产文件 + `RunnerData` 追加一项 + 加载失败回退；不改数据格式、存档与判定。
- 上线前：`godot --headless --path . --import` 导入新 GLB；跑 `tools/arch_selftest.gd` 等；重启游戏、在跑酷选人里选中 `DG_HERO_001` 验证。
- 回滚：移除 `RunnerData` 的 `DG_HERO_001` 项与资产文件即可；其余代码不依赖它。

## Open Questions

- Blender 安装/CG 工具链确认（本机是否由用户安装 Blender，或改用 dsh-blender 辅助流程）。
- `DG_HERO_001` 的贴图/材质是内嵌 GLB 还是外置 PNG（取决于体积与工作流）；先按内嵌或外置二选一，在导出时决定。
