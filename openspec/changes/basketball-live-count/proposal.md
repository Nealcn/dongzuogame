# Proposal

## Why

篮球运球原本是「选曲 + 谱面 + Perfect/Good 判定」的跟拍玩法，画面是假的 2D 霓虹球。
用户改为**实拍**：直接显示摄像头看到的人和篮球（人用人影、篮球发光），统计拍球总数与左右手次数，
满 10 个给一个状态，低延迟优先。

## What Changes

- 感知端新增**独立视频线程**：最新帧 → 320×240 → 自拍分割人影（冷青剪影+描边辉光）→ JPEG → UDP 9528
  发最新帧，不排队；主循环只多一次 `frame.copy()+submit()`，pose/事件 30fps 路径不受影响。
  新增 `--no-video` / `--video-port` / `--video-fps`（默认 15）。
- `basketball.gd` 重写：全屏显示实拍画面（4:3 整幅、两边留黑）；球用 `last_ball` 画发光圈+置信度；
  手腕即时高亮（来自 pose，不依赖画面流）；**去掉选曲/谱面/Perfect-Good 判定/BGM**；
  计数改为纯计数：总数、左手、右手；每 10 个一档（热身→达标→进阶→大师），到位弹横幅+金边闪光+音效；
  Esc 暂停，B 结束并结算；Pause/Result 结算保存 `best_basketball`。
- 画面延迟显示在右下角（由画面包内时间戳算出），用于验证低延迟。

## Capabilities

### New Capabilities

- `basketball-live`: 篮球运球的实拍画面流（独立线程、最新帧）+ 计数/状态界面。

### Modified Capabilities

（无）

## Impact

- `fitness-platform/perception/mediapipe_source.py`：`VideoFeed`、`_style_scene`、`--no-video/--video-port/--video-fps`。
- `godot-runner/basketball.gd`：重写为实拍计数版。
- 复用 `PerceptionClient.last_ball`、`last_debug`、`logic/bounce_detector.gd`、`CameraStatus`、`UIStyle`、`ProfileStore.best_basketball`。
- 不改感知 v2 JSON 协议字段；视频走独立 UDP 端口（默认 9528）。
