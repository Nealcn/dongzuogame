# Spec Delta

## Purpose

切水果玩法：沿用音乐律动的曲目与霓虹第一视角界面，按拍点生成飞起的目标，
玩家用摄像头手腕轨迹挥切，在 2 分钟内用 10 颗心支撑一局。

## ADDED Requirements

### Requirement: 回合规则

每局 MUST 有 10 颗心与 120 秒倒计时；切到普通水果 MUST 加分并把连击 +1；
切到炸弹 MUST 扣 1 心、连击清零；水果落出屏幕 MUST 扣 1 心、连击清零。
心归 0 或倒计时到 0 MUST 结束回合进入结算。

#### Scenario: 切中水果
- **WHEN** 手腕轨迹扫过一个普通水果
- **THEN** 该水果被切开，分数增加且连击 +1

#### Scenario: 切到炸弹
- **WHEN** 手腕轨迹扫过一个炸弹
- **THEN** 扣 1 颗心、连击清零，炸弹消失

#### Scenario: 漏切水果
- **WHEN** 水果掉出屏幕底部未被切开
- **THEN** 扣 1 颗心、连击清零

#### Scenario: 结束
- **WHEN** 心数归 0 或 120 秒倒计时结束
- **THEN** 进入结算界面（分数/最高连击/剩余心数）

### Requirement: 手腕挥切输入

切片判定 MUST 使用游戏端收到的左右手腕图像坐标（`last_debug[0].points[5]` / `[6]`），
镜像后映射到屏幕；MUST 用相邻采样点的线段与目标圆做相交判定，并要求手腕移动速度达到阈值
（≥300 px/s）才算挥切。感知断开或未 tracking 时 MUST 不产生切片。

#### Scenario: 静止的手不切水果
- **WHEN** 手腕停在水果上不动
- **THEN** 水果不被切开

#### Scenario: 快速划过
- **WHEN** 手腕以足够速度的轨迹扫过水果
- **THEN** 水果被切开

### Requirement: 按拍点生成目标

目标 MUST 按所选曲目与难度的拍点（`ChartGenerator.generate()` 的 `beat_times`）生成，
MUST 跳过前 4 拍；同一拍 MUST 至多生成一个目标；炸弹出现概率约 12%。

#### Scenario: 拍点生成
- **WHEN** 回合进行到某个拍点
- **THEN** 生成一个目标并从屏幕下方飞起

### Requirement: 首页入口与存档

首页滚轮 MUST 增加「切水果」项并可进入 `res://fruit_slice.tscn`；
最佳分数 MUST 存进当前档案的 `best_fruit` 字段，结算后 MUST 记录一次运动。

#### Scenario: 首页进入
- **WHEN** 在首页滚轮选中「切水果」并确认
- **THEN** 进入切水果场景

#### Scenario: 最佳成绩
- **WHEN** 一局分数高于当前 `best_fruit.score`
- **THEN** 更新档案中的 `best_fruit.score`

### Requirement: 准备与结算界面

准备页 MUST 支持选歌、选难度、开始与返回；结算页 MUST 显示分数、最高连击与剩余心数，
并支持是继续再来一局还是返回准备页；界面 MUST 显示摄像状态。

#### Scenario: 准备页开始
- **WHEN** 在准备页按回车（或鼠标点击/双手上举）
- **THEN** 进入倒计时并开始回合
