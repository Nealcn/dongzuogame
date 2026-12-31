# Tasks

## 1. 检测与逻辑

- [x] 1.1 新增 `logic/bounce_detector.gd`（手腕下压→回弹检测，纯逻辑）
- [x] 1.2 新增 `tools/bounce_selftest.gd`（合成波形：下压回弹算、小幅不算、冷却/复位）

## 2. 场景

- [x] 2.1 新增 `basketball.gd` / `basketball.tscn`（ready→countin(4拍)→play→result + 暂停）
- [x] 2.2 谱面按拍点给左/右手提示；下拍判定 Perfect/Good/Miss、分数/连击/命中率
- [x] 2.3 2D 霓虹界面：球、手提示、检测计数、BGM/音效、摄像状态胶囊
- [x] 2.4 暂停与鼠标/键盘/手势输入（仅菜单）

## 3. 入口与存档

- [x] 3.1 首页篮球卡解锁并指向新场景
- [x] 3.2 `ProfileStore` 新增 `best_basketball`

## 4. 验证

- [x] 4.1 自检 + godot-check 通过；截图（准备/进行/结算）
- [x] 4.2 模拟器喂骨骼跑一遍，确认计数/判定有反应
