# Spec Delta

## Purpose

律动第一视角左下角的动作预览面板：在摄像头已识别到人时优先显示真实骨骼，
仅在无真实数据时回退为模拟骨架（「演示」），让玩家一眼确认识别是否生效以及动作是否被正确识别。

## ADDED Requirements

### Requirement: 预览面板优先显示真实骨骼

在律动第一视角（view_mode = fp）且感知状态为 `tracking` 时，
若该玩家的 debug 骨骼数据在 0.5 秒内到达，预览面板 MUST 用真实 13 点骨架绘制，
且 MUST 镜像显示（与面对镜子一致）、按画面宽高比还原并按包围盒居中自适应缩放。

#### Scenario: 检测到人且数据新鲜
- **WHEN** 玩家进入律动第一视角且 `conn_state() == "tracking"`、`last_debug[0].at` 距今 ≤ 0.5 秒
- **THEN** 面板显示由真实骨骼点驱动的骨架，标题显示「真人」

#### Scenario: 数据过期或未检测到人
- **WHEN** `tracking` 但 debug 数据超过 0.5 秒未更新
- **THEN** 面板回退为模拟骨架，标题显示「演示」

### Requirement: 面板可见性与既有行为保持不变

预览面板 MUST 仅在律动第一视角且 `tracking` 时可见，未连接/未检测到时隐藏；
回退的模拟骨架 MUST 保留原有待机摆动与领舞动作演示。

#### Scenario: 未检测到人时隐藏
- **WHEN** 感知状态不是 `tracking`
- **THEN** `preview_panel.visible` 为 false

#### Scenario: 暂停时预览不冻结
- **WHEN** 游戏处于暂停状态且在第一视角
- **THEN** 预览面板仍每帧刷新（待机摆动继续，不播动作姿势）
