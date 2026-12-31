# Tasks

> 已按主分支（2026-12-31）核对并删去已完成项；以下只列尚未实现的工作，按依赖排序。

## 1. 协议与事件质量

- [ ] 1.1 现有协议 v2 事件增加 `confidence`（0~1 钳制）、`phase`（`started`/`peak`/`completed`）、`quality {visibility, stability}`、`source`（`camera`/`simulator`）；`run_camera` 发送前写入，`simulator.py` 同步。验证：`mediapipe_source.py --selftest` 断言字段存在、范围合法、confidence 随裕度单调
- [ ] 1.2 接收端 `perception_client.gd`：有限越界 `confidence` 钳制，NaN/Infinity/类型错误丢弃并计协议错误；暴露 `last_event_confidence`/`last_event_phase`/`last_event_quality`/`last_event_source`；`action_event` 信号签名不变。验证：`tools/perception_selftest.gd` 新用例（新字段/钳制/缺失缺省）通过
- [ ] 1.3 接收端校验 `v`：未知主版本的事件不进入判定并计诊断。验证：`tools/perception_selftest.gd` 新增用例通过
- [ ] 1.4 接收端统计帧序号缺口/回退/重复并暴露诊断字段。验证：`tools/perception_selftest.gd` 新增用例通过
- [ ] 1.5 补畸形包 / 未知版本 / 感知进程重启测试。验证：`tools/perception_selftest.gd` 与 `tools/supervisor_crash_test.gd` 通过
- [ ] 1.6 更新 `fitness-platform/docs/perception-protocol.md`（新字段、phase 语义、缺省约定、校准基线字段）。验证：文档与 `--selftest` 断言一致

## 2. 感知端：可见度、状态机、模块化

- [ ] 2.1 接入 `visibility`（legacy solutions 与 Tasks 两条路径）→ `detection["vis"]` → `ActionDetector.update(feat, t, vis)`；无 vis 视为 1.0。验证：`--selftest` 既有用例通过，新增「无 vis 视为 1.0」用例通过
- [ ] 2.2 校准：跳过可见度不足的帧；有效样本 ≥ 15 才完成校准；基线增加 `shoulder_width`、`arm_reach_left/right`、`knee_angle_baseline`、`calibration_quality`；`debug.metrics` 暴露 `cal_quality`。验证：`--selftest` 新增「弱可见度不完成校准」「正常 2 秒完成并含新字段」用例通过
- [ ] 2.3 可见度门控：按动作关键关节集合取最小可见度，`VIS_MIN = 0.5` 以下不触发该动作。验证：`--selftest` 新增「低可见度不触发」「可见度恢复后触发」用例通过
- [ ] 2.4 每动作时序状态机（迟滞、冷却、超时/取消），**保持现有阈值、冷却与触发时刻/次数**；先 `SQUAT` / `JUMP`，再迁移其余动作。验证：既有 `--selftest` 触发用例全部通过 + 新增「持续满足只发一次」「超时取消」「触发时刻与迁移前一致」用例通过
- [ ] 2.5 动作阈值、冷却、滤波参数迁移到配置文件（阈值常量集中到一处）。验证：改配置无需改代码，`--selftest` 读取配置通过
- [ ] 2.6 摄像头采集封装为 CameraCapture（设备状态、读取超时、帧时间戳）。验证：`--selftest` 通过，`run_camera` 行为等价
- [ ] 2.7 MediaPipe 调用封装为 PoseEstimator，下游只拿项目内部 landmark 结构。验证：`--selftest` 通过，下游无 MediaPipe 对象泄漏

## 3. Godot：事件展示、输入收口、诊断指标

- [ ] 3.1 `camera_check.gd` 最近事件显示 `confidence` / `phase` / `visibility`（不新增页面）。验证：真机验证页截图可见，`godot-check` 0 错误
- [ ] 3.2 `InputRouter` 收口：律动 / 切水果 / 篮球 / 首页手势导航 / 摄像头验证页全部经 `InputRouter` 消费动作事件（`camera_check` 调试例外）。验证：`grep action_event.connect` 只剩路由与调试页，既有自检通过
- [ ] 3.3 `InputRouter` 增加事件字段校验、会话状态过滤与可配置的置信度过滤（默认不过滤）。验证：`tools/arch_selftest.gd` 新增用例通过
- [ ] 3.4 调试指标补：事件率、序号乱序/缺口、跟踪丢失计数。验证：`camera_check` 显示这些字段

## 4. 校准与诊断

- [ ] 4.1 camera / pose / tracking / calibration / transport 独立状态模型（在现有 `conn_state()` + supervisor 状态上拆分）。验证：`tools/perception_selftest.gd` 状态组合用例通过
- [ ] 4.2 摄像头检查补设备可用性、帧尺寸、读取超时状态（FPS/推理耗时/延迟/丢帧已有）。验证：`camera_check` 显示这些字段
- [ ] 4.3 站位与全身入镜质量提示（由关键点判断）。验证：验证页给出可执行的站位提示
- [ ] 4.4 校准结果版本化保存（含质量分）；缺失/损坏/版本不兼容时回退默认并提示。验证：损坏文件回退默认值的用例通过
- [ ] 4.5 Godot 侧可理解的诊断文案与重试入口。验证：验证页/大厅显示可执行提示

## 5. 回放与质量验证

- [ ] 5.1 定义脱敏录制数据格式（帧时间戳、landmarks、可选视频引用、标注动作）。验证：格式文档 + 读写脚本
- [ ] 5.2 建立固定样本集，覆盖正常动作、动作边界、遮挡、出画和多人交叉。验证：样本集可在本地复现
- [ ] 5.3 实现离线回放运行器，输出事件序列和指标。验证：固定样本在固定配置下产出可比较的事件序列
- [ ] 5.4 统计误触发、漏触发、跟踪丢失、推理耗时和端到端延迟（P50/P95）。验证：指标可从回放/运行日志导出
- [ ] 5.5 在目标 Windows 设备和实际摄像头上完成连续运行测试。验证：记录目标机的实测结果
- [ ] 5.6 根据实测结果确定性能门槛。验证：门槛文档有实测依据，不使用规划目标充数
