# Design

## Context

见 proposal.md - Why 的现状。另参考用户提供的《dongzuogame 最新版本游戏美术风格专业建议》（2027-01-01 HTML），要点：

- **总方向**：统一角色与 UI 语言 + 各玩法独立世界观；「明亮卡通运动世界」；动作目标先于装饰；真人动作必须可读；成功/完美/失误/暂停的反馈语法统一；低端设备优先（少透明叠层、少实时阴影、优先合批与材质复用）。
- **各玩法视觉定位**：跑酷=低多边形田园运动世界（默认，未来赛道为第二主题：深石板蓝/青蓝/品红）；律动=沉浸式未来音乐舞台（午夜蓝/电光青/玫粉，左青右粉固定）；篮球=街头卡通训练场（球场蓝/木地板橙/奶油白，左青右橙）；切水果=高饱和街机果汁实验室（深靛蓝/柑橘橙/青柠绿）；太极=新中式山水疗愈空间（松石绿/米白/淡金）。
- **统一规范**：角色 3–3.5 头身 + Toon + 受控描边；UI 白色/深色卡片、统一圆角/字号层级/图标笔触；主信息 3–5 项；按钮五态（默认/悬停/按下/禁用/聚焦）；材质灯光（每场景 1 主光、分档阴影、发光只给节奏目标/能量护栏/重要反馈）；粒子按命中触发、限生命周期。
- **实施优先级**：P0 全局基础规范 → P1 跑酷+律动 → P2 篮球+切水果 → P3 太极 → P4 统一打磨。
- **渲染约束**：Godot 4.3 Compatibility（`project.godot: renderer/rendering_method="gl_compatibility"`）；不要依赖高成本全屏后处理；辉光需在 Compatibility 上实测。**美术升级不得改变动作判定、节拍时间轴、碰撞窗口或存档结构。**

仓库现状（2026-12-31 核对）：5 个玩法均已实现（跑酷/律动/切水果/篮球/太极锁定）；`core/ui_style.gd` 只有字体与 5 档字号；色板 `RunnerData.PALETTE` ≤16 色，`tools/palette_selftest.gd` 的 `ALLOWLIST` 有 20 条按文件整体豁免（`home.gd`、`rhythm.gd`、`basketball.gd`、`fruit_slice.gd`、`view/runner_scene.gd`、`view/runner_menus.gd`、`core/camera_status.gd` 等）；设计分辨率 1280×720，`window/stretch/mode="canvas_items"`、`aspect="expand"`；页面全部是 `_draw` 立即模式自绘；巨型脚本：`rhythm.gd`≈84KB、`runner3d.gd`≈43KB、`home.gd`≈32KB、`camera_check.gd`≈25KB、`basketball.gd`/`fruit_slice.gd`≈22KB；`core/input_router.gd` 实例路由 + 会话/置信度过滤已落地。

## Goals / Non-Goals

**Goals:**
- 巨型脚本拆分（`rhythm.gd`、`home.gd` 先做），UI 绘制/页面状态/输入与规则分离，行为不变。
- 视觉规范补齐：色板/间距/圆角/阴影 token + `UIKit` 组件；`palette_selftest` 白名单收敛到演示页/遗留页。
- 按美术方向落地各玩法视觉身份（先 P1 跑酷+律动，再 P2 篮球+切水果，P3 太极）与统一状态反馈。
- HUD 安全区/可读性、骨骼反馈开关、摄像头准备可执行提示、低端画质约束。

**Non-Goals:**
- 不动 `fitness-platform/`、`logic/` 判定、节拍时间轴、碰撞、存档；不新增玩法；
- 不负责原创 3D 角色本体（见 `add-original-3d-hero`）；
- 不做发布打包、Web 端、联网；
- 不在本 change 内替换律动领舞模型（`rhythm.gd` 暂仍用 `KayKit_Rogue.glb`）。

## Decisions

### D1 巨型脚本拆分（逐文件、纯搬移）
- `rhythm.gd`（先做）：把 `_build_ui()`、`_build_fp_hud()`、面板绘制、选歌/结算/暂停页与按钮命中区搬进 `view/rhythm_ui.gd`（纯 `RefCounted` + 传参）；`rhythm.gd` 保留状态机、`RhythmSession` 判定调用、音频时钟与输入分发。对外只暴露 `build/poll/on_action` 之类最小接口。
- `home.gd`：首页滚轮卡片、`more` 页面（设置/档案/成就/周报）绘制与命中区搬到 `view/home_pages.gd`；`home.gd` 保留 `page` 状态、按键/鼠标/手势分发。
- `camera_check.gd`、`runner3d.gd` 余下部分随后拆（`view/camera_check_view.gd`；`runner3d` 的 `_update_native_avatar` 等表现代码进 `view/`）。
- 搬移规则：不改绘制结果、不改文案、不改命中区/判定；每拆一个文件跑一次 selftest + 截图对比。`view/runner_scene.gd` 已存在（61KB）本轮不再扩大。

### D2 令牌与组件
- `core/ui_style.gd` 增量：颜色（引用 `RunnerData.PALETTE`，不新起裸色）、间距 `SP_1..SP_4`（4/8/12/16/24/32）、圆角 `RADIUS_S/M/L`（8/12/16/24）、阴影（`StyleBoxFlat.shadow_*` 统一）、按钮五态色（默认/悬停/按下/禁用/聚焦）。
- 新增 `core/ui_kit.gd`（`class_name UIKit`）：`panel/draw_card/button/label/popup/chip` 等立即模式绘制函数，统一消费 D2 令牌；页面改调它。保持在 `_draw` 体系内（不做 Control 节点大迁移，风险低）。
- 色板收敛：`RunnerData.PALETTE` 为唯一色源（≤16 色，`RULES.md §11`）；各文件逐步把裸 `Color()` 换成 palette 引用；`tools/palette_selftest.gd` 的 ALLOWLIST 每收敛一处删一条，目标仅剩演示页（`home_demo`/`basketball_casual_demo` 等）与 `main.gd` 遗留原型。美术方向里的新颜色若 palette 没有，按「先入板」流程加色并同步 `RULES.md`。
- 字体/字号继续用 `UIStyle` 5 档 + Regular/Bold 双字重（已实现）。

### D3 HUD 安全区与可读性
- `UIStyle` 增加安全区：屏幕内缩 24px（1280×720 基准）与 `safe_rect(viewport)` 工具；HUD 只放安全区内，避免常驻元素覆盖画面中心/目标区。
- 各玩法按美术方向整理 HUD：跑酷（心/分数/距离/连击/下一障碍分组，危险提示不压跑道中心）；律动（判定文字同一位置/字体，颜色强度分档；目标圈与节拍优先）；篮球（左青右橙的手部反馈、阶段刻度）；切水果（顶部固定计时/心/分数，飞行区留白）；太极（大字短句/呼吸光环）。
- 统一状态反馈：Perfect/Good/Miss、成功/失败/暂停的动效时长与位置由 `UIStyle`/`UIKit` 常量规定。
- 实时骨骼反馈开关：正式玩家视图与调试视图分离（`camera_check` 及 debug 模式才画骨骼）；开关只影响绘制，不影响判定。

### D4 摄像头准备与诊断提示
- 统一文案映射放 `core/camera_status.gd`（已有状态：`disconnected` 未连接、`no_frame` 无画面、`no_person` 未检测到人、`calibrating` 校准中、`waiting` 双人等待、`swapped` 换位提示、`tracking` 正常）；可执行提示：未连接→「检查摄像头/USB 插拔」；无人→「站到镜头前约 1.5 米，全身入镜」；校准中→进度；无画面→「感知服务重连中」。
- camera 与 tracking 状态分开呈现（`PerceptionClient.conn_state()` 的取值 + `PerceptionSupervisor.state`）。
- 各玩法准备页复用同一组件/文案；`camera_check` 作为开发验证页保留更详细指标。

### D5 各玩法视觉身份（按美术方向，P1→P3）
- P1 跑酷（田园为默认，未来赛道为第二主题；障碍轮廓/主题资产加强，双人 P1 蓝 P2 橙隔离带）；律动（隧道圆环做大疏远近分层、四角手部目标圈固定不漂移、命中爆闪+环形扩散、领舞模式更明亮）。
- P2 篮球（真实球体比例/皮革纹理/球缝、squash/stretch、球场与篮架、阶段刻度）；切水果（独立轮廓水果、切面果汁、刀光冰青/白、炸弹黑铁红环、顶部 HUD 固定）。
- P3 太极（晨雾山峦/庭院竹影、松石绿/米白/淡金、呼吸光环替代爆炸、大字字幕与「起势—展开—收势」）。
- 实现走 `data/runner_data.gd` 的 `PALETTE`/主题常量与共享材质；Compatibility 渲染：优先共享材质、MultiMesh、静态合批、少量粒子、分档阴影；Bloom 只在实测后使用，低端档关闭。

### D6 行为不变的保证
- 只做绘制/拆分/配色/文案与组件化；不碰 `logic/` 判定、`core/input_router.gd` 过滤语义、感知协议与阈值、节拍时间轴、碰撞窗口、存档。
- 验证：每阶段跑 `tools/rules_selftest.gd`、`tools/arch_selftest.gd`、`tools/palette_selftest.gd`（+ 拆分后其余 selftest）；用既有 `--shot=...` 参数截对比图；`godot-check` 0 错误。

## Risks / Trade-offs

- [拆分回归] → 纯搬移、不改逻辑；每步自检+截图；小步提交可回滚。
- [配色/组件改动大] → 按文件逐个收敛，每删一条 ALLOWLIST 即跑 palette_selftest，保持可运行。
- [Compatibility 下辉光/后期受限] → 先实测；改用自发光材质与简单叠加，不做全屏后处理假设。
- [HUD 改版遮挡画面] → 截图核对五个玩法；安全区统一常量。
- [美术方向是概念稿，非最终资产] → 设计文档只取方向与色板；具体模型/贴图另行制作与验收（角色见 hero change）。
- [与既有用户习惯/文案冲突] → 不改玩法文案含义，仅统一视觉与组件。

## Migration Plan

- 无数据迁移；纯代码/绘制层重构，按文件增量合入，每个文件可独立回退。
- 顺序：D1 拆分（rhythm → home → camera_check/runner3d）→ D2 令牌+组件+色板收敛 → D3 HUD/可读性 → D4 诊断提示 → D5 各玩法视觉身份（P1→P3）→ 回归截图。
- 每步跑 headless 自检；不通过不合并。

## Open Questions

- 美术方向新增配色是否允许扩充 `PALETTE`（当前 ≤16 色上限，`RULES.md §11`）或只做场景材质而不入板。
- 律动领舞是否后续换成原创角色（依赖 `add-original-3d-hero`）；本 change 不做。
