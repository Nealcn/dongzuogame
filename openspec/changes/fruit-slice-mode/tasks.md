# Tasks

## 1. 核心场景

- [x] 1.1 新增 `fruit_slice.gd` / `fruit_slice.tscn`：状态机 ready→countin→play→result（+暂停）
- [x] 1.2 目标按拍点生成（复用 RhythmData / ChartGenerator 的节拍与 BPM）
- [x] 1.3 目标抛物线飞行、10 心 + 120s 倒计时、炸弹 12%
- [x] 1.4 手腕轨迹切片判定（`last_debug` 13 点中的 5/6，线段-圆 + 速度门槛）
- [x] 1.5 切开效果（半片 + 粒子）、计分/连击、漏切与炸弹扣心
- [x] 1.6 BGM/音效、摄像状态胶囊、暂停

## 2. 界面与入口

- [x] 2.1 准备页：选歌/难度/最佳成绩/提示；结算页：分数/最高连击/剩余心
- [x] 2.2 首页滚轮新增「切水果」入口与封面图形（motif 4）
- [x] 2.3 `ProfileStore` 新增 `best_fruit` 字段与存取
- [x] 2.4 鼠标/键盘/手势：准备页确认、结果再来一局/返回

## 3. 验证

- [x] 3.1 `--shot--shot-frame` 出图（准备/进行/结算可截图）
- [x] 3.2 自检 + godot-check 通过；首页与律动回归
