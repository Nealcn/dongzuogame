# Spec Delta

## Purpose

跟拍运球玩法：按音乐拍点提示用左手或右手下拍球，游戏从摄像头手腕的上下运动检测“下拍”，
并给出 Perfect/Good/Miss 判定，用于检验运球动作的识别效果。

## ADDED Requirements

### Requirement: 跟拍运球回合

准备页 MUST 支持选曲与难度；倒计时 MUST 为 4 拍；进行中 MUST 依据
`ChartGenerator.generate(song, diff)` 的谱面按时间给出「左手 / 右手」提示
（若 step_1/step_2/hand_lu/hand_ld 对应左手，step_3/step_4/hand_ru/hand_rd 对应右手）。
判定 MUST 使用 `rhythm_judgement` 的窗口（Perfect ±0.12s、Good ±0.28s）并给分/连击；
过窗未拍 MUST 记为 Miss 并清零连击。音乐结束 MUST 进入结算。

#### Scenario: 按提示手下拍命中
- **WHEN** 当前提示为左手且玩家左手在判定窗内完成一次下拍
- **THEN** 该音符记为 Perfect（≤0.12s）或 Good（≤0.28s），分数与连击增加

#### Scenario: 过窗未拍
- **WHEN** 音符时间超过 0.28 秒仍没有对应手侧的下拍
- **THEN** 该音符记为 Miss，连击清零

#### Scenario: 游戏结束
- **WHEN** 歌曲时间到曲终
- **THEN** 进入结算界面并显示分数、命中率、最高连击

### Requirement: 手腕下拍检测

检测 MUST 使用游戏端收到的左右手腕图像 y（`last_debug[0].points[5]/[6]`）；
MUST 经平滑与幅度门限（按身体图像高度自适应）判定「下压 → 回弹」的一次下拍，
并有回弹复位与冷却；左右手 MUST 独立计数。检测为纯逻辑，MUST 可无头自检。

#### Scenario: 下压回弹算一次
- **WHEN** 手腕图像 y 从高点下压达到幅度门限后再回弹复位
- **THEN** 该手计一次下拍

#### Scenario: 小幅抖动不算
- **WHEN** 手腕 y 的变化小于幅度门限
- **THEN** 不产生下拍

### Requirement: 检测结果可见

进行中 MUST 显示左右手各自的下拍计数与命中/漏拍反馈；感知未连接或未 tracking 时
MUST 显示摄像状态且不产生判定。

#### Scenario: 计数显示
- **WHEN** 检测到一次左手下拍
- **THEN** 界面左手计数增加

### Requirement: 首页入口与存档

首页「篮球运球」MUST 解锁并可进入 `res://basketball.tscn`；
最佳分数 MUST 存入当前档案的 `best_basketball` 字段，结算后 MUST 记录一次运动。

#### Scenario: 首页进入篮球
- **WHEN** 在首页滚轮选中「篮球运球」并确认
- **THEN** 进入篮球运球场景
