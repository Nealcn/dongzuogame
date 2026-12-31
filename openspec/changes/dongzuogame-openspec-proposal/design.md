# Design: 摄像头动作输入 V2

## 1. 当前约束与设计原则

本设计基于项目既定路线（Godot 4.3/GDScript + Python 3.11/OpenCV/MediaPipe，本机 UDP）。已按主分支做只读盘点（结果见 §11），下表与 §3 的协议描述均以 2026-12-31 的实际代码为准。

设计原则：
1. **单向职责边界：** Python 负责感知并发布事件；Godot 负责游戏规则、表现和反馈。
2. **协议先行：** 两端只通过有版本的事件契约协作。
3. **时间语义明确：** 动作发生时间与网络接收时间分开记录。
4. **可观测：** 每个环节有状态、计数和可诊断错误。
5. **数据驱动：** 动作阈值、滤波参数和校准结果可配置，不散落在场景脚本中。
6. **渐进迁移：** 先适配旧输入，再替换内部实现；每一步均能运行和验证。

## 2. 目标数据流

```text
CameraCapture
  -> PoseEstimator (MediaPipe)
  -> PlayerTracker
  -> FeatureExtractor (normalized angles/distances/velocity)
  -> ActionRecognizer (temporal state machines)
  -> ActionEvent v2
  -> UDP localhost
  -> Godot PerceptionClient
  -> InputRouter
  -> Session / Judgement
  -> Score, Avatar, HUD, FX, Audio
```

感知端不得调用 Godot API；Godot 不解析原始 MediaPipe landmarks。InputRouter 是游戏端唯一动作入口；JudgementSystem 是命中、得分和连击规则的权威来源。HUD 和 Avatar 只呈现状态，不自行判定动作成功。

## 3. 协议现状（v2，已实现）与缺口

现有帧格式见 `fitness-platform/docs/perception-protocol.md`（2026-12-31 已核对）：

```json
{
  "v": 2,
  "t": 12345.678,
  "seq": 1234,
  "players": [{
    "id": 0, "status": "tracking", "calib": 1.0,
    "pose": {"hips_y": 0.0, "bones": {}, "dirs": {}},
    "events": [{"action": "SQUAT", "amplitude": 0.85, "event_id": 42,
                "src_seq": 1234, "t_event": 12345.558, "player_id": 0}],
    "debug": {"points": [], "metrics": {}, "aspect": 1.333}
  }],
  "swapped": false,
  "stats": {"fps": 30.0, "infer_ms": 31.2, "drop": 0}
}
```

`perception_client.gd` 已实现按 `event_id` 去重、用滑动窗口估计 `clock_offset` 把 `t_event` 换算到游戏时钟、
再减 `latency_offset_ms` 完成延迟校准。**不引入**新的 `session_id`/`event_type`/`occurred_at_ms` 等命名，
以现有 v2 信封为准（避免与现有发送端/消费端不兼容）。

本次要补的缺口：
- 事件缺 `confidence`、`phase`、`quality {visibility, stability}`、`source`；
- 接收端不校验 `v`（未知主版本被当作当前版本解析）、不统计帧序号缺口；
- 可选 `features` 调试字段不进入常规动作事件（仅 `debug.metrics` 承载阈值指标）。

## 4. UDP 与可靠性

- 仅绑定 localhost，端口默认 9527（发送端 `--port` 可配，接收端 `PerceptionClient.port` 可改）。
- JSON UTF-8，一条 UDP datagram 对应一个完整事件；限制最大消息尺寸并拒绝畸形包。
- UDP 不保证送达/顺序。通过 `sequence`、`event_id`、心跳和超时检测暴露问题；动作事件不得因重试而被重复计分。
- 对实时动作不做无界重传。必要时仅对配置/握手类消息增加轻量确认。
- Python 启动时发送状态/能力信息；Godot 超过心跳阈值未收到消息时进入 `degraded`，不继续把旧姿态当作新输入。
- 时间戳优先使用单调时钟测量间隔；若跨进程时钟基准不同，应通过握手估算偏移，或统一采用可比较的系统时间并记录误差。不要直接假设两个进程的 monotonic epoch 相同。

## 5. 感知处理设计

### 5.1 CameraCapture

负责设备枚举、打开/关闭、分辨率/FPS 配置、帧读取和帧时间戳。设备不可用、权限拒绝、读取超时应形成明确状态，而不是静默返回空帧。

### 5.2 PoseEstimator

封装 MediaPipe Pose Landmarker，隔离模型加载、运行模式、landmark 映射和异常处理。下游只接收项目内部的标准 landmark 数据结构，不直接依赖 MediaPipe 对象。

### 5.3 PlayerTracker

维护 track 生命周期、player_id、可见性和丢失计时。单人模式先保证稳定；双人模式按位置/尺度/运动连续性做匹配，不能仅按检测结果数组下标认定玩家身份。

### 5.4 FeatureExtractor

以人体尺度（如肩宽、躯干长度或稳定的组合尺度）归一化距离；计算关节角、身体中心位移、速度和持续时间。关键点缺失时输出无效特征标志，不用 0 坐标伪造有效姿态。

### 5.5 ActionRecognizer

每个动作使用独立时序状态机（`idle -> candidate -> triggered -> cooldown`；含进入/退出迟滞与超时/取消）。动作触发同时考虑阈值、持续帧数/时间、置信度和冷却时间；参数按动作配置，不把所有动作绑到同一阈值。**迁移 MUST 保持现有阈值、冷却与触发时刻/次数不变**；动作名沿用仓库现有 `SQUAT/JUMP/RAISE_*/HAND_*/STEP_*/PUNCH/BALANCE/HIGH_KNEE/PAUSE`（文档中的 jump/crouch 对应 `JUMP`/`SQUAT`）。

建议先迁移 `SQUAT` / `JUMP` 并补边界与抖动测试，再扩展其余动作。

## 6. 校准与诊断

校准流程建议：摄像头检查 -> 站位/全身入镜检查 -> 中立姿态采样 -> 身体尺度估计 -> 个人基线保存 -> 校准质量反馈。校准结果需包含版本、创建时间、设备/模型相关信息和质量分数；数据缺失或版本不兼容时回退到默认参数并提示重新校准。

诊断至少区分：camera unavailable、pose unavailable、player not tracked、low visibility、calibration required、udp disconnected、stale events。UI 应显示可执行提示（如“请后退一步，让全身进入画面”），而不只显示红色错误灯。

## 7. Godot 接入

- `PerceptionClient` 负责 UDP socket、JSON 解析、协议版本校验、接收时间、心跳和统计。
- `ActionEvent` 为强类型数据对象，负责字段校验与默认值策略。
- `InputRouter` 把动作事件映射为游戏输入命令，并处理去重、玩家映射、低置信度过滤和会话状态限制。（现状：仅跑酷使用，其余玩法直接订阅 `perception.action_event`，迁移见 tasks）
- Session/Judgement 处理游戏语义，例如当前是否允许跳跃、命中窗口和得分。
- Avatar/HUD/FX/Audio 订阅结果或状态，不直接订阅底层 socket。

## 8. 测试与验收

### 自动化测试
- 协议 schema：合法、缺字段、错误类型、未知版本、非法 confidence、重复 event_id。
- 特征计算：角度、归一化距离、速度和关键点缺失。
- 状态机：触发、未触发、抖动抑制、冷却、tracking lost/recovered。
- UDP：畸形 JSON、超时、乱序、重复包、服务重启。
- Godot：InputRouter 映射、去重、会话状态和 Judgement 规则。
- 回放：固定录制样本在固定配置下产生可比较事件序列。

### 性能与质量指标

在目标设备上建立基线后再设定门槛。建议记录摄像头 FPS、推理耗时 P50/P95、事件端到端延迟 P50/P95、丢帧率、跟踪丢失率、动作误触发/漏触发率。任何具体数值必须来自实测，不把规划目标写成现有性能。

## 9. 分阶段交付

1. **P0 协议与事件质量：** v2 事件补 `confidence`/`phase`/`quality`/`source`；接收端版本校验、序号缺口与畸形/版本/重启测试。
2. **P1 感知质量与状态机：** `visibility` 接入与门控、每动作时序状态机（触发点不变）、参数配置化、模块化（CameraCapture/PoseEstimator）、校准基线与质量分。
3. **P2 输入收口与诊断：** `InputRouter` 成为唯一入口、会话/置信度过滤、独立子系统状态、可执行诊断文案、校准持久化回退。
4. **P3 回放与实测：** 录制格式、样本集、离线回放器、指标、目标机连续运行与门槛。

## 10. 风险与决策

- MediaPipe API/模型版本变化：固定依赖与模型文件版本，封装适配层。
- UDP 丢包/乱序：序号、去重、心跳和 stale timeout；不依赖 UDP 提供可靠传输。
- 摄像头差异：设备诊断和配置化分辨率/FPS；以真实目标设备验收。
- 动作阈值个体差异：归一化特征 + 校准 + 可配置参数 + 回放集。
- 重构范围失控：按阶段合并，每个 PR 只完成一个可验收能力。

## 11. 已核对现状（2026-12-31）

- **Python 入口**：`fitness-platform/perception/mediapipe_source.py`（`ActionDetector` / `PlayerTracker` /
  `run_camera` / `--selftest`）、`simulator.py`；协议文档 `fitness-platform/docs/perception-protocol.md`。
- **Godot 入口**：`perception_client.gd`、`core/input_router.gd`（目前仅跑酷使用）、
  `home.gd` / `rhythm.gd` / `runner3d.gd` / `fruit_slice.gd` / `basketball.gd` / `camera_check.gd`
  直接订阅 `perception.action_event`。
- **已有能力**：协议 v2（`v/t/seq/players[]/stats/swapped/ball/debug`，事件带 `event_id/src_seq/t_event/player_id`）、
  时钟偏移与延迟校准、`event_id` 去重、`core/perception_supervisor.gd`、`core/camera_status.gd`、
  `logic/run_session.gd`、`logic/rhythm_session.gd`、`logic/judgement_system.gd`、`core/match_controller.gd`。
- **动作**：`SQUAT/JUMP/RAISE_*/HAND_*_UP/DOWN/STEP_1..4/PUNCH/BALANCE/HIGH_KNEE/PAUSE`；
  检测器为阈值 + 迟滞 + 冷却（非状态机）；关键点 `visibility` 尚未接入；事件无 `confidence`。
- **测试**：Godot headless 自检（`godot-runner/tools/*.gd`）与 `mediapipe_source.py --selftest`；
  无 `pytest`、无回放数据集。
- **摄像头**：默认 1280×720、`CAP_PROP_BUFFERSIZE=1`、打开重试 10×0.5s；`--players 2` 需
  `pose_landmarker.task` 模型文件。
