# Design

## Context

- 现有律动 `rhythm.gd`（~1930 行）是 3D 第一视角霓虹隧道 + 4 方块/球音符 + 判定；
  跑酷 `runner3d.gd` 是 3D 跑酷。首页滚轮是手绘 `home.gd`。
- 感知端经 v2 UDP 帧给游戏 `debug.points`（13 个图像归一化点：鼻/肩/肘/腕/髋/膝/踝，
  序号 0..12；**左腕=5、右腕=6**）+ `aspect`，30fps；`PerceptionClient.last_debug[pid]` 可取。
- 曲目/难度/拍点已在 `data/rhythm_songs.json` + `RhythmData` + `ChartGenerator.generate()`
  （`sections` 含 spb、`beat_times` 全曲拍点），BGM 为 `res://assets/audio/rhythm_{song}_{diff}.ogg`。

## Goals / Non-Goals

**Goals:**
- 单人切水果：Ready（选歌选难度）→ 倒计时 → Play（2:00 / 10 心）→ Result。
- 目标按拍点生成（复用律动曲目/难度的 BPM 与拍点），双手腕轨迹挥切。
- 霓虹第一视角界面（复用配色/字体/摄像状态胶囊），首页滚轮新增入口。
- 最佳成绩存档案（新增 `best_fruit`），结算记一次运动。

**Non-Goals:**
- 不做双人、不做自定义歌曲导入、不做鼠标切水果。
- 不引入新感知事件/协议；切片在游戏端用 `last_debug` 的手腕点算。
- 不做 3D 物体的切开物理，只做 2D 半片 + 粒子。

## Decisions

- **新文件** `fruit_slice.gd`（extends Control，手绘 2D，沿用 home 的 `_draw` 风格与 UIStyle）
  + `fruit_slice.tscn`（Control + 脚本）。
- **坐标**：设计分辨率 1280x720；`_draw` 用 `size` 下的布局（窗口缩放由 stretch 处理）。
  手腕图像坐标 → 屏幕：`x=(1-nx)*size.x`（镜像），`y=ny*size.y`。
- **切片判定**：每帧读取 `last_debug[0]`，用 `at` 去重（同一帧只算一次）；
  左右腕各保留上一位置与「上一采样时间」，得到线段 A→B；对每个目标做
  线段-圆判定（`Geometry2D.get_closest_point_to_segment` 距离 ≤ 半径+10）；
  要求线段长度/间隔 ≥ 300 px/s，避免静止手误切。
- **生成**：`ChartGenerator.generate(song, diff)` 取 `beat_times`，跳过前 4 拍；
  按拍生成一个目标（简单难度隔拍生成），出现即从底部以抛物线飞出；
  炸弹概率 12%（连续 4 拍内不重复炸弹）。倒计时到 120s 或心归 0 → Result。
- **规则**：切水果 +（10 + 2×连击）分并把连击 +1；切炸弹 −1 心、连击清零、红闪；
  水果落出屏幕 −1 心、连击清零；心归 0 或 2 分钟到 → 结算。
- **声音**：切水果 `star`/`hit`，炸弹 `fail`，结算 `success`。
- **存档**：`ProfileStore` 增 `best_fruit: {"score": int}`（DEFAULTS/_normalize/读写函数），
  结算时 `record_session("fruit", 120, kcal)`（秒/千卡/次数累计；无独立分项计数）。
- **首页入口**：`GAMES` 追加 `["切水果", "挥动手臂切开飞起的目标\n别切到炸弹", 配色, false, 4, "res://fruit_slice.tscn"]`；
  `WHEEL` 变为 6 项 `[0, 1, 4, -1, 2, 3]`（跑酷/律动/切水果/更多/篮球/太极）；`_motif` 加 4 = 水果圆形。
- **操作**：←→ 选歌、↑↓ 难度、回车开始、Esc 返回（Ready）；游戏内 Esc 暂停/继续；
  Result：回车再来一局、Esc 回 Ready。手势导航复用 `GestureNav`（ready/result 激活）。
- **截屏自检参数**：`--shot=<path> --shot-frame=N`（与 rhythm 同款，便于验证页出图）。

## Risks / Trade-offs

- 手腕只有图像坐标、无深度：切片是 2D 屏幕空间判定，手远离镜头时抖动会误切 → 用速度门槛 +
  每帧一次；可后续加置信度/平滑。
- 2 分钟 × 约 1 拍 1 个目标 ≈ 150+ 对象，需对象池/上限（同屏上限 ~24）避免堆积。
- 与律动共用曲目但没有判定冷却；密度感觉需要实机调（先按拍，后续调参）。
- 档案/成就无新分项（只在总时长/次数里计）。
