# calibration-diagnostics Specification

## Purpose

为摄像头动作游戏提供可理解的设备诊断、玩家站位检查和个体校准能力。

## ADDED Requirements

### Requirement: Independent subsystem status
系统 MUST 分别维护 camera、pose、tracking、calibration 和 transport 状态，不得用单一 connected 标志掩盖不同故障。

#### Scenario: Camera works but no player is visible
- **WHEN** 摄像头正常采集但未检测到有效玩家
- **THEN** camera 状态为 ready
- **AND** tracking 状态为 not_tracked

### Requirement: Actionable camera guidance
诊断 UI MUST 将常见问题转化为用户可执行的提示。

#### Scenario: Full body is outside frame
- **WHEN** 姿态关键点显示玩家身体不完整或站位不合适
- **THEN** UI 提示用户调整距离或站位
- **AND** 不只显示无解释的错误图标

### Requirement: Personal calibration
系统 MUST 支持采集中立姿态基线和人体尺度，并保存带版本与质量信息的校准结果（肩宽、左右臂展、膝角基线、校准质量分）。

#### Scenario: Calibration quality insufficient
- **WHEN** 校准样本不足或关键点可见度不达标
- **THEN** 校准不得标记为成功
- **AND** UI 提供重新采样指引

### Requirement: Calibration fallback
当校准数据缺失、损坏或版本不兼容时，系统 MUST 安全回退到默认配置并提示用户重新校准。

#### Scenario: Calibration schema changed
- **WHEN** 加载的校准文件版本不受当前程序支持
- **THEN** 不得直接应用未知字段
- **AND** 使用默认参数并显示 calibration required

### Requirement: Diagnostics counters
系统 MUST 暴露最近事件时间、事件率、序号乱序/缺口、推理耗时、跟踪丢失和通信超时等必要指标，供开发调试使用。

#### Scenario: Stale event stream
- **WHEN** 超过配置的心跳/事件超时阈值未收到有效消息
- **THEN** transport 状态进入 degraded 或 disconnected
- **AND** 游戏端停止将过期姿态视为实时输入
