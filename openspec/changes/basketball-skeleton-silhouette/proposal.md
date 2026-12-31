# Proposal

## Why

篮球「实拍」版用视频帧 + 自拍分割人影，效果不好（分割边缘糊、画面发暗、占 CPU）。
用户要求：改用摄像头验证页那套 13 点骨骼，蒙上一层人影；篮球一起显示，计数继续。

## What Changes

- `basketball.gd`：不再显示视频帧。改为从 `perception.last_debug.points`（13 点骨骼，
  与 `camera_check.gd` 同一套点）画「发光人影」：躯干四边形 + 粗四肢（圆头胶囊）+ 头部圆
  + 骨架线（左青/右粉/中白）+ 关节；不再使用视频 UDP 流（删掉 9528 接收与 `ImageTexture` 解码）。
- 骨骼与篮球用**同一镜像映射**（`_cam_rect()`：按 `debug.aspect` 等比 fit 到屏幕）。
- **计数主判据改为球落地**：新增 `logic/ball_bounce_detector.gd`——球心 y 从最高点快速下落
  ≥ 落差阈值 = 一次拍球（球落地是明确的物理事件）；左右手由「球靠近哪只手腕」判定。
  手腕检测（`bounce_detector.gd`）降级为辅助信号（只做手部高亮）。
  依据：实测手臂运动在手腕信号上与拍球同量级（峰值速度 2~5/s），无法可靠区分。
- 球检测增强：阈值放宽（H 3~32 / S 70+）、圆度 0.45、长宽比 0.6~1.7、**上一帧位置追踪**
  （多候选时优先选离上一帧近的，避免锁到背景橙色物体）。
- 感知端实拍流默认关闭，改成 `--video-stream` 手动开启（不再需要喂画面，省 CPU）。
- 状态阶梯（热身→达标→进阶→大师）、10 个一档、结算/存档不变。

## Capabilities

### New Capabilities

- `basketball-skeleton-view`: 篮球界面用骨骼点画人影并叠加发光篮球。

### Modified Capabilities

（无）

## Impact

- `godot-runner/basketball.gd`（重写绘制部分）
- `fitness-platform/perception/mediapipe_source.py`（`--no-video` → `--video-stream`，默认关）
- 复用 `last_debug.points`、`last_ball`、`bounce_detector.gd`、`camera_check.gd` 的骨骼配色。
