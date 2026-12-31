# dongzuogame V2：技术架构、动作识别、美术与产品化实施方案

> **项目仓库：** https://github.com/Nealcn/dongzuogame  
> **文档版本：** V2.0（扩展技术选型与参考资料版）  
> **日期：** 2026-12-31  
> **用途：** 项目技术评审、重构蓝图、开发任务拆分、Codex / Claude Code 执行依据  
> **建议基线：** 保留 Godot + Python + OpenCV + MediaPipe 的总体路线，先修复链路与边界，再扩展能力。

---

## 0. 阅读说明与评审边界

本文把改进建议扩展为一份可以用于实施的工程文档，补充技术选型、算法路径、协议、目录建议、视觉规范、测试策略和权威参考网站。

**重要边界：** 本文是架构与技术方案，不代表所有问题都已在当前仓库运行复现。执行前应以实际主分支代码、依赖锁定文件、目标摄像头和目标电脑做基线检查。本文中的性能数值是建议验收目标，不是现有版本实测数据。第三方库和引擎版本可能更新，实施时应核对官方文档和兼容矩阵。

### 0.1 核心结论

项目最值得投入的不是更换引擎，而是将摄像头感知真正变成可靠的游戏输入系统。建议围绕四条主线推进：

1. **架构解耦：** 感知端只输出标准动作事件；Godot 游戏端只消费事件，不依赖 MediaPipe 内部数据。
2. **动作判定升级：** 从单帧坐标阈值升级为归一化特征、时序状态机、置信度和个人校准。
3. **时间与双人可靠性：** 建立事件时间戳、时钟同步、玩家身份跟踪、丢失恢复和诊断能力。
4. **统一产品体验：** 建立一致的角色、材质、场景、HUD、动作图标和摄像头校准体验。

### 0.2 建议的技术基线

| 子系统 | 推荐技术 | 选择理由 | 备注 |
|---|---|---|---|
| 游戏引擎 | Godot 4.x | 轻量、开源、GDScript 迭代快，适合独立游戏与本机应用 | 固定具体小版本并锁定导出模板 |
| 游戏脚本 | GDScript | 与 Godot 场景、节点和资源系统集成 | 核心规则避免写在巨型场景脚本 |
| 感知语言 | Python 3.11（或项目验证后的版本） | 生态成熟，视觉算法开发效率高 | 通过 venv/uv/Poetry 等锁定依赖 |
| 摄像头 | OpenCV | 设备枚举、采集、图像预处理与调试 | 先确认 Windows 摄像头后端兼容性 |
| 姿态估计 | MediaPipe Pose Landmarker | 提供人体关键点、视频/实时流任务接口 | 评估单人/多人模式、模型复杂度和设备性能 |
| 数值计算 | NumPy | 向量、角度、归一化和窗口统计 | 避免逐帧不必要的 Python 对象创建 |
| 平滑滤波 | One Euro Filter（可选） | 速度变化时兼顾抖动与响应速度 | 参数需按动作类别调优 |
| 通信 | 本机 UDP + JSON（第一版） | 低延迟、实现简单 | 增加版本、序号、时间戳、心跳和丢包处理 |
| 可视化调试 | OpenCV Overlay + Godot Debug HUD | 快速观察关键点和事件链路 | 调试界面与正式 UI 分离 |
| 测试 | pytest + Godot headless/脚本测试 | 感知与游戏逻辑可独立验证 | 建立录制视频回放测试 |
| 资源格式 | glTF 2.0 / GLB、PNG、WAV/OGG | 跨工具链、易审查和导入 | VRM 需验证导入插件与骨架映射 |
| 版本管理 | Git + Git LFS（大文件按需） | 代码和大体积美术资源协作 | 不提交模型缓存、虚拟环境和构建产物 |

---

# 第一部分：目标架构与工程组织

## 1.1 总体数据流

```text
摄像头
  │
  ▼
OpenCV CameraCapture
  │  原始帧 / frame timestamp
  ▼
MediaPipe Pose Landmarker
  │  landmarks + visibility/presence
  ▼
PlayerTracker
  │  stable player_id + track state
  ▼
FeatureExtractor
  │  normalized angles / distances / velocities
  ▼
ActionRecognizer
  │  state machine / confidence / event timestamp
  ▼
ActionEvent v2
  │
  ▼ UDP localhost
Godot PerceptionClient
  │
  ▼
InputRouter
  │
  ├── RunnerSession
  ├── RhythmSession
  └── TrainingSession
        │
        ▼
JudgementSystem → Score/Combo → Avatar/HUD/FX/Audio
```

### 关键边界

- 感知端不调用 Godot API，不控制场景节点。
- Godot 不解析原始摄像头帧，不计算 MediaPipe 关键点。
- `InputRouter` 是游戏端唯一动作入口。
- `JudgementSystem` 是游戏规则的唯一权威，不让 HUD 或 Avatar 决定成功与否。
- 事件中的时间必须表示动作发生时间或动作关键阶段时间，不能用网络到达时间替代。
- 摄像头状态、跟踪状态和动作状态是不同状态，UI 应分别呈现。

## 1.2 Godot 端建议目录

```text
godot-runner/
├── core/
│   ├── input/
│   │   ├── input_router.gd
│   │   ├── action_event.gd
│   │   └── input_source.gd
│   ├── perception/
│   │   ├── perception_client.gd
│   │   ├── perception_state.gd
│   │   └── clock_sync.gd
│   ├── audio/audio_hub.gd
│   ├── settings/game_settings.gd
│   ├── save/save_store.gd
│   ├── scene/scene_router.gd
│   └── debug/debug_overlay.gd
├── games/
│   ├── runner/
│   │   ├── logic/run_session.gd
│   │   ├── logic/runner_judgement.gd
│   │   ├── logic/obstacle_system.gd
│   │   ├── view/runner_view.gd
│   │   ├── view/obstacle_view.gd
│   │   ├── data/
│   │   └── match_controller.gd
│   └── rhythm/
│       ├── logic/rhythm_session.gd
│       ├── logic/rhythm_judgement.gd
│       ├── logic/beat_clock.gd
│       ├── view/
│       └── data/
├── characters/
│   ├── avatar_controller.gd
│   ├── avatar_profile.gd
│   └── animation/
├── ui/
│   ├── lobby/
│   ├── calibration/
│   ├── camera_test/
│   ├── hud/
│   └── results/
├── assets/
│   ├── characters/
│   ├── environments/
│   ├── obstacles/
│   ├── materials/
│   ├── icons/
│   └── audio/
└── tests/
```

## 1.3 Python 端建议目录

```text
fitness-platform/
├── app/
│   ├── main.py
│   ├── config.py
│   └── lifecycle.py
├── camera/
│   ├── capture.py
│   └── camera_manager.py
├── pose/
│   ├── estimator.py
│   ├── landmarks.py
│   └── smoothing.py
├── tracking/
│   ├── player_tracker.py
│   ├── track.py
│   └── identity.py
├── features/
│   ├── angles.py
│   ├── distances.py
│   ├── velocity.py
│   └── normalization.py
├── actions/
│   ├── base.py
│   ├── state_machine.py
│   ├── jump.py
│   ├── crouch.py
│   ├── punch.py
│   ├── reach.py
│   ├── balance.py
│   └── high_knees.py
├── calibration/
│   ├── calibration_manager.py
│   └── player_profile.py
├── transport/
│   ├── protocol.py
│   ├── udp_server.py
│   └── heartbeat.py
├── diagnostics/
│   ├── metrics.py
│   ├── recorder.py
│   └── overlay.py
└── tests/
    ├── unit/
    ├── replay/
    └── integration/
```

## 1.4 Godot 模块拆分要求

### InputRouter

职责：

- 接收摄像头事件、键盘事件和测试模拟事件。
- 校验事件结构、协议版本、玩家 ID 和序号。
- 将输入映射为游戏内部统一事件。
- 不直接操作角色节点或修改分数。

建议定义信号：

```gdscript
signal action_received(event: ActionEvent)
signal perception_status_changed(status: String)
signal player_tracking_changed(player_id: int, state: String)
```

### PlayerSession

每个玩家有独立会话状态：

- player_id
- 当前生命值
- 当前分数
- 连击数
- 动作冷却
- Avatar 引用
- 当前游戏模式状态
- 当前输入状态

单人模式创建一个 PlayerSession，双人模式创建两个。不要复制整套游戏场景来实现双人。

### JudgementSystem

只负责回答：

- 当前动作是否有效？
- 是否命中目标？
- 是否在节奏窗口内？
- 得分是多少？
- 是否触发连击或失误？

应能在没有摄像头的情况下通过模拟 ActionEvent 单元测试。

### AvatarController

只负责表现：

- 动作动画映射；
- 骨骼或全身动画驱动；
- 动作混合与过渡；
- 受击、跳跃、下蹲等视觉表现；
- 动画状态复位。

如果项目计划让摄像头骨骼直接驱动 3D Avatar，建议先明确目标：是**动作识别后播放预制动画**，还是**实时骨骼驱动**。前者开发风险低、稳定性高；后者对骨架映射、坐标系、遮挡和抖动处理要求明显更高。建议先实现事件驱动的预制动画，再把实时骨骼驱动作为独立增强功能。

---

# 第二部分：动作事件协议与通信

## 2.1 第一版建议采用 localhost UDP + JSON

UDP 适合本机低延迟事件传输，但它不保证送达、顺序或去重。因此协议必须显式处理：

- `protocol_version`
- `event_id`
- `sequence`
- `player_id`
- `event_time`
- `confidence`
- `action`
- `amplitude`
- `source`
- 心跳和状态消息

如果未来传输大量骨骼数据、需要可靠双向流或远程联网，再评估 WebSocket、TCP 或二进制协议。不要因为“UDP 快”就把可靠性问题留给上层猜测。

## 2.2 ActionEvent v2 示例

```json
{
  "type": "action",
  "protocol_version": 2,
  "session_id": "local-session-001",
  "event_id": 1024,
  "sequence": 2001,
  "player_id": 1,
  "action": "PUNCH_RIGHT",
  "phase": "completed",
  "event_time_ms": 123456.0,
  "sent_time_ms": 123490.0,
  "confidence": 0.96,
  "amplitude": 0.87,
  "quality": {
    "visibility": 0.94,
    "stability": 0.91
  },
  "source": "camera"
}
```

### 字段说明

| 字段 | 类型 | 说明 |
|---|---|---|
| type | string | action / status / heartbeat / calibration |
| protocol_version | int | 协议版本 |
| session_id | string | 当前感知进程会话 ID |
| event_id | int/string | 事件唯一 ID，用于去重 |
| sequence | int | 单调递增序号 |
| player_id | int | 稳定玩家 ID |
| action | string | 标准动作枚举 |
| phase | string | started / peak / completed / cancelled |
| event_time_ms | number | 动作发生时间，使用双方约定的时钟域 |
| sent_time_ms | number | 发送时间，用于估计传输延迟 |
| confidence | number | 0～1 的识别置信度 |
| amplitude | number | 归一化动作幅度 |
| quality | object | 可见度、稳定性等可选质量指标 |
| source | string | camera / keyboard / simulator |

### 协议约束

1. `confidence`、`amplitude` 和质量值必须限制在 0～1。
2. 未知动作枚举应被安全忽略并记录日志，不能导致游戏崩溃。
3. 重复 `event_id` 不应重复计分。
4. 乱序事件应依据时间戳和序号处理；对已经过期的事件不应补发游戏动作。
5. 关键字段缺失时拒绝事件并增加协议错误计数。
6. 协议升级采用版本号，不要静默改变字段含义。
7. UDP 包应控制在合理大小；高频骨骼流不宜与离散动作事件混在同一高优先级队列。

## 2.3 状态消息与心跳

建议感知端周期性发送：

```json
{
  "type": "status",
  "protocol_version": 2,
  "session_id": "local-session-001",
  "camera": "ready",
  "pose_model": "ready",
  "players_detected": 2,
  "fps": 29.8,
  "inference_ms": 31.2
}
```

心跳用于判断感知进程是否存活。Godot 应区分：

- 未启动；
- 正在启动；
- 摄像头未连接；
- 摄像头工作但未检测到玩家；
- 已检测到玩家；
- 正在校准；
- 正常运行；
- 感知进程异常；
- 通信超时。

UI 不应把“没有玩家”显示为“摄像头故障”。

## 2.4 时间同步与节奏判定

### 必须区分四种时间

1. 帧采集时间；
2. 动作起始/峰值/完成时间；
3. 事件发送时间；
4. Godot 接收时间。

建议感知端用单调时钟记录时间。Godot 端建立时钟偏移估计，并周期性更新。节奏游戏以音频实际播放位置作为音乐时间轴，不能只用游戏启动后累计的 `delta` 作为绝对音乐时间。

### 节奏偏差

```text
timing_error_ms = action_time_ms - target_beat_time_ms
```

再根据判定窗口分类：

```text
abs(error) <= perfect_window  -> PERFECT
abs(error) <= good_window     -> GOOD
abs(error) <= miss_window     -> OK / MISS（按产品规则）
otherwise                     -> MISS
```

判定窗口必须通过真实设备测试和玩家体验调优，不应仅凭主观感觉设置。

### 建议实现

- `ClockSync`：估计 Python 与 Godot 时钟偏移。
- `BeatClock`：从音频播放位置读取音乐时间。
- `RhythmJudgement`：只接收已标准化的动作事件和目标节拍。
- 记录事件从采集到判定的端到端延迟分布，重点观察 P50、P95 和 P99。

---

# 第三部分：摄像头与人体姿态识别

## 3.1 技术组件与选型

### OpenCV

用途：

- 摄像头枚举与打开；
- 分辨率、FPS、后端设置；
- 帧读取；
- 图像旋转、镜像、裁剪；
- 调试画面叠加；
- 视频录制与回放。

建议开发初期先提供摄像头设备选择和预览工具。不同 Windows 设备的 DirectShow / Media Foundation 后端表现可能不同，应在目标设备验证，不要假设默认索引 `0` 永远正确。

官方文档：  
https://docs.opencv.org/

### MediaPipe Pose Landmarker

用途：

- 人体姿态关键点估计；
- 图片、视频和实时流处理；
- 输出关键点坐标及可见度相关信息；
- 作为动作特征提取的输入。

官方文档：  
https://ai.google.dev/edge/mediapipe/solutions/vision/pose_landmarker

建议：

- 使用官方支持的 Pose Landmarker API，而不是把旧版示例代码直接复制进项目。
- 明确模型文件版本和许可。
- 分别测试单人、双人和遮挡条件。
- 根据目标设备评估 Lite / Full / Heavy 等模型选项（以当前官方模型列表为准）。
- 记录模型推理耗时，不只看摄像头 FPS。

### NumPy

用于：

- 关键点向量运算；
- 关节角度；
- 身体比例归一化；
- 滑动窗口；
- 速度和加速度估计。

官方文档：  
https://numpy.org/doc/

### One Euro Filter

可作为关键点平滑方案之一。它会根据信号变化速度调整滤波强度，通常比固定强度低通滤波更适合同时包含缓慢姿态与快速动作的输入。

参考论文与实现：

- 论文： https://cristal.univ-lille.fr/~casiez/1euro/
- 实现参考： https://github.com/jaantollander/OneEuroFilter

建议不要所有关节和动作使用同一组参数。手部快速动作、髋部缓慢移动、平衡动作的平滑需求不同。

## 3.2 感知流水线

```text
CameraCapture
  ├── frame
  └── capture_timestamp
        ↓
PoseEstimator
  ├── landmarks
  ├── visibility
  └── inference_timestamp
        ↓
PlayerTracker
  ├── stable player_id
  ├── bounding region
  └── track confidence
        ↓
LandmarkSmoother
        ↓
FeatureExtractor
  ├── joint angles
  ├── normalized distances
  ├── velocity / acceleration
  └── body center / posture
        ↓
ActionStateMachine (per player, per action)
        ↓
EventGate / Cooldown / Confidence
        ↓
ActionEvent v2
```

## 3.3 关键点处理

不要直接用屏幕像素值作为动作阈值。建议使用人体尺度归一化。

例如：

```python
body_scale = distance(left_shoulder, right_hip)  # 示例尺度，实际需评估稳定性
normalized_distance = distance(point_a, point_b) / max(body_scale, eps)
```

实际实现可组合肩宽、髋宽、躯干长度等尺度，并根据关键点可见度选择有效尺度。

### 关节角度

三点计算关节角：

```python
def angle(a, b, c):
    # 计算 BA 与 BC 夹角
    ...
```

典型特征：

- 膝角：髋—膝—踝；
- 肘角：肩—肘—腕；
- 髋角：肩—髋—膝；
- 躯干倾角：肩中心到髋中心相对垂直方向。

### 速度与加速度

对归一化坐标按时间差求导：

```text
velocity = (position_t - position_t_minus_1) / delta_time
acceleration = (velocity_t - velocity_t_minus_1) / delta_time
```

必须使用真实采样时间差，不能假设摄像头每帧间隔永远固定。

### 可见度与缺失关键点

- 关键关节不可见时，降低相关特征置信度。
- 不要用上一帧值无限期填充缺失数据。
- 连续缺失超过阈值后，将动作状态转为 `UNKNOWN` 或 `TRACKING_LOST`。
- 避免低质量姿态继续触发高风险动作事件。

## 3.4 动作识别状态机

不建议用单帧阈值直接触发游戏动作。每个动作应拥有独立状态机：

```text
IDLE
  ↓ 满足准备条件
PREPARE
  ↓ 满足动作启动条件
ACTIVE
  ↓ 到达峰值或完成条件
COMPLETED
  ↓ 冷却时间 / 回到中性姿态
COOLDOWN
  ↓
IDLE
```

还应支持：

- `CANCELLED`：动作中断；
- `UNKNOWN`：关键点质量不足；
- `TRACKING_LOST`：玩家跟踪丢失。

状态转换应采用进入/退出不同阈值（hysteresis），避免临界值附近反复切换。动作事件只在明确的转换点输出，并通过 event ID 防止重复。

## 3.5 核心动作算法建议

以下为特征组合设计，不是可直接用于所有摄像头和用户的固定阈值。阈值需要采集真实数据后调优。

### A. 跳跃 JUMP

**建议特征：**

- 髋部中心相对个人站立基线的垂直位移；
- 髋部垂直速度；
- 膝部角度变化；
- 双脚与身体中心的相对运动；
- 起跳前准备动作与腾空后的连续性。

**状态流程：**

```text
IDLE → PREPARE → TAKEOFF → AIRBORNE → LANDING → COOLDOWN
```

**避免误判：**

- 走路时单腿抬高；
- 原地抬膝；
- 身体弯腰；
- 关键点突然跳动。

**输出建议：**

- `started`：起跳开始；
- `peak`：腾空或动作峰值；
- `completed`：落地确认。

对于游戏即时响应，可以在可靠确认起跳时输出事件，落地用于动作完成和质量评估。不要等落地后才让游戏角色起跳。

### B. 下蹲 CROUCH

**建议特征：**

- 髋部中心下降；
- 膝关节弯曲；
- 躯干角度；
- 下蹲保持时间；
- 返回站立基线。

状态流程：

```text
STANDING → DESCENDING → CROUCHED → RISING → COOLDOWN
```

要区分下蹲与弯腰。仅看髋部高度不足以区分两者，必须结合膝角和躯干倾角。

### C. 左/右手触碰或摘星 REACH_LEFT / REACH_RIGHT

**建议特征：**

- 对应手腕相对肩部的高度和水平位置；
- 肘关节伸展程度；
- 手腕移动速度；
- 目标区域或目标高度；
- 动作保持或触碰时间。

左右手动作应独立识别，且考虑画面镜像设置。UI 中显示的左右方向必须与玩家实际身体左右一致。

### D. 出拳 PUNCH_LEFT / PUNCH_RIGHT

**建议特征：**

- 手腕相对肩部的快速前向位移；
- 肘部由弯曲到伸展；
- 肩部和躯干的协同；
- 动作速度峰值；
- 返回防守姿态。

普通挥手不应直接判为出拳。单目摄像头对真实深度方向估计有限，若动作主要朝摄像头前后方向，应通过相对身体尺度、肩肘腕运动和训练样本组合判断，必要时调整游戏动作设计，使动作在摄像头视角中更容易区分。

### E. 单脚平衡 BALANCE

**建议特征：**

- 单侧脚踝明显抬高；
- 另一侧为支撑腿；
- 髋部和肩部中心稳定性；
- 状态持续时间；
- 支撑脚与躯干的相对稳定。

不能仅凭一帧脚离地判定成功。应要求姿态保持一定时间，并对关键点缺失设置宽容策略。

### F. 高抬腿 HIGH_KNEES

**建议特征：**

- 左右膝相对髋部的高度；
- 左右腿交替；
- 连续动作频率；
- 运动持续时间；
- 左右交替节奏。

建议通过连续有效次数或时间窗口计数，而不是每次抬腿都产生独立游戏跳跃事件。需设置左右交替规则和短暂防抖时间。

## 3.6 个人校准

建议在正式游戏前提供约 10～20 秒的引导校准（具体时长通过用户测试确定）。

流程：

1. 玩家进入摄像头有效区域；
2. 自然站立，采集基础身高比例和躯干位置；
3. 双手展开，估计臂展和肩部区域；
4. 做一次浅蹲，估计膝部和髋部活动范围；
5. 抬腿或抬手，估计动作可达范围；
6. 系统检查关键点可见度和画面完整度；
7. 保存本局临时 profile。

建议 profile 包含：

```python
@dataclass
class PlayerProfile:
    player_id: int
    body_scale: float
    shoulder_width: float
    torso_length: float
    arm_reach_left: float
    arm_reach_right: float
    hip_baseline: float
    knee_baseline: float
    calibration_quality: float
```

这些数据用于动作阈值归一化，不应将摄像头估计值宣传为医学或精确人体测量结果。默认可仅保存在本机，并允许用户重新校准或清除。

## 3.7 双人跟踪与身份管理

### 基本要求

- 支持同屏最多两名玩家；
- 玩家 ID 在短时间遮挡和轻微交叉后尽量保持；
- 每位玩家拥有独立校准参数和动作状态机；
- 轨迹丢失后进入 LOST，而不是立即把另一个人当作原玩家；
- 身份恢复必须综合位置、骨架尺度、运动连续性和跟踪置信度。

### 建议策略

第一阶段使用人体中心点和骨架尺度做数据关联：

- 每个 track 保存上一时刻中心、速度、尺度和关键点摘要；
- 新检测结果与现有 track 计算匹配代价；
- 采用匈牙利算法或受限最近邻进行匹配；
- 设置最大匹配距离和最大丢失帧数；
- 匹配不确定时暂不发动作事件；
- 玩家重新出现时进入 `REACQUIRING`，必要时提示重新确认身份。

可参考 SciPy 的线性分配实现：  
https://docs.scipy.org/doc/scipy/reference/generated/scipy.optimize.linear_sum_assignment.html

注意：MediaPipe 多人检测结果的数组顺序不能视为稳定玩家 ID。双人交叉、遮挡和出画场景必须专门测试。

## 3.8 摄像头布局与环境指导

建议在校准页给出清晰的摆放指引：

- 摄像头尽量稳定固定；
- 镜头高度和俯仰角保持一致；
- 玩家全身尽量完整进入画面；
- 地面和背景保持一定对比度；
- 避免背光和强烈闪烁；
- 双人模式下预留左右活动区域；
- 画面边缘应有安全边距，避免脚踝和手腕长期出画。

建议提供画面质量检测：

- 全身是否入镜；
- 关键点可见度；
- 亮度和模糊程度；
- 玩家与摄像头距离是否在建议范围；
- 双人是否重叠过多。

---

# 第四部分：美术方向与 UI/UX 设计规范

## 4.1 推荐视觉定位

推荐方向：

**低多边形 3D + 卡通渲染 + 明亮运动游戏 + 适度未来感。**

不建议做成写实健身监控软件，也不建议所有模式都采用高饱和霓虹风格。游戏需要亲和、易读、有动作反馈，同时保持一定的视觉冲击力。

可研究的设计参考：

- Ring Fit Adventure：运动游戏的动作反馈、信息层级和亲和力；
- Fall Guys：角色比例、色彩、轮廓和轻松的竞技氛围；
- Synth Riders：音乐节奏、空间感和未来视觉；
- Nintendo / PlayStation 的家庭游戏 UI：大目标、大图标、低阅读负担。

参考链接见本文“设计参考网站”。

## 4.2 双主题系统

建议建立两套可切换主题，但共用角色、障碍物模型、动画和 UI 布局。

### Theme A：阳光运动世界

- 天空蓝、草地绿、暖橙和明亮黄；
- 软阴影、柔和环境光；
- 低多边形山体、云朵和自然环境；
- 适合家庭、日常运动、跑酷模式。

### Theme B：未来能量赛道

- 深蓝、紫色、青色和局部霓虹；
- 发光路径、节奏脉冲和能量粒子；
- 更强的速度线和音乐同步效果；
- 适合节奏模式和挑战模式。

两套主题共享几何模型，通过材质、灯光、后处理、粒子和背景配置切换。

## 4.3 角色规范

建议先选 2～3 个候选角色完成验证，再确定主资产系列。不要在未验证骨架兼容、动画质量和导入成本前一次性淘汰全部模型。

建议规范：

| 项目 | 建议 |
|---|---|
| 头身比例 | 约 3～3.5 头身作为风格起点，最终以角色实测为准 |
| 材质 | 统一 Toon / Ramp Shader 或统一卡通光照方案 |
| 轮廓 | 统一描边策略，按目标分辨率验证 |
| 阴影 | 统一方向、柔度和色调 |
| 颜色 | 控制主色、辅助色、强调色数量 |
| 骨架 | 建立统一 Avatar 接口和骨骼映射配置 |
| 动画 | Idle、Run、Jump、Crouch、Punch、Hit、Win、Lose 等动作命名规范 |
| 特效 | 与动作颜色和游戏反馈保持一致 |

描边不建议直接固定为某个像素值后应用所有分辨率。应以目标显示尺寸、渲染分辨率和屏幕空间效果进行验证。

## 4.4 动作颜色编码

建议让动作可以通过颜色、图标、轮廓和动画共同区分。颜色不能是唯一识别方式，需考虑色觉差异和不同屏幕表现。

| 动作 | 建议色彩 | 图标方向 | 视觉提示 |
|---|---|---|---|
| 跳跃 | 橙色 | 向上箭头 | 向上弹跳 |
| 下蹲 | 红/珊瑚色 | 向下箭头 | 向下压缩 |
| 摘星/触碰 | 金黄色 | 星星/手掌 | 闪光目标 |
| 出拳 | 紫色 | 拳头 | 冲击波 |
| 平衡 | 青绿色 | 平衡/单脚 | 稳定光环 |
| 高抬腿 | 蓝色 | 双腿/运动 | 交替节奏 |

## 4.5 HUD 信息层级

游戏过程中只显示最重要的信息：

### 一级：核心游戏状态

- 当前分数；
- 生命值或失败次数；
- 连击数；
- 距离、时间或进度。

### 二级：动作预告

- 下一动作；
- 动作图标；
- 倒计时或节奏提示；
- 动作目标区域。

### 三级：结果反馈

- PERFECT / GOOD / MISS；
- 连击奖励；
- 识别成功/失败提示；
- 简短动作质量反馈。

不要让长段文字覆盖游戏画面。体感游戏玩家需要看场景并做动作，阅读负担必须低。

## 4.6 界面清单

建议优先完成以下页面：

1. **大厅页：** 游戏模式、单人/双人、主题、设置。
2. **设备准备页：** 摄像头状态、权限、设备选择、画面预览。
3. **玩家入场页：** P1/P2 区域、全身检测、玩家状态。
4. **动作校准页：** 分步骤动作指导、完成状态、重新校准。
5. **摄像头测试页：** 骨架叠加、当前动作、FPS、推理耗时、置信度。
6. **游戏 HUD：** 分数、生命、连击、动作提示。
7. **暂停页：** 继续、重新开始、退出。
8. **结算页：** 成绩、命中率、动作数量、最佳连击、再来一次。
9. **设置页：** 摄像头、音量、镜像、画质、动作灵敏度、校准。

## 4.7 动画与反馈规范

每个动作至少提供：

- 预告动画；
- 成功反馈；
- 失败反馈；
- 连击反馈；
- 角色动作；
- 音效。

动作反馈时间应短、清晰，不阻断下一次操作。镜头震动、闪白和粒子特效要提供强度控制，避免影响运动场景可读性。

## 4.8 资源与资产制作流程

推荐流程：

1. 先建立 Art Bible（美术规范）；
2. 选定主角色；
3. 建立 Toon Shader 材质样板；
4. 制作一个完整障碍物套件；
5. 完成一段可玩的测试赛道；
6. 在目标分辨率和目标设备上验证；
7. 再批量制作环境和 UI。

资源格式建议：

- 3D：优先 GLB / glTF 2.0；
- 贴图：PNG / WebP（根据导入管线选择）；
- 音频：WAV 用于制作源，OGG 用于游戏交付（按引擎支持和音质要求验证）；
- 图标：SVG 或高分辨率 PNG；
- 字体：确认授权、字符覆盖和嵌入分发许可。

---

# 第五部分：调试、监控与数据采集

## 5.1 摄像头诊断面板

必须有面向开发和测试人员的摄像头诊断界面，不要只依赖 Python 控制台。

建议显示：

- 原始摄像头画面；
- 人体骨架和关键点；
- P1/P2 跟踪框；
- 玩家 ID；
- 当前动作状态机状态；
- 动作置信度；
- 动作幅度；
- 摄像头 FPS；
- 推理耗时；
- 端到端事件延迟；
- UDP 收发计数；
- 丢包、乱序、重复事件计数；
- 校准质量。

正式玩家界面只显示必要信息；开发诊断信息放在独立 Debug 模式。

## 5.2 指标采集

建议记录以下指标：

| 指标 | 含义 |
|---|---|
| camera_fps | 摄像头实际读取帧率 |
| inference_ms | 姿态估计耗时 |
| tracking_ms | 跟踪耗时 |
| action_latency_ms | 从动作关键时间到事件生成的延迟 |
| transport_latency_ms | 发送到接收的估计延迟 |
| end_to_end_ms | 采集到游戏判定的总耗时 |
| detection_confidence | 姿态/动作置信度 |
| false_trigger_count | 误触发次数 |
| missed_action_count | 漏判次数 |
| identity_switch_count | 玩家身份错误切换次数 |
| dropped_frame_count | 丢帧数 |
| protocol_error_count | 协议错误数 |

## 5.3 数据集与回放测试

建议建立本地动作样本库：

- 不同身高和体型；
- 不同摄像头高度和距离；
- 正常光线、背光、暗光；
- 单人、双人；
- 正确动作和相似干扰动作；
- 遮挡、出画、交叉；
- 慢动作、快动作、幅度不足动作。

录制视频前应明确告知测试参与者，控制访问权限，尽量本地保存，提供删除机制。若数据可能包含可识别个人的影像，应按适用隐私法规和项目政策处理。

通过视频回放测试动作识别时，保证相同视频、相同配置能够得到可复现结果。测试集与调参集应分离，避免只对少量演示视频过拟合。

---

# 第六部分：测试策略与建议验收指标

## 6.1 测试分层

### 单元测试

Python：

- 角度计算；
- 距离归一化；
- 平滑滤波；
- 状态机转换；
- 置信度门槛；
- 事件去重；
- 玩家匹配代价。

Godot：

- 协议解析；
- InputRouter；
- 计分；
- 连击；
- 节奏窗口；
- 玩家会话；
- 关卡数据加载。

### 集成测试

- Python 发出事件，Godot 能正确接收；
- 摄像头丢失时 UI 正确更新；
- 感知进程退出后 Godot 能检测超时；
- 单人动作能正确驱动 Avatar；
- 双人事件不会串到另一个玩家；
- 重复和乱序事件不会重复计分；
- 节奏判定使用事件时间而非接收时间。

### 端到端测试

- 从启动程序到进入大厅；
- 摄像头选择；
- 玩家校准；
- 正式游戏；
- 暂停/恢复；
- 摄像头拔出；
- 玩家离开画面；
- 感知进程异常；
- 游戏结算；
- 重新开始。

## 6.2 建议验收目标

下列数值是第一轮工程目标，必须在明确的测试设备、摄像头、分辨率、光照和动作定义下验证。若硬件达不到，应记录设备等级并分层制定目标。

| 指标 | 初期建议目标 | 测量方式 |
|---|---:|---|
| 感知帧率 | 目标 30 FPS | 连续运行 10 分钟统计 |
| 游戏帧率 | 目标 60 FPS | Godot profiler |
| 单动作 Precision | ≥95% | 标注测试集 |
| 单动作 Recall | ≥90% | 标注测试集 |
| 误触发 | ≤1 次/分钟 | 非动作干扰测试 |
| 事件延迟 P95 | ≤150 ms（待硬件验证） | 记录采集/事件/接收时间 |
| 节奏偏差 MAE | ≤60 ms（待调优） | 标准节拍动作测试 |
| 双人身份串扰 | 测试集 0 次 | 交叉与遮挡测试 |
| 重复事件计分 | 0 次 | 重放重复包 |
| 异常恢复 | 5 秒内恢复或明确提示 | 故障注入测试 |

不要只统计总体准确率。每个动作都应分别统计 Precision、Recall、F1、误触发率和漏判率，并按光照、距离、人数、遮挡条件拆分。

---

# 第七部分：实施路线与任务优先级

## 7.1 P0：先打通真实摄像头闭环

**目标：** 摄像头识别到动作，Godot 角色和游戏规则能够正确响应。

任务：

- [ ] 盘点当前 Python/Godot 入口与协议；
- [ ] 统一 ActionEvent 数据结构；
- [ ] 增加协议版本、event_id、sequence、player_id；
- [ ] 增加动作事件时间戳；
- [ ] Godot 建立 PerceptionClient；
- [ ] 建立 InputRouter；
- [ ] 摄像头动作驱动 Avatar 预制动画；
- [ ] 重复事件去重；
- [ ] 增加心跳和感知状态；
- [ ] 完成单人真实摄像头端到端测试。

完成标准：不通过键盘模拟，真实摄像头动作能够稳定触发游戏逻辑；摄像头断开和感知端异常有明确反馈。

## 7.2 P1：动作识别质量与双人能力

- [ ] 关键点平滑；
- [ ] 人体尺度归一化；
- [ ] 动作状态机；
- [ ] 单人校准；
- [ ] 动作置信度；
- [ ] 双人 Pose 检测；
- [ ] 玩家 ID 跟踪；
- [ ] 身份丢失和恢复；
- [ ] 每种动作独立评估；
- [ ] 建立视频回放测试集。

完成标准：双人交叉、遮挡和重新入镜不会轻易造成身份串扰；动作误触发、漏判均有统计数据。

## 7.3 P2：游戏逻辑模块化

- [ ] 拆分巨型主脚本；
- [ ] 建立 PlayerSession；
- [ ] 建立 MatchController；
- [ ] 建立 JudgementSystem；
- [ ] 分离游戏逻辑和视觉表现；
- [ ] 关卡、障碍和动作规则数据化；
- [ ] 为规则建立单元测试；
- [ ] 单人/双人共用逻辑。

完成标准：新增动作、关卡或输入源时，不需要持续修改核心主脚本。

## 7.4 P3：美术和 UI 统一

- [ ] 确认 Art Direction；
- [ ] 选定主角色资产系列；
- [ ] 统一 Toon Shader；
- [ ] 统一角色骨架接口；
- [ ] 统一障碍物风格；
- [ ] 统一动作颜色和图标；
- [ ] 重做大厅、校准页和 HUD；
- [ ] 完成两套主题；
- [ ] 目标设备画质与性能验证。

## 7.5 P4：产品化与发布

- [ ] Python 感知端打包；
- [ ] Godot 管理感知进程生命周期；
- [ ] 自动选择或手动选择摄像头；
- [ ] 摄像头异常恢复；
- [ ] 配置持久化；
- [ ] 日志和诊断导出；
- [ ] 安装包测试；
- [ ] 干净 Windows 环境测试；
- [ ] 版本和依赖清单；
- [ ] 发布说明与用户操作指南。

### 排期建议

如果由熟悉项目的开发者全职推进，可先按 6～10 周做初步规划，但实际工期取决于现有代码质量、动作数量、目标硬件和美术资源准备情况。建议每个阶段结束都形成可运行版本，不要把所有改动堆到最后集成。

---

# 第八部分：主要技术风险与应对

| 风险 | 影响 | 应对 |
|---|---|---|
| 单目摄像头深度信息有限 | 前后方向动作难区分 | 设计更适合正面视角的动作；结合骨架协同特征 |
| 光线和背景变化 | 关键点质量下降 | 画面质量检测、校准提示、低置信度不触发 |
| 双人交叉和遮挡 | 玩家 ID 交换 | 轨迹预测、匹配代价、LOST/REACQUIRING 状态 |
| 感知延迟波动 | 节奏判定不公平 | 事件时间戳、音频时钟、P95/P99 监控 |
| UDP 丢包/乱序 | 漏事件或错误计分 | sequence、event_id、过期事件处理、状态心跳 |
| 主脚本拆分引入回归 | 原有玩法损坏 | 小步重构、行为基线、自动化回归 |
| 美术资产风格不统一 | 产品观感割裂 | Art Bible、资产验收清单、先做样板关卡 |
| 低配设备资源竞争 | FPS 与推理性能下降 | 目标设备 profiling、模型档位、帧率策略 |
| 摄像头权限/设备差异 | 启动失败 | 设备选择、错误分类、重连和用户指引 |

---

# 第九部分：推荐技术与参考网站

以下优先列出官方文档、原始论文或项目主页。第三方教程可用于快速入门，但最终 API 行为、许可和版本兼容性应以官方资料为准。

## 9.1 游戏引擎与图形

| 技术/资源 | 用途 | 官方/项目链接 |
|---|---|---|
| Godot Engine | 游戏引擎 | https://godotengine.org/ |
| Godot Documentation | 场景、节点、脚本、渲染、输入、导出 | https://docs.godotengine.org/ |
| GDScript | 游戏逻辑脚本 | https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/ |
| Godot Performance | 性能分析与优化 | https://docs.godotengine.org/en/stable/tutorials/performance/ |
| Godot Shaders | Shader 与材质效果 | https://docs.godotengine.org/en/stable/tutorials/shaders/ |
| glTF | 3D 资产交换格式 | https://www.khronos.org/gltf/ |

## 9.2 摄像头、姿态估计与计算机视觉

| 技术/资源 | 用途 | 官方/项目链接 |
|---|---|---|
| OpenCV | 摄像头采集、图像处理、视频回放 | https://docs.opencv.org/ |
| MediaPipe Pose Landmarker | 人体关键点与姿态估计 | https://ai.google.dev/edge/mediapipe/solutions/vision/pose_landmarker |
| MediaPipe Tasks | 视觉任务 API 总览 | https://ai.google.dev/edge/mediapipe/solutions/guide |
| NumPy | 向量、矩阵与数值计算 | https://numpy.org/doc/ |
| SciPy | 线性分配、科学计算 | https://docs.scipy.org/doc/scipy/ |
| One Euro Filter 论文/资料 | 低抖动、低延迟平滑 | https://cristal.univ-lille.fr/~casiez/1euro/ |
| OneEuroFilter 实现参考 | 滤波代码参考 | https://github.com/jaantollander/OneEuroFilter |

## 9.3 通信与数据协议

| 技术/资源 | 用途 | 官方/项目链接 |
|---|---|---|
| RFC 768 | UDP 协议定义 | https://www.rfc-editor.org/rfc/rfc768 |
| Python `socket` | UDP socket 编程 | https://docs.python.org/3/library/socket.html |
| Python `json` | JSON 序列化 | https://docs.python.org/3/library/json.html |
| JSON Schema | 协议结构校验 | https://json-schema.org/ |
| WebSocket 标准 | 未来双向可靠通信备选 | https://datatracker.ietf.org/doc/html/rfc6455 |

## 9.4 测试、打包与工程质量

| 技术/资源 | 用途 | 官方/项目链接 |
|---|---|---|
| pytest | Python 单元与集成测试 | https://docs.pytest.org/ |
| Ruff | Python lint/格式化 | https://docs.astral.sh/ruff/ |
| mypy | Python 静态类型检查 | https://mypy.readthedocs.io/ |
| PyInstaller | Python 桌面程序打包备选 | https://pyinstaller.org/ |
| uv | Python 环境与依赖管理备选 | https://docs.astral.sh/uv/ |
| Git LFS | 大型美术资源版本管理 | https://git-lfs.com/ |
| GitHub Actions | 自动化测试与构建 | https://docs.github.com/actions |

## 9.5 美术与 UI 参考

| 网站/项目 | 推荐研究内容 | 链接 |
|---|---|---|
| Ring Fit Adventure | 运动游戏交互、运动反馈、信息层级 | https://www.nintendo.com/ |
| Fall Guys | 卡通角色比例、色彩、场景辨识度 | https://www.fallguys.com/ |
| Synth Riders | 节奏游戏空间感、音乐反馈、霓虹视觉 | https://synthridersvr.com/ |
| Kenney Assets | 风格统一的游戏素材与原型资源 | https://kenney.nl/assets |
| KayKit | 低多边形角色、环境和道具素材 | https://kaylousberg.com/ |
| Poly Haven | 环境贴图、HDRI 和 PBR 资源 | https://polyhaven.com/ |
| Google Fonts | 字体选择与授权信息 | https://fonts.google.com/ |
| Material Design 3 | 信息层级、组件和交互规范参考 | https://m3.material.io/ |
| Godot Asset Library | Godot 插件与资源 | https://godotengine.org/asset-library/ |

**素材授权提醒：** 使用任何模型、贴图、字体、音效或插件前，逐项核实其许可证、署名要求、商业使用限制和再分发条款。网站可访问不等于素材可自由商用。项目应维护 `ASSET_LICENSES.md`，记录素材来源、作者、许可证、下载日期和修改情况。

## 9.6 建议优先阅读顺序

1. Godot 官方文档：节点/场景、信号、资源、性能分析；
2. MediaPipe Pose Landmarker 官方文档：模型输出、实时流和 API；
3. OpenCV VideoCapture 文档：摄像头设备和采集参数；
4. One Euro Filter 原始资料：平滑与延迟折中；
5. Python socket 文档与 RFC 768：UDP 行为和边界；
6. pytest 文档：建立动作算法回放测试；
7. KayKit / Kenney：建立统一美术资产基线；
8. Material Design 3：参考信息层级和交互反馈，而非照搬移动端组件。

---

# 第十部分：开发执行规范与 Codex / Claude Code 工作方式

## 10.1 先盘点，再修改

让代码助手开始工作时，第一轮任务应该是只读审查：

- 列出项目入口和关键脚本；
- 找出所有摄像头采集与 MediaPipe 调用；
- 找出 UDP 协议生产者和消费者；
- 找出动作阈值、计分和角色动画入口；
- 统计最大脚本和重复逻辑；
- 检查测试、依赖锁定和打包流程；
- 输出真实调用链和风险列表。

不要一开始就要求“重构整个项目”。

## 10.2 每次只改一个可验收边界

推荐顺序：

1. 协议兼容层；
2. Godot InputRouter；
3. Python ActionEvent 生产端；
4. 时间戳；
5. 单人动作状态机；
6. 摄像头诊断面板；
7. 玩家跟踪；
8. 游戏逻辑拆分；
9. 美术系统。

每一步都要能运行、能回滚、能比较行为差异。

## 10.3 代码助手任务模板

```text
你正在修改 dongzuogame 仓库。

本次任务：实现 [明确的单一目标]。

约束：
1. 先检查现有代码，不要假设目录和类名。
2. 保持现有可运行功能，不做无关重构。
3. 先说明将修改的文件和接口，再开始修改。
4. 新旧协议如需并存，明确兼容策略。
5. 为核心逻辑增加测试。
6. 不要把业务规则写回巨型主脚本。
7. 不要用固定像素坐标代替归一化人体特征。
8. 不要用 UDP 到达时间代替动作发生时间。
9. 完成后列出修改文件、测试命令、测试结果和未解决问题。
10. 如果发现需求与现有架构冲突，先解释冲突和最小改动方案。

验收标准：
[写明可观察、可重复的验收条件]
```

## 10.4 每个 PR 的验收清单

- [ ] 只解决一个主要问题；
- [ ] 无无关文件格式化或大面积重命名；
- [ ] 新增协议字段有版本和兼容说明；
- [ ] 核心算法有测试；
- [ ] 关键状态有日志或诊断指标；
- [ ] 在目标设备验证；
- [ ] 记录性能变化；
- [ ] 文档已同步；
- [ ] 可以回滚。

---

# 第十一部分：最终决策建议

## 11.1 最值得先做的五件事

按价值和风险排序：

1. **打通摄像头动作到 Godot Avatar 的真实闭环。**
2. **统一 ActionEvent 协议，加入事件时间戳、序号和去重。**
3. **将单帧阈值改为动作状态机，并建立个人校准。**
4. **建立双人玩家身份跟踪和丢失恢复机制。**
5. **建立摄像头诊断面板和动作回放测试集。**

## 11.2 暂时不建议做的事

- 不建议立即更换 Godot 或重写整个项目；
- 不建议先做大量新关卡而不修复输入链路；
- 不建议同时引入多个姿态估计框架；
- 不建议在没有数据集的情况下盲目训练自定义模型；
- 不建议把所有动作塞进一个巨大 `if/else`；
- 不建议让 Avatar 实时骨骼驱动成为第一阶段阻塞项；
- 不建议在双人身份跟踪未稳定时宣传成熟双人体验；
- 不建议把建议指标写成已经达到的产品性能。

## 11.3 最终产品方向

dongzuogame 应当被设计为一套**以摄像头为核心输入、以动作识别为技术壁垒、以轻松有趣的 3D 游戏为体验载体**的体感游戏系统。

架构上，Godot 负责游戏规则与表现，Python 负责视觉感知和动作识别，中间通过版本化、带时间戳的标准事件协议连接。

体验上，玩家应当能够快速完成摄像头检测和校准，清楚知道该做什么动作，并得到即时、公平、可理解的反馈。

工程上，项目应当具备可观测、可回放、可测试、可扩展和可打包能力。

**推荐实施策略：先输入闭环，再动作质量；先单人稳定，再双人扩展；先美术规范，再批量生产；先目标设备验证，再做产品发布。**

---

# 附录 A：可选 HTML 架构示意图

如需在浏览器中查看更直观的架构图，可将下面内容保存为 `dongzuogame-architecture.html`。它不依赖外部 JS 库，可离线打开。

```html
<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>dongzuogame V2 Architecture</title>
<style>
  * { box-sizing: border-box; }
  body { margin:0; padding:32px; background:#101827; color:#eef4ff;
         font-family:system-ui,-apple-system,"Segoe UI",sans-serif; }
  main { max-width:900px; margin:auto; }
  h1 { margin:0 0 8px; font-size:28px; }
  p { color:#aab8ce; line-height:1.6; }
  .stack { display:grid; gap:12px; margin-top:24px; }
  .layer { padding:18px 20px; border:1px solid #ffffff25; border-radius:14px;
           background:#1c2940; box-shadow:0 8px 24px #0003; }
  .layer h2 { margin:0 0 8px; font-size:18px; }
  .layer p { margin:0; font-size:14px; }
  .blue { border-left:5px solid #60a5fa; }
  .green { border-left:5px solid #34d399; }
  .amber { border-left:5px solid #fbbf24; }
  .purple { border-left:5px solid #a78bfa; }
  .gray { border-left:5px solid #94a3b8; }
  .arrow { text-align:center; color:#9fb2cc; font-size:22px; line-height:1; }
  .foot { margin-top:20px; padding:14px; border-radius:10px;
          background:#0b1220; color:#aab8ce; font-size:13px; }
  @media(max-width:600px) { body { padding:18px; } h1 { font-size:22px; } }
</style>
</head>
<body>
<main>
  <h1>dongzuogame V2 · System Architecture</h1>
  <p>感知端与游戏端分离，以标准化 ActionEvent 作为系统边界。</p>
  <section class="stack">
    <div class="layer blue">
      <h2>Presentation Layer · Godot</h2>
      <p>RunnerView · RhythmView · Avatar · HUD · FX · Audio Feedback</p>
    </div>
    <div class="arrow">↕</div>
    <div class="layer green">
      <h2>Game Logic Layer · Godot</h2>
      <p>MatchController · PlayerSession · JudgementSystem · Score · Beat Clock</p>
    </div>
    <div class="arrow">↕ ActionEvent</div>
    <div class="layer amber">
      <h2>Input Layer · Godot</h2>
      <p>InputRouter · Protocol Validation · Event Deduplication · Player Mapping</p>
    </div>
    <div class="arrow">↕ localhost UDP / versioned JSON</div>
    <div class="layer purple">
      <h2>Perception Layer · Python</h2>
      <p>OpenCV Camera → MediaPipe Pose → Player Tracking → Features → Action State Machine</p>
    </div>
    <div class="layer gray">
      <h2>Infrastructure</h2>
      <p>Clock Sync · Settings · Logging · Diagnostics · Process Lifecycle · Save Data</p>
    </div>
  </section>
  <div class="foot">核心原则：游戏端不依赖姿态估计细节；感知端不直接控制游戏场景。动作事件携带稳定玩家 ID、事件时间、序号与置信度。</div>
</main>
</body>
</html>
```

# 附录 B：建议新增的项目文档

建议在仓库 `docs/` 中维护：

```text
docs/
├── architecture/
│   ├── system-overview.md
│   ├── godot-modules.md
│   ├── perception-pipeline.md
│   └── process-lifecycle.md
├── protocol/
│   ├── action-event-v2.md
│   ├── status-message.md
│   └── clock-sync.md
├── perception/
│   ├── action-definitions.md
│   ├── calibration.md
│   ├── player-tracking.md
│   └── test-dataset.md
├── art/
│   ├── art-bible.md
│   ├── character-guidelines.md
│   ├── hud-guidelines.md
│   └── asset-licenses.md
└── qa/
    ├── test-plan.md
    ├── performance-baseline.md
    └── release-checklist.md
```

---

**文档结束**
