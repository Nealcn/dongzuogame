# Spec Delta

## Purpose

为感知端动作事件建立可判定的质量契约：每动作状态机、置信度、阶段、可见度/稳定性与来源，并在游戏端兼容解析与展示，使不可靠动作可被识别和过滤。

## ADDED Requirements

### Requirement: 每动作状态机且触发语义不变

感知端 MUST 为每个动作维护独立状态机，具备进入/退出迟滞、冷却与超时/取消；重构后同一输入下事件 MUST 在同一触发点、同一数量产生（不新增重复事件）；无法完成的动作（抬脚未落地、PAUSE 保持被打断）MUST NOT 输出事件。

#### Scenario: 单次下蹲只产生一个事件
- **WHEN** 玩家下蹲并保持在阈值以上若干帧
- **THEN** 只产生一个 SQUAT 事件，重复帧不再触发

#### Scenario: 未完成的动作不输出
- **WHEN** 抬脚后超过最长腾空时间仍未落地，或 PAUSE 保持中途被打断
- **THEN** 不输出 STEP / PAUSE 事件

#### Scenario: 阈值附近抖动
- **WHEN** 特征在进入/退出阈值之间来回抖动
- **THEN** 迟滞阻止反复进入，不重复触发同一动作

### Requirement: 动作事件质量字段

每个动作事件 MUST 携带 `confidence`（0~1）、`phase`（`started` / `peak` / `completed` 之一）、`quality`（含 `visibility` 与 `stability`，0~1）与 `source`（`camera` / `simulator`）；数值越界 MUST 被钳制。新增字段 MUST 为向后兼容的增量（协议 `v` 仍为 2，老字段含义不变）。

#### Scenario: 幅度更大的动作置信度更高
- **WHEN** 同一动作以更大阈值裕度完成（其余条件相同）
- **THEN** 事件的 `confidence` 不小于裕度更小的一次

#### Scenario: 旧消费方兼容
- **WHEN** 只读取 `action`/`amplitude`/`event_id` 的旧消费方收到新事件
- **THEN** 行为与之前一致

### Requirement: 关键点可见度门控

动作触发所依赖的关键关节可见度低于门限（默认 0.5，可配置）时，感知端 MUST NOT 触发该动作事件；校准采样 MUST 跳过可见度不足的帧。

#### Scenario: 关键点被遮挡
- **WHEN** 手腕被遮挡、可见度低于门限，即使高度/位置满足阈值
- **THEN** 不输出该手部动作事件

#### Scenario: 可见度恢复后正常触发
- **WHEN** 可见度恢复且动作条件满足
- **THEN** 事件正常输出，`confidence` 随可见度变化

### Requirement: 校准基线与质量

校准 MUST 记录每位玩家的肩宽、左右臂展、膝角基线与 `calibration_quality`（0~1）；`debug.metrics` MUST 暴露校准质量；校准期 `status` 仍为 `calibrating`，完成后为 `tracking`。

#### Scenario: 校准完成
- **WHEN** 站立校准满 2 秒且有效样本足够
- **THEN** 基线包含上述新增字段，`calib` 达到 1

#### Scenario: 校准质量过低
- **WHEN** 校准期关键点长期不可见导致有效样本不足
- **THEN** 保持 `calibrating`，不产出不可靠基线

### Requirement: 游戏端兼容解析与展示

游戏端 `PerceptionClient` MUST 解析并钳制新增事件字段，字段缺失时 MUST 采用文档规定的默认值且不报错；`action_event` 信号签名 MUST 保持不变；`camera_check` MUST 显示最近事件的置信度与阶段，并显示质量（可见度）。

#### Scenario: 新字段解析
- **WHEN** 收到带 `confidence`/`phase`/`quality` 的事件
- **THEN** 客户端更新最近事件信息，数值被钳制到 0~1

#### Scenario: 旧格式事件兼容
- **WHEN** 旧发送端或模拟器未提供新字段
- **THEN** 使用默认值，事件照常派发，不报错

### Requirement: 可回归的自检

感知端 `--selftest` MUST 覆盖置信度随裕度变化、低可见度不触发、状态机不重复/超时取消；Godot `perception_selftest` MUST 覆盖新字段解析、越界钳制与缺省兼容；既有自检 MUST 保持通过。

#### Scenario: 运行自检
- **WHEN** 执行感知端 `--selftest` 与 Godot 各 `*_selftest.gd`
- **THEN** 全部通过，包含新增用例
