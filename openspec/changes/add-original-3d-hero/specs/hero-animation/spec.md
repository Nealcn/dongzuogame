# Spec Delta

## Purpose

定义 `DG_HERO_001` 的标准动画集、动画状态切换方式，以及「动画只做表现、不决定玩法」的边界。

## ADDED Requirements

### Requirement: Standard Animation Set
`DG_HERO_001` MUST 提供以下动画：`idle`、`run`、`jump`、`crouch`、`dodge_left`、`dodge_right`、`punch`、`reach_left`、`reach_right`、`balance`、`high_knees`、`land`、`victory`、`fail`。其中 `run` MUST 为原地循环（in-place），不得带根位移。

#### Scenario: Play run animation
- **WHEN** 游戏逻辑请求角色进入跑步状态
- **THEN** 动画控制器 MUST 播放 `run`
- **AND** 跑步动画 MUST 以原地循环方式播放

#### Scenario: Required clips present
- **WHEN** 角色 GLB 被导入后检查动画列表
- **THEN** 上列 14 个动画名 MUST 全部存在且时长大于 0

### Requirement: Animation State Transition
动画控制器 MUST 管理动画状态切换（含中断与恢复），过渡 MUST 按配置进行；动作事件到动画的映射 MUST 可配置（如 `RunnerData.MODEL_ANIMS` 风格的映射表），不得把具体动画名写死在场景逻辑中。

#### Scenario: Transition from idle to jump
- **WHEN** 角色从 `idle` 进入跳跃状态
- **THEN** 动画控制器 MUST 播放 `jump`
- **AND** MUST 按配置完成过渡

#### Scenario: Interrupt and resume
- **WHEN** 动画播放中收到另一个动作请求
- **THEN** 动画 MUST 平滑切换到新动作，结束后 MUST 能回到 `idle`/`run`

### Requirement: Animation Does Not Control Gameplay
动画系统 MUST NOT 作为游戏行为判定的依据；实际位移、碰撞、速度与胜负 MUST 由游戏逻辑独立管理。

#### Scenario: Jump animation
- **WHEN** 角色播放 `jump`
- **THEN** 游戏逻辑 MUST 独立管理实际跳跃行为
- **AND** 动画播放 MUST NOT 自动代表跳跃判定成功
