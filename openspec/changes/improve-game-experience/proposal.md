# Proposal

## Why

游戏体验的提升不仅靠画面，也靠架构可维护性与界面一致性。已核对主分支（2026-12-31，commit `a02639a`/`ea96267` 之后）：

**已经落地（不再列入本 change）**
- 动作识别的结构化事件与稳定性：事件带 `confidence/phase/quality{visibility,stability}/source`，每动作时序状态机、可见度门控、校准质量（`fitness-platform/perception/mediapipe_source.py`）；`camera_check.gd` 的调试指标 + `replay.py` / `replay_samples/` 回放与指标。
- 输入边界：`core/input_router.gd` 已改为实例路由（`InputRouter.new()`），命中/切水果/篮球/首页/跑酷都已改为经它消费事件，支持会话状态过滤与可配置置信度过滤（默认 0 不过滤）。
- 逻辑/表现分层：`core/`（match_controller、state_machine、input_router、perception_supervisor、camera_status…）、`logic/`（run_session、rhythm_session、judgement_system、rhythm_judgement、chart_generator…）、`view/`（runner_scene、runner_menus、runner_hud_fx）、`data/`（runner_data、rhythm_data）已成型；`tools/*_selftest.gd` 无头回归网可用。
- 已开始的 UI 工作：`core/ui_style.gd`（Regular/Bold 字重 + 5 档字号）、`home.gd` 滚轮首页、律动 UI 大气化（`ea96267`）、摄像头验证页 `camera_check.gd`。

**仍然缺失（本 change 的范围）**
- 巨型脚本仍是「UI 绘制 + 输入 + 状态 + 流程」混在一个文件：`rhythm.gd` ≈84KB、`runner3d.gd` ≈43KB、`home.gd` ≈32KB、`camera_check.gd` ≈25KB、`basketball.gd`/`fruit_slice.gd` ≈22KB——继续加功能会越改越难。
- 视觉规范只有字体与字号：`core/ui_style.gd` 没有颜色/间距/圆角/阴影/组件 token；`tools/palette_selftest.gd` 的 `ALLOWLIST` 仍有 20 条按文件整体豁免（`home.gd`、`rhythm.gd`、`basketball.gd`、`runner_scene.gd`、`runner_menus.gd`…），距「色板外颜色为零」还很远；按钮/卡片/弹窗/标签没有统一实现。
- HUD 安全区与多分辨率：设计分辨率 1280×720（`stretch/mode=canvas_items`、`aspect=expand`），页面靠手写坐标，遮挡/溢出缺少系统检查（如旧记录中的摄像头状态小窗常驻遮挡）。
- 摄像头准备/诊断提示散落在 `camera_status.gd`、`camera_check.gd`、`home.gd`、各玩法里，用户可执行的提示（后退一步、全身入镜）尚未统一。

**美术方向参考**：用户提供的《dongzuogame 最新版本游戏美术风格专业建议》（2027-01-01）——总方向「统一角色与 UI 语言 + 各玩法独立世界观」，五模式色彩定位（跑酷田园/未来赛道、律动午夜蓝青粉、篮球球场蓝木橙、切水果深靛蓝柑橘青柠、太极松石绿米白淡金），统一规范（3–3.5 头身 Toon、白色/深色卡片、圆角/字号层级、按钮五态、3–5 项主信息、1 主光/分档阴影/发光克制），优先级 P0 全局规范 → P1 跑酷+律动 → P2 篮球+切水果 → P3 太极 → P4 统一打磨，以及 Compatibility 渲染下的低端约束。详见 design.md §Context。

## What Changes

- **game-architecture**：把剩余巨型脚本的「UI 绘制 / 页面状态 / 输入」从规则与流程中拆出到 `view/`（或专用模块）；`rhythm.gd`、`home.gd` 先拆，`runner3d.gd`、`camera_check.gd` 随后；规则与判定仍只在 `logic/`（`RunSession`/`RhythmSession`/`JudgementSystem`），不改变行为。
- **game-ui**：补齐视觉规范（颜色 token 对齐 `RunnerData.PALETTE`、间距/圆角/阴影标尺、`ui_kit` 的统一面板/按钮/卡片/弹窗/标签）；逐步清空 `palette_selftest.gd` 的 `ALLOWLIST`（演示页除外，最终到「色板外颜色为零」）；重点页面（首页、模式选择、摄像头准备、HUD、暂停、结算、设置）统一；HUD 安全区与 1280×720 缩放/宽高比检查；摄像头准备与诊断提示统一且可执行。
- **剔除（已实现）**：`motion-recognition` capability 不再新建——其要求（结构化事件含 confidence/时间、稳定性、调试）已由 `a02639a` 落地，见 Why。「为原创 3D 角色系统提供稳定接入接口」归 `add-original-3d-hero`。

**不在本次范围**：动作识别/阈值/感知协议（不动）、原创 3D 角色（见 `add-original-3d-hero`）、发布打包、新游戏模式。

## Capabilities

### New Capabilities

- `game-architecture`: 巨型脚本拆分与模块职责边界（规则/表现/输入分层），并保证拆分不改变现有玩法。
- `game-ui`: 统一视觉规范（颜色/间距/圆角/阴影/组件）、页面一致性、HUD 可读性与安全区、可执行摄像头准备提示。

### Modified Capabilities

（无）

## Impact

- `godot-runner/rhythm.gd`、`home.gd`、`runner3d.gd`、`camera_check.gd`、`view/*.gd`（拆分、不改判定）。
- `godot-runner/core/ui_style.gd`（视觉 token）、新 `ui_kit` 组件、`tools/palette_selftest.gd`（ALLOWLIST 收敛）、`data/runner_data.gd` 的 `PALETTE`（如需补色）。
- 不改：`fitness-platform/`（感知端）、`logic/` 的判定规则（`run_session`/`rhythm_session`/`judgement_system`/`rhythm_judgement`）、`data/` 的玩法数值。
- 回归：`tools/*_selftest.gd` 全部保持通过 + `tools/palette_selftest.gd` 逐步收紧 + 页面截图复核。
