# perception-pipeline Specification

## Purpose

规范从摄像头采集到动作识别事件发布的处理链路，确保模块边界、数据有效性和动作时序判定一致。

## ADDED Requirements

### Requirement: Pose abstraction
姿态估计模块 MUST 将 MediaPipe 输出转换为项目内部标准 landmark 结构，下游模块不得依赖 MediaPipe 原始对象。

#### Scenario: Landmark missing
- **WHEN** 关键点缺失或 visibility 低于配置门槛
- **THEN** 对应特征标记为无效
- **AND** 不得将缺失坐标替换为有效的零坐标参与动作计算

### Requirement: Temporal action recognition
动作识别 MUST 使用带有候选、触发和冷却等阶段的时序逻辑（含进入/退出迟滞与超时/取消），且阈值、冷却与滤波参数可配置。迁移到状态机 MUST NOT 改变既有动作的触发时刻与触发次数。

#### Scenario: Noisy threshold crossing
- **WHEN** 特征短暂越过动作阈值但未满足持续时间/稳定性条件
- **THEN** 不得触发动作事件

#### Scenario: Trigger parity after migration
- **WHEN** 用同一份合成输入序列分别跑迁移前与迁移后的检测器
- **THEN** 动作事件的动作名、触发时刻与数量一致

### Requirement: Action event publication
只有通过关键点有效性、动作状态机和置信度策略的动作 MUST 被发布为标准动作事件，其余 MUST NOT 发布。

#### Scenario: Tracking lost during candidate
- **WHEN** 玩家在动作候选阶段丢失跟踪
- **THEN** 当前候选动作被取消或按明确策略重置
- **AND** 不发布不完整动作
