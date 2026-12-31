# Design

## Context

- 首页 `home.gd`：Control + 手绘 `_draw()`，滚轮 5 项、更多页 4 项、设置 15 行、档案行；
  输入只走 `_unhandled_input(Key)` → `_handle_key()`。无鼠标事件处理。
- 律动 `rhythm.gd`、跑酷 `runner3d.gd` + `view/runner_menus.gd`：菜单是
  PanelContainer + Label 文本面板，输入同样只有键盘/手势。
- 全项目没有任何 `InputEventMouse` / `gui_input` 处理。

## Goals / Non-Goals

**Goals:**
- 首页完整的鼠标指向：滚轮卡片/圆点、更多页四项、设置行、档案行可点击。
- 律动与跑酷的菜单状态支持鼠标「点击 = 回车（确认）」，悬停不强制。
- 键盘/手势行为完全不变。

**Non-Goals:**
- 游戏内动作不接鼠标（律动踏步/手部、跑酷跳跃等仍由体感/键盘触发）。
- 不做 UI 重构成 Control/Button 节点（继续手绘）。
- 不改手势导航条与感知。

## Decisions

- **首页：绘制时登记命中区**：新增 `_hits: Array`，在 `_draw()` 里把每个可点元素
  的记录 `{rect, kind, id}` 写入；`_gui_input` 收到左键按下时用
  `Rect2.has_point` 反查并调用既有分支：
  - 滚轮侧卡 → 令其成为 focus（居中）；中心卡 → `_activate()`；圆点 → focus。
  - 更多页卡 → 设 `more_idx` 并 `_enter_entry()`。
  - 设置行 → `settings_idx = 行`，可调行的点击等同右方向；进入类行等同回车；「关闭」回更多。
  - 档案行 → `profile_idx = 行` 并 `_switch_profile()`。
  - 悬停：`mouse_moved` 只记录 `_hover` 供绘制高亮（可选，简单实现）。
- **节奏/跑酷菜单：`_unhandled_input` 同时识别鼠标**：
  - 左键点击面板区域 = `_handle_key(KEY_ENTER)`（准备 → 开始，结果 → 再来一局，暂停 → 继续）。
  - 右键 = `KEY_ESCAPE`（返回 / 恢复）。
  - 跑酷选人状态：点击面板左半 = 左方向，右半 = 右方向。
  - 点击位置以面板全局 rect（`ui_panel.get_global_rect()`）为准，不依赖文本布局。
- 不改动按键处理路径，鼠标处理只是追加分支，避免回归。

## Risks / Trade-offs

- 手绘布局的命中区需要随 `_draw` 的坐标一同维护，改布局时容易忘；命中区仅在
  首页内部使用，可接受。
- 面板任意点击 = 回车，可能误触（例如想点设置里的某一行）；设置页/档案页
  在首页内部实现精确行命中，跑酷/律动菜单只做确认级点击。
