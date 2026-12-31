# Tasks

## 1. 感知端

- [x] 1.1 `detect_ball(img)`（HSV 橙 + 圆度/长宽比，返回归一化 x/y/r/conf）
- [x] 1.2 `build_frame_v2` 增加 `ball` 顶层字段；每帧调用；`--no-ball` 开关
- [x] 1.3 `--selftest` 增加合成橙圆/空图/绿圆三项

## 2. 游戏端

- [x] 2.1 `PerceptionClient` 解析 `ball` → `last_ball` / `last_ball_at`（钳制+新鲜度）
- [x] 2.2 `basketball.gd` 画出球标记与「球 检测中/未检测到」

## 3. 验证

- [x] 3.1 `mediapipe_source --selftest` 通过
- [x] 3.2 rules/arch/palette/perception 自检 + godot-check 通过
- [x] 3.3 模拟器无 ball 字段时游戏不报错（`last_ball` 保持清空）
