# Spec Delta

## Purpose

定义跨游戏统一的美术/UI 规范（设计令牌、组件、状态反馈、HUD 可读性、安全区、摄像头准备提示）与各玩法独立视觉身份，依据《dongzuogame 最新版本游戏美术风格专业建议》（2027-01-01）。

## ADDED Requirements

### Requirement: Unified Visual Tokens and Components
界面颜色、间距、圆角、阴影与字号 MUST 由统一定义（`core/ui_style.gd` 的 token + `RunnerData.PALETTE` 色板）；面板、按钮、卡片、弹窗、标签等组件 MUST 有统一实现并包含默认/悬停/按下/禁用/聚焦状态；表现层 MUST NOT 散写未登记颜色，`tools/palette_selftest.gd` 的逐文件 `ALLOWLIST` MUST 收敛到仅演示页与遗留原型。

#### Scenario: Page switch consistency
- **WHEN** 玩家在首页、设置、选人、选歌、结算、验证页之间切换
- **THEN** 字体（`UIStyle` 五档字号 / Regular·Bold）、颜色、按钮与卡片样式、基础布局 MUST 保持一致

#### Scenario: Color outside palette
- **WHEN** 新增界面代码使用色板外的颜色字面量
- **THEN** `palette_selftest` MUST 报出文件:行号并失败

#### Scenario: Button states
- **WHEN** 鼠标悬停 / 按下 / 禁用 / 聚焦一个按钮
- **THEN** 按钮 MUST 呈现可区分的视觉状态

### Requirement: Gameplay Readability First
动作目标 MUST 先于装饰：目标与干扰物 MUST 至少在颜色、轮廓、空间位置中的两种上区分；动作提示、粒子、文字与常驻 HUD MUST NOT 遮挡玩家必须看清的目标区域；实时骨骼镜像反馈 MUST 可开关（正式玩家视图与开发调试视图分离）。

#### Scenario: Target not occluded
- **WHEN** 游戏进行中同时出现动作提示、HUD 与特效
- **THEN** 玩家必须看清的目标（角色、目标圈、下一动作提示）MUST 不被遮挡

#### Scenario: Skeleton feedback toggle
- **WHEN** 关闭实时骨骼镜像反馈
- **THEN** 正式玩家视图 MUST 不出现骨骼线条
- **AND** 动作判定 MUST 不受影响

### Requirement: Consistent State Feedback
成功/完美/失误/暂停等状态反馈 MUST 在各玩法中遵循统一规则：判定文字使用同一字体与位置、以不同色彩强度区分；成功反馈 MUST 短促清晰、不阻断下一次操作；成功/失败/暂停的动效时长与位置 MUST 统一。

#### Scenario: Judgement feedback
- **WHEN** 一个动作被判定为 Perfect / Good / Miss
- **THEN** 反馈 MUST 按统一规则短促出现
- **AND** MUST NOT 阻断玩家做下一个动作

### Requirement: HUD Safe Area and Readability
游玩中的 HUD MUST 只保留该模式的核心信息（主信息 3–5 项：分数、生命、连击、进度、动作提示），MUST 位于安全区内且不遮挡主要游戏区域；在 1280×720 基准与 `stretch/mode=canvas_items`、`aspect=expand` 的缩放/宽高比变化下 MUST 不溢出、不截断、不重叠。

#### Scenario: HUD does not occlude
- **WHEN** 进入任一玩法进行中
- **THEN** 重要游戏画面 MUST 保持可见，不被常驻 HUD 覆盖
- **AND** 窗口缩放/加宽时 HUD MUST 仍在安全区内

#### Scenario: Resize check
- **WHEN** 窗口以不同宽高比运行时进入重点页面
- **THEN** 页面 MUST 无溢出、文字无截断、控件无重叠

### Requirement: Camera Preparation Guidance
摄像头准备/状态 MUST 清晰展示相机连接、人体检测、校准进度与失败原因，并 MUST 给出用户可执行的提示（如「后退一步，让全身入镜」「插拔摄像头」）；camera 状态与 tracking 状态 MUST 区分显示，不得把「没有玩家」显示成「摄像头故障」。

#### Scenario: Camera unavailable
- **WHEN** 摄像头未连接或掉线
- **THEN** 界面 MUST 显示未连接状态并给出可执行提示
- **AND** MUST NOT 显示成「未检测到人」

#### Scenario: Camera ok but no human
- **WHEN** 摄像头正常采集但未检测到玩家
- **THEN** 界面 MUST 显示「未检测到人」类提示并引导站位
- **AND** camera 状态 MUST 与 tracking 状态分开呈现

### Requirement: Per-mode Visual Identity and Low-end Constraints
每个玩法 MUST 具备可区分的色彩与环境氛围，同时共享统一角色与 UI 组件：体感跑酷=低多边形田园运动世界（默认）与未来能量赛道（第二主题）；音乐律动=沉浸式未来音乐舞台（午夜蓝/电光青/玫粉，左青右粉固定）；篮球运球=街头卡通训练场（球场蓝/木地板橙/奶油白，左手青/右手橙）；切水果=高饱和街机果汁实验室（深靛蓝/柑橘橙/青柠绿）；太极八段锦=新中式山水疗愈空间（松石绿/米白/淡金）。在 Godot 4.3 Compatibility 渲染下 MUST 优先共享材质、MultiMesh、静态合批、少量粒子与分档阴影，发光只用于节奏目标、能量护栏与重要反馈。

#### Scenario: Theme differentiation
- **WHEN** 玩家进入不同玩法
- **THEN** 色彩、环境与材质氛围 MUST 可区分
- **AND** 角色与 UI 组件 MUST 保持统一语言

#### Scenario: Low-end rendering
- **WHEN** 画质档位为低
- **THEN** 系统 MUST 关闭高成本 Bloom/阴影并保留关键轮廓与颜色
- **AND** 动作判定 MUST 不受影响
