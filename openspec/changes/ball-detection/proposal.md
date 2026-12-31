# Proposal

## Why

篮球运球玩法目前只识别手腕「下压→回弹」，看不到真正的球：空手动作也会被算作拍球，
也无法判断球在哪里。需要在感知端增加球检测（最小可用方案：橙色圆检测），
先把「是否看到球」反馈到游戏里，再决定是否改用球的弹跳做判定。

## What Changes

- 感知端 `mediapipe_source.py` 新增 `detect_ball()`：OpenCV HSV 橙色阈值 + 圆度/长宽比筛选，
  输出归一化的球位置（x、y）、半径 r、置信度 conf；通过 v2 帧新增顶层字段 `"ball"` 传输
  （`{}` 表示本帧没检测到）。可用 `--no-ball` 关闭。
- 游戏端 `PerceptionClient` 解析 `ball` 字段，暴露 `last_ball` / `last_ball_at`（带新鲜度判断）。
- 篮球运球（`basketball.gd`）界面把检测到的球画成圆圈标记并显示「球检测：有/无」。
  本变更**不改**判定逻辑（仍用手腕下拍），仅显示。
- 自检：`--selftest` 增加合成橙圆的检测/无误报检查。

## Capabilities

### New Capabilities

- `ball-detection`: 感知端的球检测输出（位置/半径/置信度）与游戏端展示。

### Modified Capabilities

（无；篮球运球界面上的球标记属于本能力 `ball-detection` 的展示要求）

## Impact

- `fitness-platform/perception/mediapipe_source.py`：`detect_ball`、`build_frame_v2` 的 `ball` 字段、
  `--no-ball` 参数。
- `godot-runner/perception_client.gd`：解析 `last_ball`。
- `godot-runner/basketball.gd`：绘制球检测标记与状态文字。
- 不改判定与存档。
