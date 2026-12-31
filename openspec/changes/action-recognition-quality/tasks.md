# Tasks

## 1. 感知端：可见度接入与校准基线

- [ ] 1.1 推理路径取出每点 visibility（legacy solutions 与 Tasks PoseLandmarker 两条路径），以 `detection["vis"]` 传给 `PlayerTracker` → `ActionDetector.update(feat, t, vis)`；无 `vis` 的输入视为全 1.0。验证：`mediapipe_source.py --selftest` 既有用例通过，且新增「无 vis 视为 1.0」用例通过
- [ ] 1.2 校准采样跳过可见度不足帧；有效样本 ≥ 15 才完成校准（否则保持 `calibrating`）；基线新增 `shoulder_width`、`arm_reach_left/right`、`knee_angle_baseline`、`calibration_quality`；`debug_metrics` 增加 `cal_quality`。验证：新增 selftest 用例（弱可见度不完成校准 / 正常 2 秒完成并含新字段）通过
- [ ] 1.3 可见度门控：按动作关键关节集合取最小可见度，`VIS_MIN=0.5` 以下不触发该动作。验证：selftest 新增「低可见度不触发」「可见度恢复后正常触发」用例通过

## 2. 感知端：动作状态机

- [ ] 2.1 新增 `ActionStateMachine` 与每动作配置，重构 SQUAT / JUMP / RAISE_* / HAND_*_UP / HAND_*_DOWN / BALANCE / HIGH_KNEE / PUNCH；保持现有阈值、冷却与触发时刻不变。验证：既有 selftest 触发用例全部通过，新增「持续满足条件时只发一次」用例通过
- [ ] 2.2 STEP 与 PAUSE 状态化（STEP：LIFTED → LANDED / 超时取消 / 双脚同抬取消；PAUSE：HOLDING → 保持达成 / 中断取消）。验证：selftest 新增「未落地不触发」「PAUSE 中断不触发」「正常路径与现状一致」用例通过

## 3. 感知端：事件质量字段

- [ ] 3.1 事件生成处写入 `confidence`（margin × (0.5 + 0.5×visibility)）、`phase`、`quality {visibility, stability}`、`source`；`run_camera` 发送前补 `source="camera"`，保留 `event_id/src_seq/t_event/player_id` 不变。验证：`--selftest` 断言字段存在、数值 0~1、confidence 随裕度单调
- [ ] 3.2 `simulator.py` 事件补 `confidence` / `quality` / `source="simulator"`（保留旧字段）。验证：模拟器输出含新字段（selftest 或手工运行观察）
- [ ] 3.3 更新 `fitness-platform/docs/perception-protocol.md`：事件新字段、phase 语义、缺省约定、校准基线新增字段。验证：文档描述与 `--selftest` 断言一致

## 4. 游戏端：解析与展示

- [ ] 4.1 `perception_client.gd` 解析并钳制 `confidence/phase/quality/source`，缺失给默认（1.0 / completed / 1.0 / unknown），暴露 `last_event_confidence`、`last_event_phase`、`last_event_quality`、`last_event_source`；`action_event` 信号签名不变。验证：`tools/perception_selftest.gd` 新增用例（新字段 / 越界钳制 / 缺失缺省）通过
- [ ] 4.2 `camera_check.gd` 最近事件显示置信度、阶段与可见度（不新增页面）。验证：`godot --headless --path . --script res://tools/arch_selftest.gd` 与 `godot-check` 0 错误；真机验证页截图可读到三项

## 5. 回归与集成

- [ ] 5.1 全部 headless 自检（rules / arch / palette / perception / bounce / ball_bounce）+ 感知 `--selftest` + `godot-check` 通过。验证：记录各命令输出结论
- [ ] 5.2 真摄像头端到端：启动游戏与感知，在摄像头验证页做动作，观察到 confidence/phase/visibility 展示，且事件触发次数与修改前一致（同一组动作对比）。验证：截图与事件计数记录
- [ ] 5.3 新旧兼容：旧发送端（不含新字段）与新游戏端配合时事件照常派发并取缺省值；新感知端与只读旧字段的消费方配合无异常。验证：selftest 用例或手工联调记录

## Workflow follow-up

- 审阅通过后归档本 change，并把 delta 同步进 `openspec/specs/action-quality/spec.md`。
