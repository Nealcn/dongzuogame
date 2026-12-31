# Design

## Context

- `camera_check.gd` 用 `perception.last_debug[0].points`（13 点图像归一化坐标：鼻 0、
  左/右肩 1/2、肘 3/4、腕 5/6、髋 7/8、膝 9/10、踝 11/12）画验证页骨架，带
  `aspect` 与自动 fit。
- 实拍版 `basketball.gd` 显示视频帧 + 感知端分割的人影；用户反馈效果不好。

## Goals / Non-Goals

**Goals:**
- 用 13 点骨骼画「人影」（躯干 + 四肢 + 头 + 骨架线），冷青发光风格；
- 球（`last_ball`）发光圈叠加；两者同一镜像映射；
- 保持计数与状态逻辑；去掉视频流，降低 CPU/延迟。

**Non-Goals:**
- 不改 `last_debug`/协议字段；不做分割模型；不改计数算法。

## Decisions

- **映射**：`_cam_rect()` 用 `debug.aspect`（默认 4:3）把摄像头画面等比 fit 到屏幕；
  `_to_screen(nx, ny)` = `rect.position + ((1-nx)*w, ny*h)`（镜像，与 camera_check 一致）。
- **人影图元**：`_draw_body()`：
  - 粗线：肩肘/肘腕/髋膝/膝踝（线宽按画面高度比例，先宽而淡再窄而实作辉光）；
  - 躯干：肩×2+髋×2 四边形；头：鼻点圆；关节：13 点小圆；
  - 骨架线：左青(0.62,0.88,1.0)、右粉(1.0,0.5,0.8)、中白，细线盖在人影上。
  - 数据过期（>0.6s）不画。
- **球**：`_draw_glow()` 保留：`last_ball` 新鲜且 conf≥0.5 → 橙色三层光晕 + 黄圈 + `球 0.xx`；
  映射用 `_frame_dst`（与骨骼同一 rect）。
- **手腕高亮**：保留（腕点在 `play` 时画青/粉点 + 命中闪环），即时反馈。
- **视频流**：`basketball.gd` 删除 `PacketPeerUDP @9528`、`_poll_video`、`Image.load_jpg_from_buffer`；
  感知端 `--video-stream` 默认 False（需要时手动加）。`VideoFeed` 代码保留备用。
- **状态/计数/结算**：不变（`BounceDetector` 左右手、总数、10 一档、best_basketball）。

## Risks / Trade-offs

- 骨骼点抖动会让轮廓略跳（MediaPipe 跟踪已平滑，可接受）；
- 没有真实画面，只有骨架人影——按用户要求；
- 人影是卡通剪影，不是精确人体轮廓；姿势靠 13 点驱动。
