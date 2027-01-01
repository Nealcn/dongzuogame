# settings-experience Specification

## Purpose

定义首页设置页与跑酷暂停设置面板的版式可用性：选中高亮不压相邻行、底部提示与末行不重叠、所有行完整可读；并约束本 change 不改变设置导航语义与选项（手臂控制方案仅作设计记录）。

## Requirements

### Requirement: Home Settings Rows Do Not Overlap
首页设置页（16 行，含「关闭」）各行文本与选中高亮 MUST 互不重叠；底部操作提示 MUST NOT 与末行重叠；在 1280×720、1024×768、1600×720 窗口下每一行 MUST 完整可读、不被截断。

#### Scenario: Highlight does not cover neighbouring rows
- **WHEN** 首页设置页选中任意一行（含中部的「手势导航」「骨骼反馈」行）
- **THEN** 选中高亮条 MUST 只覆盖该行区域
- **AND** 相邻行文本 MUST 保持完整可见

#### Scenario: Hint does not overlap last row
- **WHEN** 首页设置页渲染
- **THEN** 「关闭」行与底部操作提示 MUST 互不重叠
- **AND** 三种验收窗口尺寸下的截图 MUST 无重叠/截断

### Requirement: Runner Pause Settings Panel Layout
跑酷暂停里的设置面板（15 行）SHALL 各行不重叠、不溢出面板，底部提示不与末行重叠；如有重叠 MUST 通过行距/面板高度修正。

#### Scenario: Runner settings screenshot readable
- **WHEN** 在跑酷暂停中打开设置
- **THEN** 15 行设置与底部提示 MUST 完整显示且互不重叠

### Requirement: Settings Navigation Semantics Unchanged
键盘（↑↓ 选择、←→ 调整/进入、Enter 确认、Esc 返回）、鼠标命中与现有手势导航在设置页的行为 MUST 保持现状；设置项的数量与顺序 MUST 不变。

#### Scenario: Keyboard adjust still works
- **WHEN** 在首页设置页用 ←→ 调整当前选中项
- **THEN** 设置值 MUST 按原有规则改变并保存
- **AND** 行顺序与数量 MUST 与改动前一致

### Requirement: No Gesture Setting Changes
本 change MUST NOT 新增、删除或重映射设置页的手势导航交互；手臂控制设置页的方案只记录在 design.md，不进入实现。

#### Scenario: Gesture behaviour unchanged
- **WHEN** 玩家在设置页做现有手势（举左手/举右手/双手上举/交叉双臂）
- **THEN** 系统 MUST 按现有映射处理（与改动前一致）
- **AND** MUST NOT 出现新的手势控件或提示
