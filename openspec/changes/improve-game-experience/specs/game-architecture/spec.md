# Spec Delta

## Purpose

定义游戏端模块职责边界与巨型脚本拆分要求，保证规则、输入、表现与 UI 分离，且拆分不改变既有玩法判定。

## ADDED Requirements

### Requirement: Module Boundaries
游戏规则（`logic/` 的 Session/Judgement）、输入（`core/input_router.gd`）、表现与 UI（`view/`、场景脚本）MUST 分离：UI MUST NOT 修改判定结果，判定 MUST 只由规则层决定，摄像头动作 MUST 只经 `InputRouter` 进入游戏。

#### Scenario: Motion event delivery
- **WHEN** 动作识别模块产生有效动作事件
- **THEN** 系统 MUST 经 InputRouter 把事件传递给游戏逻辑
- **AND** 视觉表现 MUST NOT 决定动作识别结果

### Requirement: Oversized Script Split
`rhythm.gd`、`home.gd` 等巨型脚本的 UI 绘制 / 页面状态 / 输入处理 MUST 拆分到 `view/` 的独立模块，拆分后单文件职责单一；拆分 MUST 保持行为一致（事件判定结果、页面文案与布局与拆分前相同）。

#### Scenario: Rhythm split keeps behavior
- **WHEN** `rhythm.gd` 的 UI 绘制被拆到 `view/` 模块后运行既有自检与页面截图
- **THEN** 判定与计分行为 MUST 与拆分前一致
- **AND** 页面文案与布局 MUST 与拆分前一致

#### Scenario: Home pages split
- **WHEN** `home.gd` 的页面（设置 / 档案 / 成就 / 周报 / 更多）被拆到独立模块
- **THEN** 首页滚轮与各页面的键盘 / 鼠标 / 手势行为 MUST 保持不变

### Requirement: Preserve Existing Gameplay
架构调整 MUST 保留已有玩法与判定规则；未经批准 MUST NOT 改变动作识别算法与阈值、跑道速度、碰撞规则、胜负判定与谱面生成。

#### Scenario: Existing game mode
- **WHEN** 玩家进入已有游戏模式（跑酷 / 律动 / 切水果 / 篮球 / 太极）
- **THEN** 原有核心玩法 MUST 保持可用
- **AND** 未经批准 MUST NOT 改变核心判定规则
