# Change: 建立可靠的摄像头动作输入与游戏接入基础架构

## Why

当前项目的核心体验依赖摄像头识别玩家动作，并将识别结果转化为 Godot 游戏输入。随着动作种类、双人模式和游戏模式增加，如果感知算法、网络通信、游戏判定和 UI 状态彼此耦合，调参、排错和扩展都会变得困难。需要先建立稳定的端到端输入链路，再逐步升级动作识别和体验。

本提案保留现有技术路线：Godot 4.x + GDScript 负责游戏表现与规则，Python 3.11 + OpenCV + MediaPipe 负责摄像头采集和姿态感知，两端通过本机 UDP 通信。它不是一次性重写所有场景或美术资源，而是一份分阶段可交付的 V2 基础能力清单。

**2026-12-31 已按主分支核对并删去已完成项**：协议 v2 信封（`v`/`t`/`seq`/`players[]`、事件 `event_id`/`src_seq`/`t_event`/`player_id`）、`event_id` 去重、时钟偏移与延迟校准、感知进程守护、`PlayerTracker` 生命周期、`PerceptionClient`、`RunSession`/`RhythmSession`/`JudgementSystem`/`MatchController`、摄像头重试与无效帧拒绝、按躯干缩放的归一化特征、连接状态与新鲜度判断均已落地。下面只写**尚未实现**的部分。

## What Changes

- **事件质量**：现有协议 v2 的事件增加 `confidence`（0~1）、`phase`（`started`/`peak`/`completed`）、`quality {visibility, stability}`、`source`（`camera`/`simulator`）；向后兼容，不加 `session_id`/`event_type` 等新信封。
- **动作状态机**：每个动作独立的时序状态机（迟滞、冷却、超时/取消），**保持现有触发时刻与触发次数不变**；`JUMP`/`SQUAT` 先行，其余动作随后迁移；阈值、冷却、滤波参数移到配置文件。
- **感知端质量门控**：接入 MediaPipe 关键点 `visibility`，低可见度不触发；校准采样跳过无效帧；基线扩展肩宽/臂展/膝角基线并给出校准质量分。
- **接收端健壮性**：校验协议主版本 `v`、统计帧序号缺口、补畸形包/未知版本/重启测试。
- **游戏输入收口**：所有玩法经 `InputRouter` 消费动作事件（目前仅跑酷使用），并支持会话状态过滤与可配置的置信度过滤（默认不过滤）。
- **诊断与校准**：camera/pose/tracking/calibration/transport 独立状态；可执行的站位/遮挡提示；校准结果版本化保存与缺失/损坏回退；事件率、序号乱序、跟踪丢失等指标。
- **回放与指标**：脱敏录制格式、固定样本集、离线回放运行器、误触发/漏触发/延迟/丢帧统计、目标机连续运行测试。

**不在本次范围**（后续再做）：双人身份恢复（`REACQUIRING`）、更多动作与游戏模式、美术/角色/场景/UI 组件统一、发布打包。

## Capabilities

### New Capabilities
- `action-event-protocol`: Python 与 Godot 之间的动作事件契约：置信度与阶段、帧序号观测、协议版本兼容。
- `perception-pipeline`: 摄像头到动作事件的感知处理：姿态抽象、时序动作识别、可见度与发布门控、可配置参数。
- `calibration-diagnostics`: 设备/跟踪/校准/传输的独立状态、可执行诊断、校准质量与持久化回退、诊断计数。
- `game-session-input`: Godot 端统一输入入口：`InputRouter` 单一边界、会话状态与置信度过滤。

### Modified Capabilities
（无）

## Impact

- **Python 感知端**：`fitness-platform/perception/mediapipe_source.py`、`simulator.py`、`docs/perception-protocol.md`。
- **Godot 游戏端**：`perception_client.gd`、`core/input_router.gd`、`camera_check.gd`、`basketball.gd`/`fruit_slice.gd`/`rhythm.gd`/`home.gd`/`view/runner_scene.gd` 的动作订阅、校准存储。
- **测试**：`mediapipe_source.py --selftest`、`godot-runner/tools/*_selftest.gd`、回放样本。
- **兼容性**：协议保持 `v: 2`，新字段为增量；既有字段含义与玩法判定不变。
- **关键口径**：`confidence` 越界在感知端钳制（接收端丢弃非有限/类型错误的值并计数）；`phase` 取值 `started`/`peak`/`completed`；动作名沿用仓库现有 `SQUAT/JUMP/RAISE_*/HAND_*/STEP_*/PUNCH/BALANCE/HIGH_KNEE/PAUSE`。
