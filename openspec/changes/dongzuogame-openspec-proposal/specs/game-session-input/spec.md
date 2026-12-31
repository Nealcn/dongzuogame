# game-session-input Specification

## Purpose

定义 Godot 端接收感知事件、映射游戏输入和执行游戏判定的单一边界。

## ADDED Requirements

### Requirement: Single input gateway
所有来自摄像头的动作事件 MUST 经由 InputRouter 进入游戏会话，游戏场景不得直接读取 UDP socket 或 MediaPipe 数据。

#### Scenario: Action event received during active session
- **WHEN** PerceptionClient 收到并验证有效动作事件
- **THEN** InputRouter 根据玩家映射和会话状态派发标准游戏输入命令

### Requirement: Session-aware input
InputRouter MUST 根据当前会话状态过滤不允许的输入，并支持按置信度过滤（默认不过滤，阈值可配置）。

#### Scenario: Action arrives before gameplay starts
- **WHEN** 动作事件在倒计时或非游戏状态到达
- **THEN** 该事件不得触发正式游戏判定
