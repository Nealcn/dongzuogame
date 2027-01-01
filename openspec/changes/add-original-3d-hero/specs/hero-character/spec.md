# Spec Delta

## Purpose

定义原创 3D 角色资产（`DG_HERO_001`）的加载、可替换性、失败回退，以及接入时不得改变既有玩法判定的约束。

## ADDED Requirements

### Requirement: Original Character Asset
系统 MUST 能加载原创 3D 角色 `DG_HERO_001` 的 GLB 资源，模型、骨骼、材质与贴图 MUST 正确生效，角色朝向与比例 MUST 与现有角色基准一致（现有基准缩放约 1.6m 占屏，见 `data/runner_data.gd` 的 `MODEL_SCALES`）。

#### Scenario: Load original hero
- **WHEN** 游戏加载 `DG_HERO_001` 的 GLB 资源
- **THEN** 角色模型、骨骼、材质与贴图 MUST 正确加载
- **AND** 角色朝向与比例 MUST 与现有角色基准一致

#### Scenario: Missing hero asset
- **WHEN** `DG_HERO_001` 资源文件不存在或无法实例化
- **THEN** 加载函数 MUST 返回失败并记录错误，不得留下半初始化的角色节点

### Requirement: Replaceable Character Visual
角色视觉资源 MUST 与通用游戏逻辑分离。替换成另一个符合规范的 GLB 时，游戏逻辑 MUST 无需修改代码，动画映射 MUST 通过配置表（如 `RunnerData.MODEL_ANIMS`）表达，而不是写死在场景逻辑中。

#### Scenario: Replace character model
- **WHEN** 开发者把当前角色替换为符合规范的另一个 GLB，并在配置表登记
- **THEN** 游戏核心逻辑 MUST 不需要修改代码
- **AND** 角色 MUST 能使用其兼容的动画资源

### Requirement: Character Fallback
当新角色资源加载失败时，系统 MUST 记录错误并回退到可用的旧角色继续运行，MUST NOT 中断游戏主流程。

#### Scenario: New character load failure
- **WHEN** 选中的新角色加载失败
- **THEN** 系统 MUST 记录错误日志
- **AND** 游戏 MUST 回退到旧角色（例如 `RunnerData.MODEL_PATHS[0]`）继续运行

### Requirement: Gameplay Invariance
接入原创角色 MUST NOT 改变动作识别算法与阈值、跑道速度、碰撞规则或胜负判定；动画播放 MUST NOT 决定动作识别是否成功。

#### Scenario: Animation does not judge
- **WHEN** 角色播放任意动画（如 `jump`）
- **THEN** 动作识别与游戏判定 MUST 仍由现有逻辑决定
- **AND** 动画播放本身 MUST NOT 触发判定或加分
