# action-event-protocol Specification

## Purpose

定义 Python 感知进程与 Godot 游戏进程之间稳定、可演进且可诊断的动作事件契约。

## ADDED Requirements

### Requirement: Action confidence and semantics
动作事件 MUST 携带 0~1 的有限 `confidence` 与 `phase`（`started`/`peak`/`completed`）。感知端 MUST 输出合法值；接收端 MUST 将有限的越界值钳制到 0~1，并丢弃非有限或类型错误的值且计入诊断。

#### Scenario: 非法的 confidence 被拒绝
- **WHEN** 接收端收到 NaN、Infinity 或非数值类型的 confidence
- **THEN** 该事件不进入游戏判定
- **AND** 协议错误计数递增便于诊断

#### Scenario: 越界的 confidence 被钳制
- **WHEN** 接收端收到 -0.5 或 1.5 的 confidence
- **THEN** 事件照常派发，confidence 被钳制为 0 或 1

### Requirement: Sequence observability
接收端 MUST 使用帧序号识别重复、乱序或序号跳跃，并将异常暴露给诊断信息。

#### Scenario: Sequence gap
- **WHEN** 接收端观察到帧序号出现跳跃或回退
- **THEN** 接收端记录缺口/乱序指标
- **AND** 不得凭空补造缺失动作事件

### Requirement: Protocol compatibility
接收端 MUST 显式处理未知主版本，不得将未知版本按当前版本静默解析。

#### Scenario: Unknown protocol version
- **WHEN** Godot 收到 `v` 不是已知版本（当前为 2）的帧
- **THEN** 该帧的事件不进入游戏判定
- **AND** 诊断状态显示协议不兼容
