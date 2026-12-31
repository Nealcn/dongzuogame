# Design

## Context

见 proposal.md - Why 的现状盘点。与本设计直接相关的现状：

- `mediapipe_source.py` 的 `ActionDetector`（约 L104-338）：校准时前 2 秒站立采样
  `{hip_y, ankle_y, torso, hip_cx, ankle_x/y, left_sign, stance_half}`；`edge(name, on, off, amp, cooldown)`
  处理 SQUAT / JUMP / BALANCE / HIGH_KNEE / HAND_*_DOWN / RAISE_*；`step_ep` 处理 STEP_1..4
  （抬脚→落脚，`STEP_MAX_AIR` 超时取消）；`pause_since/pause_fired` 处理 PAUSE（保持 0.8s）；
  PUNCH 用腕速阈值。`_fire` 只产出 `{"action", "amplitude"}`。
- `run_camera` 的推理由 `raw` 元组携带 world 点、髋 x、draw landmarks；`res.pose_landmarks` / Tasks
  的 `pl` 同时带每个点的 `visibility`，现状未使用。事件在发送前补 `event_id/src_seq/t_event/player_id`
  （L814-817）。
- 游戏端 `perception_client.gd::_handle_event`（L313-351）按 `event_id` 去重、时钟换算、钳制
  amplitude 后 emit `action_event(action, amp, t_event_game, pid)`；只读已知 key，多余字段被忽略。
  各玩法（rhythm / runner / fruit_slice / basketball / home / camera_check）直接连该信号。
- 测试：`mediapipe_source.py --selftest`（合成帧 + 检测器用例 + 协议用例）、
  `godot-runner/tools/perception_selftest.gd`。

## Goals / Non-Goals

**Goals:**
- 每动作状态机（迟滞、冷却、超时/取消），触发时刻与次数与现有实现一致。
- 事件质量字段（confidence / phase / quality / source）与关键点可见度门控。
- 校准基线扩展与校准质量；Godot 解析/钳制/缺省与验证页展示；测试覆盖。

**Non-Goals:**
- 不改现有阈值、冷却、判定窗口与事件触发点（调优留待真人数据）。
- 不新增动作类型；不改玩家身份跟踪；不改 `InputRouter` 与玩法判定；不做回放测试集；不升协议 `v`。

## Decisions

### D1 状态机：通用结构 + 每动作配置，保留触发点

新增 `ActionStateMachine`（纯 Python，状态/进入退出条件/冷却/超时/phase）。各动作改为配置化状态机，
**只在原 `_fire` 调用会发生的那个瞬间 emit 一次**，保持 `event_id` 语义不变：

| 动作 | 状态流转（简化） | 触发时刻 | phase |
|---|---|---|---|
| SQUAT | IDLE → CROUCHED（进入）→ IDLE（`hips_y > -0.06` 迟滞退出） | 进入 CROUCHED | started |
| JUMP | IDLE → AIRBORNE（`ankle_lift>0.06 && hips_y>0.04`）→ IDLE（`ankle_lift<0.02`） | 进入 AIRBORNE | started |
| RAISE_* / HAND_*_UP / HAND_*_DOWN | IDLE → ACTIVE（象限/阈值进入）→ IDLE（回落/迟滞退出） | 进入 ACTIVE | started |
| BALANCE | IDLE → ACTIVE（单脚离地）→ IDLE | 进入 ACTIVE | started |
| HIGH_KNEE | IDLE → ACTIVE（大腿前抬 >55°）→ IDLE（<25°） | 进入 ACTIVE | started |
| PUNCH | 腕速阈值边沿（保持现状） | 越过阈值 | peak |
| STEP_1..4 | IDLE → LIFTED（抬脚）→ LANDED（落脚触发）→ COOLDOWN；LIFTED 超 `STEP_MAX_AIR` 或双脚同抬 + 髋升 → 取消 | 落脚 | completed |
| PAUSE | IDLE → HOLDING（双腕交叉且静止）→ 保持 0.8s 触发 → COOLDOWN；中断回 IDLE | 保持达成 | completed |

冷却沿用现值（默认 0.5；HAND/STEP 0.30；PAUSE 1.0）。`edge()` 里的 on/off 条件即进入/退出条件。
**不改阈值常量**，因此同一输入序列的事件序列与现状一致；用现有 `--selftest` 的合成帧用例回归，
并新增「同序列不多发事件」用例。

### D2 可见度接入

- 推理阶段把每点 `visibility` 取出（旧 solutions 路径 `res.pose_landmarks.landmark[i].visibility`，
  Tasks 路径 `pl[i].visibility`），作为 `detection["vis"]`（33 个 float）随检测传给
  `PlayerTracker` → `ActionDetector.update(feat, t, vis)`；`landmarks_to_pose` 保持纯数学不改签名。
- 每动作定义关键关节集合：SQUAT/JUMP/STEP/BALANCE/HIGH_KNEE 用髋-膝-踝；HAND/RAISE/PUNCH 用肩-肘-腕；
  PAUSE 用双腕。门限 `VIS_MIN = 0.5`（类常量，可后续调）。
- 门控：关键关节最小可见度 < `VIS_MIN` 时该动作不触发（不进入触发状态，不产生事件）。
- 校准采样：可见度均值 < `VIS_MIN` 的帧不加入样本。
- 无 `vis` 输入（模拟器/旧发送端/单测未传）→ 视为全 1.0，不门控。

### D3 置信度、质量与 source

- `confidence = clamp01(margin × (0.5 + 0.5 × visibility))`，`margin` 为该动作主判据相对阈值的归一化裕度：
  SQUAT `(-hips_y-0.18)/0.27`、JUMP `(ankle_lift-0.06)/0.12`、RAISE `(above-0.25)/0.35`、
  HAND_UP `min((above-0.10s)/0.25s, (lat-0.20s)/0.30s)`、HAND_DOWN `(lat-0.36s)/0.30s`、
  BALANCE `(lift-0.15)/0.20`、HIGH_KNEE `(thigh-55)/30`、STEP `(peak-0.07)/0.10`、PUNCH `(vz-1.6)/3.5`；
  PAUSE 取静止裕度（速度越低于 0.9 m/s 越高）。
- `quality.visibility` = 关键关节最小可见度（0~1）；`quality.stability` = `clamp01(1 - jitter/span)`，
  jitter 为最近 3~5 帧主判据的平均绝对变化，样本不足按 1.0。数值统一 round 到 2 位。
- `phase` 按 D1 表；`source` 由发送端写入：`run_camera` 为 `"camera"`、`simulator.py` 为 `"simulator"`；
  无该字段时游戏端视为 `"unknown"`。
- 事件在发送前由 `run_camera` 追加 `confidence/phase/quality/source`（与 `event_id` 等同一处），
  `_fire` 增加可选参数或返回事件 dict（实现细节在 tasks 中定）。

### D4 校准基线扩展

- 基线新增：`shoulder_width`（校准期肩宽，模型空间 x 差）、`arm_reach_left/right`（肩→腕距离）、
  `knee_angle_baseline`（膝角均值）、`calibration_quality`（有效样本的平均可见度）。
- 样本门槛：可见度均值 < `VIS_MIN` 的帧跳过；有效样本 < 15 时即使满 2 秒也不完成校准，
  `calib_progress` 保持 < 1，状态维持 `calibrating`（防弱光下产生坏基线）。
- `debug_metrics` 增加 `cal_quality`；不改变已有 metrics 键与含义。

### D5 游戏端解析与缺省

- `_handle_event` 额外读取（缺失/类型错时用默认）：`confidence`→`last_event_confidence`（钳 0~1，缺省 1.0）、
  `phase`→`last_event_phase`（≤16 字符，缺省 `"completed"`）、`quality`→`last_event_quality`
  （`visibility`/`stability` 钳 0~1，缺省 1.0）、`source`→`last_event_source`（缺省 `"unknown"`）。
- `action_event` 信号签名不变——各玩法零改动。是否按 confidence 过滤由后续设置项决定，现默认不过滤。
- `camera_check.gd` 的最近事件行加置信度/阶段（与 visibility），不新增页面。
- 取默认 1.0 而非 0：缺失表示"发送端未提供"，不应把老感知端/模拟器事件降级；过滤阈值由使用方设定。

### D6 模拟器与测试

- `simulator.py` 的事件补 `confidence`（由 amplitude 推导）、`quality`、`source: "simulator"`；保留旧字段。
- `mediapipe_source.py --selftest` 增加：confidence 随裕度单调、低可见度不触发、状态机不重复/超时取消、
  基线新增字段与校准质量、协议字段存在与范围；既有用例保持通过。
- `perception_selftest.gd` 增加：新字段解析/钳制/缺省兼容，信号签名不变。
- 全部既有自检（rules / arch / palette / perception / bounce / ball_bounce）+ `godot-check` 保持通过。

## Risks / Trade-offs

- [重构回归] → 保持阈值/冷却/触发时刻不变；用现有合成帧用例 + 新增"不多发事件"用例回归；小步提交。
- [可见度不可用] → 无 vis 视为 1.0，不门控；旧发送端不受影响。
- [confidence 是启发式裕度，不是标定概率] → 文档明确它是相对质量；过滤阈值待真人数据调。
- [额外 CPU] → 纯 Python 标量运算、每帧 O(动作数)；对照 `infer_ms` 改动前后无明显上升（协议 stats 可观测）。
- [弱光下校准变慢] → 进度仍在、状态仍 `calibrating`；有效样本门槛 15 帧（约 0.5 秒@30fps）不至于拖太久；
  若长期可见度低应提示（沿用现有摄像头状态）。
- [phase 语义] → 本轮只作信息字段，游戏不消费；后续若按 phase 分事件须单独升级协议。

## Migration Plan

- 纯增量字段：新感知端 + 旧游戏（只读已知 key）无影响；新游戏 + 旧感知端/模拟器走缺省值。
- 无存档/设置结构变化；基线只在内存中。
- 回滚：revert 本次提交即可；不需要数据迁移。

## Open Questions

- 游戏侧是否、按什么阈值用 confidence 过滤事件（产品决策，默认不过滤）。
- 是否要把 started/peak/completed 拆成多次事件（当前保持单事件契约，待玩法需要）。
