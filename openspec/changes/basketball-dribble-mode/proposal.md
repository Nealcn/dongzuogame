# Proposal

## Why

首页的「篮球运球」还是锁定占位，而摄像头对「运球下拍」这类手腕上下压动作的检测还没有被验证过。
需要一个能玩的跟拍运球玩法，把检测结果（拍中/没拍中）直接反馈到屏幕上。

## What Changes

- 新增 `basketball.tscn` / `basketball.gd`：跟拍运球玩法
  （准备 → 倒计时 → 进行 → 结算）。
- 玩法：按所选曲目/难度的拍点，逐个提示用**左手或右手**下拍（来自身份侧）；
  摄像头手腕图像 y 的「下压 → 回弹」被识别为一次拍球；拍中 → 判定 Perfect/Good 加分，
  过窗未拍 → Miss。
- 界面沿用切水果的霓虹风格（2D 自绘）：球、手提示、检测计数（左/右）、分数/连击、
  摄像机状态胶囊；开局 4 拍倒计时。
- 首页解锁「篮球运球」卡片并指向新场景；档案新增 `best_basketball`。
- 新增纯逻辑 `logic/bounce_detector.gd`（手腕下拍检测）+ 自检脚本。

## Capabilities

### New Capabilities

- `basketball-dribble`: 跟拍运球玩法的规则、手腕下压检测与判定、界面与首页入口。

### Modified Capabilities

（无）

## Impact

- 新增 `godot-runner/basketball.gd`、`basketball.tscn`、`logic/bounce_detector.gd`、
  `tools/bounce_selftest.gd`。
- `godot-runner/home.gd`：解锁篮球卡（scene 指向 + best 展示）。
- `godot-runner/core/profile_store.gd`：`best_basketball` 字段。
- 复用 `PerceptionClient.last_debug`、`RhythmData`、`ChartGenerator`、`rhythm_judgement` 常量、
  `CameraStatus`、`UIStyle`、律动 BGM；不改感知协议。
