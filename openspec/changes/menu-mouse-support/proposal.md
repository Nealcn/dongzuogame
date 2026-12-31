# Proposal

## Why

所有界面目前只有键盘与手势输入，没有鼠标支持；桌面调试、坐着操作或鼠标用户无法点击界面。
体感游戏的主要输入仍应是摄像头手势，但菜单类界面应同时支持鼠标，降低上手门槛。

## What Changes

- 首页滚轮、更多页、设置页、档案页支持鼠标：悬停高亮、左键点击选中/进入。
- 律动与跑酷的菜单界面（准备/结果/暂停/大厅/选择）支持鼠标点击对应按钮。
- 游戏内动作输入（律动方块、跑酷动作）**不**增加鼠标玩法，保持体感/键盘。
- 键盘与手势行为不变，鼠标操作等同于对应的键盘动作。

## Capabilities

### New Capabilities

- `menu-pointer`: 菜单类界面的鼠标悬停与点击操作。

### Modified Capabilities

（无）

## Impact

- `godot-runner/home.gd`：滚轮/更多/设置/档案的点击与悬停。
- `godot-runner/rhythm.gd`、`godot-runner/runner3d.gd` / `view/runner_menus.gd`：菜单按钮点击。
- 不涉及感知协议与游戏判定逻辑。
