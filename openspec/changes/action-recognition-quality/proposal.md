# Proposal

## Why

V2 改进文档的核心结论是「把摄像头感知真正变成可靠的游戏输入系统」，并建议先修链路与边界、再做动作质量（§0.1、§11.1）。对当前仓库（2026-12-31）盘点后：

**已落地（不在本次范围）**：协议 v2（`players[]`、`event_id`、`src_seq`、`t_event`、`player_id`、`status`、`calib`）、时钟偏移估计与延迟校准、音频位置时钟、`event_id` 去重、感知进程守护、双人 `PlayerTracker`（`absent/calibrating/tracking/lost` + `swapped`）、`camera_check` 诊断页、`RunSession`/`RhythmSession`/`JudgementSystem`、`InputRouter`（目前仅跑酷用）、Godot 无头自检。

**尚未落地（本次要补）**：动作判定仍是「单帧阈值 + 边沿触发 + 冷却」（`fitness-platform/perception/mediapipe_source.py` 的 `ActionDetector`），事件只有 `action` 与 `amplitude`——没有置信度、可见度、阶段与质量，无法区分「勉强擦线触发」和「稳稳做成」；没有按动作拆分的状态机；校准只有 2 秒站立基线。用户侧会看到误触发/漏判，但没有任何可过滤或可调的依据。

**为什么现在做**：三款玩法（律动踏点、跑酷动作、篮球运球）都已依赖摄像头计分；V2 P1 的其他工作（校准引导界面、`InputRouter` 收口、回放测试集、置信度过滤）都要以「事件带质量」为前提。

## What Changes

- **感知端动作状态机**（`fitness-platform/perception/mediapipe_source.py`）
  - 新增可复用的每动作状态机：状态/阶段 + 进入/退出迟滞 + 冷却 + 超时/取消（如抬脚未落地、`PAUSE` 保持中断）。
  - **保持现有触发时刻与触发次数不变**（仅重组判定结构），不改变三款玩法的判定；新的保持时长/阈值调优留待真人数据后再定。
  - 事件新增 `phase`（`started` / `peak` / `completed`，按动作在触发时刻的语义取值）。
- **事件质量字段（向后兼容，`v` 仍为 2）**
  - 事件新增 `confidence`（0~1，阈值裕度 × 可见度）、`quality: {visibility, stability}`、`source`（`camera` / `simulator`）；老客户端忽略未知字段；旧发送端缺省时游戏端取安全默认值。
- **关键点可见度接入与门控**
  - 把 MediaPipe 关键点的 `visibility` 接进检测特征；关键关节可见度不足时不触发/不采样进校准；`simulator` 提供合成分值。
- **个人校准基线扩展**
  - 基线补充肩宽、左右臂展、膝角基线、校准质量；按每玩家保留，并在 `debug.metrics` 暴露校准质量。
- **游戏端解析与展示**
  - `godot-runner/perception_client.gd` 解析并钳制新字段（`last_event_confidence`、`last_event_phase`、`last_event_quality`），`action_event` 信号签名保持不变（避免改动各玩法）。
  - `godot-runner/camera_check.gd` 显示最近事件的置信度/阶段/可见度。
- **测试**
  - Python `--selftest` 增加置信度、可见度门控、状态机迟滞/超时用例；`godot-runner/tools/perception_selftest.gd` 增加解析与缺省兼容用例；既有自检全部保持通过。

## Capabilities

### New Capabilities

- `action-quality`: 感知端动作状态机与动作事件质量契约（置信度、阶段、可见度/稳定性、来源、校准质量）。

### Modified Capabilities

（无；现有 spec 未归档，此项为新能力）

## Impact

- `fitness-platform/perception/mediapipe_source.py`（`ActionDetector`、`PlayerTracker`、`run_camera`、`--selftest`）
- `fitness-platform/perception/simulator.py`（事件带 `source: simulator` 与质量字段）
- `godot-runner/perception_client.gd`、`godot-runner/camera_check.gd`、`godot-runner/tools/perception_selftest.gd`
- 不改协议 `v: 2` 的既有字段含义；不改玩法判定、计分与存档。

**明确不在本次范围**：双人身份恢复（`REACQUIRING`）、多步骤校准引导 UI、回放测试集/`pytest`、`InputRouter` 全面收口、按置信度过滤事件（游戏侧默认不过滤，留设置项）、美术/主题与打包。
