# Tasks

## 1. 律动 HUD 与里程碑

- [x] 1.1 `view/rhythm_ui.gd`：左上分数面板只保留分数；新增右侧连击标签（锚右、右距 `SAFE_MARGIN`、位于模式标注下方、随 `_layout_ui` 缩放），`update_hud` 只更新分数与右侧连击；`popup_label` 改为顶部中间里程碑标签（fp/领舞都居中，不压 BPM/提示面板）；verification：`rhythm.tscn` headless 无脚本错，且 `--demo-rhythm --fp/--leader` 截图显示左上只有 ★ 分数、右侧只有「连击 xN」。
- [x] 1.2 `rhythm.gd`：删除判定/提示/章节/连击飘字调用（动作评语、看提示哦、Perfect、Good、Miss、连击 xN、主歌）；连击达到 10 的倍数时触发顶部中间「太棒了！」（`combo % 10 == 0`，复用 `UIStyle.FEEDBACK_*` 弹跳/淡出）；verification：`rules_selftest.gd` / `perception_selftest.gd` 通过（判定/计分未变），并 headless 运行 rhythm 无脚本错。
- [x] 1.3 律动截图核对与文档：`rhythm_fp_play` / `rhythm_leader_play` 进行态截图无右侧判定文字、右侧有连击、顶部有里程碑（可用驱动造 10 连击截图）；RULES 追加本节记录；verification：截图查看 + RULES diff。

## 2. 切水果去生命

- [x] 2.1 `fruit_slice.gd`：删除 `hearts`/`HEARTS_MAX` 及 HUD 的「生命」与心形、结算页「剩余生命」、`--shot-state=result` 的 `hearts=7`；结束条件只保留 `timer_left <= 0.0`；炸弹命中与漏切只清零连击（分数/时间不变、游戏继续）；`_end_round()` 音效按 `score > 0` 选 success/fail；verification：`fruit_slice.tscn` headless 无脚本错，`--autostart --shot-state=play` 与 `--shot-state=result` 截图无生命元素、炸弹/漏果后分数与时间不变（可用驱动或回放确认）。
- [x] 2.2 自检核对：检查 `rules_selftest.gd` 等是否引用切水果生命/心形（无则不改）；如存在则按新规则更新；verification：`rules_selftest.gd`、`arch_selftest.gd`、`palette_selftest.gd` 全过。
- [x] 2.3 文档：RULES 追加切水果新规则（无生命、仅时间结束、炸弹/漏果只清连击）；verification：RULES diff 与 spec 一致。

## 3. 设置页版式与手势方案记录

- [x] 3.1 `view/home_pages.gd` 首页设置页排版：调整面板/行起点/行距与高亮条高度使 16 行互不重叠，末行「关闭」与底部提示留出间距；保持 16 行、顺序、`SETTINGS_ROWS` 与所有键鼠/手势索引行为不变；verification：`ui_acceptance.py --only home_settings` 三尺寸截图无重叠/截断。
- [x] 3.2 `view/runner_menus.gd` 跑酷暂停设置面板（15 行）：截图核对无溢出/重叠，必要时调整面板高度或行距（不改条目顺序与 `_settings_adjust`/`_settings_activate` 索引）；verification：暂停设置截图（可给 `runner3d` 加临时截图参数或脚本）显示 15 行与提示完整。
- [x] 3.3 手势方案仅设计：核对 `design.md` D4「手臂控制设置页方案」完整（单卡大字、左右切换、双手确认/调整、交叉双臂返回、高级子页）；确认本 change 不改 `home.gd`/`runner3d.gd`/`core/gesture_nav.gd` 的手势映射；verification：`git diff` 中手势相关文件无变化 + design.md D4 节存在。

## 4. 集成回归

- [x] 4.1 全量自检与校验：`rules_selftest.gd`（99 项）、`arch_selftest.gd`（56 项）、`palette_selftest.gd`（34 项）、`perception_selftest.gd`、`bounce_selftest.gd`、`ball_bounce_selftest.gd` 全过；`godot-check` 0 错误；verification：记录各命令输出。
- [x] 4.2 截图回归与判定不变：`ui_acceptance.py` 三尺寸重生成并查看律动/切水果/首页设置关键图无溢出/重叠；确认 `godot-runner/logic/` 与 `fitness-platform/` 无改动（判定不变）；verification：截图目录与 `git diff --stat` 结果。
