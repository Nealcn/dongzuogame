# 感知层协议 v2

感知层（Python，摄像头/MediaPipe 或模拟器）→ 游戏层（Godot）单向数据流。
游戏只消费本协议，不关心数据来源；换游戏、换模型都不改协议。

## 传输

- UDP，`127.0.0.1:9527`（本机回环；感知与游戏同机运行）
- 回退传输：TCP 同端口、换行分隔 JSON（帧格式不变），用于 UDP 受限环境；模拟器 `--transport tcp`，Godot 客户端 `transport="tcp"`
- 一帧一个 UDP 包，UTF-8 JSON，无分片（单帧 < 2KB）
- 目标 30 fps；丢帧不重传，游戏用最新一帧（骨骼流天然容忍丢包）
- 事件随帧携带：默认只发 1 帧（`--event-repeat` 可调大防丢），游戏只按 `event_id` 去重，
  不用时间窗（120BPM 半拍 0.25s 的同动作连出不能被吞）。旧协议无 `event_id` 时游戏退回时间窗去重

## 帧格式

```json
{
  "v": 2,
  "t": 12345.678,
  "pose": {
    "hips_y": -0.21,
    "bones": {
      "leftUpperArm": [72.0, 0.0, 0.0],
      "rightUpperArm": [-95.0, 0.0, 0.0],
      "spine": [14.0, 0.0, 0.0]
    }
  },
  "seq": 1234,
  "events": [
    {"action": "SQUAT", "amplitude": 0.85, "confidence": 0.85, "phase": "started",
     "quality": {"visibility": 0.95, "stability": 0.9}, "source": "camera",
     "event_id": 42, "src_seq": 1234, "t_event": 12345.558, "player_id": 0}
  ]
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `v` | int | 协议版本，当前 2 |
| `t` | float | 感知层单调墙钟秒（time.monotonic），时钟对齐用；视频模式也必须是墙钟不是视频时间轴 |
| `seq` | int | 帧序号递增 |
| `events[].event_id` | int | 事件全局递增 ID，游戏端唯一去重依据 |
| `events[].src_seq` | int | 事件产生帧的 seq |
| `events[].t_event` | float | 动作判定时刻（感知单调时钟）。游戏端滑动窗口最小值估计两进程时钟偏移后换算到游戏时钟，判定按事件发生时刻而非到达帧（延迟补偿） |
| `pose.hips_y` | float | 髋部高度偏移，米；站立 0，下蹲为负，跳跃为正 |
| `pose.bones` | object | 标准骨骼名 → 欧拉角 `[x,y,z]`，度，相对 T-pose；未出现的骨骼视为 0 |
| `events` | array | 本帧触发的动作事件，可为空 |
| `events[].action` | string | 见动作表 |
| `events[].amplitude` | float | 动作幅度 0~1（蹲深/跳高/拳速归一化），影响动画强度与得分 |
| `events[].confidence` | float | 判定置信度 0~1（钳制）：刚过阈值约 0.5，随阈值裕度单调上升趋近 1，关键关节可见度低时打折。缺失时接收端按缺省处理（不据此丢弃） |
| `events[].phase` | string | `started`/`peak`/`completed`，标单事件的触发点性质（见下） |
| `events[].quality.visibility` | float | 该动作关键关节最小可见度 0~1；无可见度数据视为 1.0 |
| `events[].quality.stability` | float | 髋中心运动平稳度 0~1（抖动/跳变拉低）；模拟器恒 1.0 |
| `events[].source` | string | `camera`（真实感知）/ `simulator`（模拟器） |

## 标准骨骼名

与 Godot `avatar.gd` 的 `set_pose` 字典一致（17 根）：
`hips, spine, chest, neck, head, leftUpperArm, rightUpperArm, leftLowerArm,
rightLowerArm, leftHand, rightHand, leftUpperLeg, rightUpperLeg,
leftLowerLeg, rightLowerLeg, leftFoot, rightFoot`

角度约定（2026-12-29 实测标定，旧版符号反了已修正）：手臂下垂 ≈ upperArm.x=+72°，
举手过头 ≈ -95°；大腿前抬 upperLeg.x 为正（水平 +90°），膝盖弯曲 lowerLeg.x 为正；
躯干前倾 spine.x 为正，扭腰 spine.y。

`pose.dirs`（可选）：标准骨骼名 → 方向向量 `[x,y,z]`（模型空间 +X 人物左侧、
+Y 上、+Z 人物前方，肢体指向）。手臂优先用 dirs（欧拉角组合会互相抵消），
客户端在 set_pose 后逐骨骼 set_bone_direction。MediaPipe 感知端手臂走 dirs，
腿/躯干走 bones 欧拉角。

## 动作表

`SQUAT` 下蹲 · `JUMP` 跳跃 · `RAISE_LEFT` 左手举 · `RAISE_RIGHT` 右手举 · `PUNCH` 出拳 ·
`BALANCE` 单脚平衡 · `HIGH_KNEE` 高抬腿 · `TWIST` 扭腰 ·
`DODGE_LEFT` / `DODGE_RIGHT` 左右躲 · `DRIBBLE` 拍球（data 带 hand/height，M2 扩展）

律动八动作（2026-12-30 感知端补齐，阈值待真人验证）：
`STEP_1` 踏左外 · `STEP_2` 踏左内 · `STEP_3` 踏右内 · `STEP_4` 踏右外
（抬脚-落脚判定，落点横向分区触发，左脚只出 1/2、右脚只出 3/4）·
`HAND_LEFT_UP` 左上 · `HAND_LEFT_DOWN` 左下 · `HAND_RIGHT_UP` 右上 ·
`HAND_RIGHT_DOWN` 右下（手腕相对肩/髋中线的象限判定，须离中线足够远）。
上举只发一个事件：斜上伸手进上方位象限发 `HAND_*_UP`（取代 `RAISE_*`，
防律动里两者映射同一动作时双触发）；贴近中线直举仍发 `RAISE_*`。

## 协议 v2（双人，2026-12-30）
帧顶层新增 `players[]`，每元素 `{id, status, calib, pose, events}`：
`id` 0=P1（左）1=P2（右）；`status` = absent/calibrating/tracking/lost；
`calib` 校准进度 0~1；事件带 `player_id`。顶层另有 `swapped`（双人换位提示）、
`stats {fps, infer_ms, drop}`。顶层 `pose/events` 保留 P1 内容兼容 v1 客户端；
v1 帧（无 players）游戏端包装为单玩家。感知端 `--players 2` 用 MediaPipe
Tasks PoseLandmarker（num_poses=2，需 pose_landmarker.task 模型文件），
髋中心最近邻+速度预测保持身份。新增动作 `PAUSE`（双腕胸前交叉保持 0.5s）。

## 实现

- 发送端参考：`perception/simulator.py`（模拟器）；真实感知端替换骨骼来源即可
- 接收端参考：Godot `perception_client.gd`（UDP 监听 → avatar.set_pose + 事件信号）

## 验证页 debug 数据（2026-12-30）
每玩家可选 `debug {points, metrics}`：points 为 13 个骨骼图像归一化坐标
（鼻/肩肘腕/髋膝踝，顺序 DEBUG_IDX），只传骨骼点不传画面流；
metrics 为阈值指标（hips_y/knee_*/wrist_*/ankle_*/thigh_*，米/度，
相对校准基线）。游戏端 `camera_check.tscn` 骨骼叠加+计数+阈值条消费，
解析逐项校验钳制。模拟器同步合成 debug。

## 事件质量字段（2026-12-31，OpenSpec 1.1/1.6）

每动作仍只发**一个**事件（不发 started/peak/completed 三段，避免重复计分），
`phase` 只标触发点：阈值穿越类（SQUAT/JUMP/RAISE_*/HAND_*/BALANCE/HIGH_KNEE）
为 `started`；速度峰值类 PUNCH 为 `peak`；动作完成时刻触发的 STEP_1..4
（落脚）与 PAUSE（保持满 0.8s）为 `completed`。接收端不得假设三段齐全。

可见度门控：感知端按动作关键关节集合取最小 `visibility`，低于 0.5
（配置 `vis_min`）不触发该动作；可见度恢复且动作仍在进行时补发，
候选超过 3 秒（`candidate_timeout`）取消，须先复位。无可见度数据
（旧模型/模拟器）视为 1.0。校准同样跳过低可见帧，有效样本 ≥15 才完成。

校准基线字段（感知端内部 + `--calibration-file` 版本化保存，不随帧发送）：
`hip_y/ankle_y/torso/hip_cx/left_ankle_x/right_ankle_x/left_ankle_y/
right_ankle_y/left_sign/stance_half` 及新增 `shoulder_width`（肩宽，米）、
`arm_reach_left/right`（左右臂展，上臂+前臂段长和，米）、
`knee_angle_baseline`（站立膝角基线，度）、`calibration_quality`
（0~1，由样本可见度/样本数/躯干长稳定性合成）。验证页
`debug.metrics.cal_quality` 暴露校准质量分（未校准为 0）。
校准文件缺失/损坏/版本不兼容时回退默认重新校准，不应用未知字段。

阈值/冷却/滤波参数集中在 `perception/perception_config.json`
（`--config` 可指定其它文件，损坏回退代码内默认），改配置无需改代码。
`stats` 另带 `camera`（ready/timeout/unavailable/ended）供诊断。
