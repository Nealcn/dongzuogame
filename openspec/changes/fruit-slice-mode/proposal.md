# Proposal

## Why

当前只有「体感跑酷」和「音乐律动跟练」两个可玩游戏。需要一个新的切水果玩法，
沿用音乐律动的霓虹第一视角界面与曲目 BPM，用摄像头手腕轨迹挥切目标，增加上手门槛低、
观赏性强的新玩法。

## What Changes

- 新增切水果场景 `fruit_slice.tscn`（准备 → 倒计时 → 进行 → 结算）。
- 玩法：目标按歌曲拍点从下方飞起；玩家用摄像头左右手腕在画面里划过的轨迹切开目标。
- 规则：**10 颗心** + **2 分钟倒计时**；切到炸弹扣 1 心，漏切水果扣 1 心；
  心为 0 或时间到 → 结算。
- 视觉：沿用律动的霓虹黑底/青粉配色、左上分数/连击、倒计时、结算面板；摄像状态胶囊。
- 首页滚轮新增「切水果」入口（可玩项），曲目选择沿用 `data/rhythm_songs.json`
  与 `logic/chart_generator.gd` 的拍点与难度密度；先做单人。

## Capabilities

### New Capabilities

- `fruit-slice`: 切水果玩法的规则、输入映射（手腕轨迹切片）、回合状态与首页入口。

### Modified Capabilities

（无）

## Impact

- 新增 `godot-runner/fruit_slice.gd`、`fruit_slice.tscn`。
- `godot-runner/home.gd`：滚轮新增游戏项与封面图形。
- `godot-runner/core/profile_store.gd`：新增 `best_fruit` 最佳成绩存档字段。
- 复用: `PerceptionClient.last_debug`（左右腕点 5/6）、`RhythmData`、`ChartGenerator`、
  `CameraStatus`、`UIStyle`、音效资源；不改感知协议。
