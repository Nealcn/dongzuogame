# rhythm-hud Specification

## Purpose

定义音乐律动游玩（第一视角与领舞模式）中的 HUD 与反馈版式：右侧只保留连击读数，判定/提示类飘字不在右侧出现，连击里程碑只在顶部中间提示，同时不改变判定、计分与模式切换。

## Requirements

### Requirement: Right Side Shows Combo Readout Only
游玩进行中（倒计时与 play 状态），画面右侧 SHALL 只呈现「连击 xN」读数；判定词（Perfect / Good / Miss）、动作评语（完美动作 / 不错 / 再深一点）、章节提示（主歌等）、连击飘字与提示类飘字 MUST NOT 在右侧呈现。

#### Scenario: Combo readout on the right
- **WHEN** 律动进入倒计时或 play 状态（第一视角或领舞模式）
- **THEN** 画面右侧 MUST 显示当前连击读数「连击 xN」
- **AND** 右侧 MUST NOT 出现任何判定词、章节提示或提示类飘字

#### Scenario: Judgement does not pop on the right
- **WHEN** 玩家命中（Perfect/Good）或失误（Miss），或跨入新章节
- **THEN** 右侧 MUST NOT 弹出对应文字
- **AND** 连击读数 MUST 按最新连击数更新

### Requirement: Combo Milestone Praise at Top Center
当连击数达到 10 的正整数倍（10、20、30…）时，画面顶部中间 SHALL 短暂显示一次「太棒了！」（带弹跳出现与淡出，时长与统一反馈令牌一致）；其余连击值 MUST NOT 触发该提示。

#### Scenario: Milestone at every ten combo
- **WHEN** 连击数增加到 10（或 20、30…）
- **THEN** 顶部中间 MUST 弹出「太棒了！」并在约 1 秒内淡出

#### Scenario: Non-milestone combo has no praise
- **WHEN** 连击数为 9 或 11 等非 10 的倍数
- **THEN** 顶部中间 MUST NOT 出现「太棒了！」提示

### Requirement: Score Panel Keeps Score Only
左上分数面板 SHALL 只呈现分数（★ 分数）；连击读数 MUST 从该面板移出并显示在右侧。分数与连击的数值来源 MUST 保持不变。

#### Scenario: Score panel after hit
- **WHEN** 一次命中使分数变化
- **THEN** 左上分数面板 MUST 显示新的 ★ 分数
- **AND** 该面板 MUST NOT 同时显示连击读数

### Requirement: View Mode Label and Toggle Unchanged
右上角视图模式标注与 V 键切换 SHALL 保持现状（第一视角显示「V 领舞儿童模式」，领舞模式显示「V 第一视角」），本次 change 不改名、不移除、不改键位。

#### Scenario: V toggles view mode
- **WHEN** 玩家按 V 键
- **THEN** 视图模式 MUST 在第一视角与领舞儿童模式间切换
- **AND** 右上角标注 MUST 按现有文案随之更新

### Requirement: Judgement and Scoring Unchanged
判定阈值、Perfect/Good/Miss 结果、计分公式、连击累积与归零规则、现有连击里程碑音效 MUST 保持改动前行为；本次只改呈现位置与文案可见性。

#### Scenario: Same input same result
- **WHEN** 以同一输入事件序列回放/自检律动判定
- **THEN** 判定结果、分数、连击与最高连击 MUST 与改动前一致
