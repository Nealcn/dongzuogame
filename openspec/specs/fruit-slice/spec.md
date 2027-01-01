# fruit-slice Specification

## Purpose

定义切水果游玩规则与界面：取消生命机制，只以倒计时结束；炸弹与漏切水果只清零连击；保留得分、连击、倒计时与滑动切果判定。

## Requirements

### Requirement: Time-Only End Condition
切水果游玩 SHALL 只在倒计时归零时结束并进入结算；系统 MUST NOT 因炸弹命中或漏切水果而提前结束或扣减任何生命类计数。

#### Scenario: End only when timer expires
- **WHEN** 倒计时仍大于 0 且玩家命中炸弹或漏掉水果
- **THEN** 游玩 MUST 继续，不得进入结算
- **WHEN** 倒计时归零
- **THEN** 游玩 MUST 结束并进入结算

### Requirement: Bomb and Miss Only Reset Combo
炸弹命中与漏切水果 SHALL 只把当前连击清零：分数 MUST 不变、倒计时 MUST 不变、游戏 MUST 继续；切水果的加分与连击累积规则（原有得分公式与连击保留）MUST 保持不变。

#### Scenario: Bomb resets combo only
- **WHEN** 玩家切到炸弹
- **THEN** 当前连击 MUST 变为 0
- **AND** 分数与剩余时间 MUST 保持不变
- **AND** 游玩 MUST 继续

#### Scenario: Missed fruit resets combo only
- **WHEN** 水果未被切中并落出画面
- **THEN** 当前连击 MUST 变为 0
- **AND** 分数与剩余时间 MUST 保持不变
- **AND** 游玩 MUST 继续

### Requirement: No Life HUD or Life Result Text
切水果游玩 HUD MUST NOT 显示「生命」标签与心形；结算页 MUST NOT 显示「剩余生命」等生命计数文案；结算页 SHALL 继续展示得分与连击等既有统计。

#### Scenario: HUD without lives
- **WHEN** 进入切水果游玩
- **THEN** HUD MUST 不包含「生命」与心形元素
- **AND** 分数、连击、倒计时 SHALL 正常显示

#### Scenario: Result page without lives
- **WHEN** 倒计时归零进入结算
- **THEN** 结算页 MUST NOT 出现生命相关文案
- **AND** 结算页 SHALL 显示得分与最高连击等既有统计

### Requirement: Slicing and Scoring Unchanged
滑动切果判定（速度阈值、命中半径、手腕轨迹）、水果/炸弹生成与难度节奏、倒计时时长、得分公式 MUST 保持改动前行为；唯一变化为取消生命与相关惩罚。

#### Scenario: Same slicing input same score
- **WHEN** 以同一组手腕轨迹输入回放/自检切水果
- **THEN** 切中判定、得分与连击增长 MUST 与改动前一致
- **AND** 炸弹/漏切仅影响连击与提示，不影响分数
