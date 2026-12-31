# Spec Delta

## Purpose

篮球运球界面改用摄像头骨骼点绘制人影并与发光篮球叠加显示，计数与状态不变。

## ADDED Requirements

### Requirement: 骨骼人影

游戏端 MUST 使用 `last_debug` 的 13 点骨骼绘制人影（躯干多边形、粗四肢、头、骨架线、关节），
MUST 镜像映射并与篮球共用同一画面矩形；数据过期（>0.6s）MUST 不绘制。

#### Scenario: 收到骨骼数据
- **WHEN** `last_debug[0].points` 新鲜且 13 点齐全
- **THEN** 画面上出现发光人影与骨架线

#### Scenario: 无骨骼数据
- **WHEN** 感知数据缺失或过期
- **THEN** 不画人影，界面其它元素正常

### Requirement: 发光篮球与即时反馈

有新鲜球检测（conf≥0.5、≤0.35s）时 MUST 在球位置画发光圈与置信度；
进行中 MUST 在手腕位置画即时高亮点。

#### Scenario: 检测到球
- **WHEN** `last_ball` 新鲜且置信度达标
- **THEN** 球位置出现橙色光晕 + 黄圈 + `球 0.xx`

### Requirement: 不再显示实拍视频流

篮球界面 MUST NOT 依赖实拍画面流；感知端实拍流 MUST 默认关闭，可用 `--video-stream` 手动开启。

#### Scenario: 默认运行
- **WHEN** 启动感知端不带参数
- **THEN** 不启动视频线程，只发 v2 骨骼/事件帧
