# Design

## Context

动机与现状依据见 `proposal.md`（Why）。实现侧约束（2026-12-31 核对）：

- 设计系统：`core/ui_style.gd` 已提供 `SAFE_MARGIN=24`、`safe_rect()`、`FEEDBACK_POPUP_DURATION=0.95`、`FEEDBACK_POPUP_SCALE_FROM=1.35`、`FEEDBACK_POPUP_SCALE_TIME=0.30`、`FEEDBACK_POP_SCALE/TIME`、`FEEDBACK_PERFECT/GOOD/MISS`、`feedback_color()`。
- 律动 UI 在 `view/rhythm_ui.gd`（host = `rhythm.gd`）：`hud_score`/`hud_combo` 在左上 `PanelContainer`（`hp`，位置 `(SAFE_MARGIN, SAFE_MARGIN)`）；`popup_label`（76*s，fp 模式锚右、`offset_left=-560*s..-24*s`、`top=vp.y*0.40`，领舞模式居中偏上）；`mode_label` 右上；`prompt_panel` 仅领舞可见；`layout_key` 只在视口/模式变化时重排（`_layout_ui`）。
- `rhythm.gd` 中 `show_popup` 调用：904 动作幅度评语、947「看提示哦」、953 Perfect、957 Good、965 连击、991「没关系，继续！」、1243 章节「主歌！」；`ui.set_prompt` 844/848/946/1262（提示面板，非飘字）。连击来自 `RhythmSession.combo`；`result["combo_milestone"]` 用 `Judgement.is_combo_milestone(combo)`（`COMBO_MILESTONES=[8,16,24,32,48,64,96,128]`，只驱动音效与旧飘字）。
- 切水果在 `fruit_slice.gd`：`HEARTS_MAX=10`、`hearts`、`_miss_fruit()`（扣心+清连击+「漏掉了」）、`_hit_object()` 炸弹（扣心+清连击+「炸弹！」）、`if timer_left <= 0.0 or hearts <= 0: _end_round()`、`_end_round()` 用 `hearts>0` 选成功/失败音效、结果页「剩余生命」行、HUD「生命」+心形、`--shot-state=result` 里 `hearts=7`。
- 设置：`view/home_pages.gd` 设置页 16 行 `y = 176 + i*29`，高亮 `Rect2(370, y-34, 540, 46)`（高 46 > 行距 29 → 压到相邻行），末行「关闭」`y=611` 与提示 `y=628` 相叠；面板 `Rect2(290,70,700,580)`。`view/runner_menus.gd` 的暂停设置是 700×680 面板 + 单 `Label` 15 行文本。
- 手势：`core/gesture_nav.gd` 只有 4 个动作 `left/right/confirm/back`（HOLD 0.4s 防误触，腕高指标校验）；`home.gd` 手势直接映射成 KEY_LEFT/RIGHT/ENTER/ESC，所以设置页只能「调当前行」不能「换行」；`runner3d.gd` 手势只在 lobby/select 激活，设置面板里不激活。
- 自检/截图：`tools/ui_acceptance.py`（19 页 × 3 尺寸，含 rhythm_fp_play/rhythm_leader_play/fruit_play/home_settings 等）；`tools/rules_selftest.gd` 检查判定/连击等，不直接测切水果生命。

## Goals / Non-Goals

**Goals:**
- 律动右侧只留连击读数；判定/提示/章节飘字不再出现；每 10 连击顶部中间「太棒了！」。
- 切水果无生命：仅倒计时结束；炸弹/漏果只清零连击；HUD/结算去生命文案。
- 首页设置页（16 行）与跑酷暂停设置面板（15 行）无重叠/截断；键鼠/手势语义、选项数与顺序不变。
- 在 design.md 固化一套「手臂控制设置页」简化方案（设计稿性质）。

**Non-Goals:**
- 不改任何动作识别、阈值、判定公式、计分、谱面生成、连击里程碑音效（`COMBO_MILESTONES` 保持）。
- 不改右上角「V 领舞儿童模式」标注（含义已口头解释：V 键切换 第一视角/领舞儿童模式）。
- 不实施设置页手势改造（仅设计记录）；不改键鼠/手势映射；不增删设置项。

## Decisions

### D1 律动反馈：判定词全撤，连击与里程碑各归其位
- 右侧：`hud_combo` 从 `hp` 面板移出，新建独立 `Label` 锚右、右对齐，放在模式标注下方（约 `top = vp.y*0.34..0.42`，`right = -SAFE_MARGIN`），字号沿用 54*s 级别；`hp` 只留 `hud_score`。领舞模式同样右对齐显示连击（不再有右侧飘字）。
- 判定/提示/章节/连击飘字：删除 `rhythm.gd` 的 6 处 `show_popup` 调用（904/947/953/957/965/991/1243 中判定与提示类），不再依赖 `popup_label` 显示判定词。
- 里程碑：复用 `popup_label` 改作「顶部中间里程碑提示」（fp 与领舞都居中于顶部，约 `y = SAFE_MARGIN + 80*s..`，不压 BPM 与提示面板），触发条件独立于 `combo_milestone`（音效不变）：`combo > 0 and combo % 10 == 0` → `show_milestone("太棒了！", UIStyle.FEEDBACK_PERFECT)`；沿用 `UIStyle.FEEDBACK_POPUP_*` 的弹跳/淡出；`RhythmUI.show_popup` 可保留为内部通用实现（或改名），但判定类调用全部删除。
- 为什么不用 `COMBO_MILESTONES` 改阈值：它会改变音效触发点并属判定/计分自检范围（用户只选每 10 连击的顶部提示，未要求改音效）；显示独立成 `combo % 10 == 0` 风险最小。
- 备选：把判定词移到顶部中间（未选）；只去 Miss（未选）。

### D2 切水果：去掉生命，只留时间与连击
- 删除 `hearts`/`HEARTS_MAX` 及所有扣减路径；`_miss_fruit()`：`combo=0`、`_flash=0.35`、「漏掉了」小飘字保留（提示仍有用）；`_hit_object()` 炸弹：`combo=0`、`_flash=0.6`、`fail` 音效、「炸弹！」小飘字保留。
- 结束条件改为 `if timer_left <= 0.0: _end_round()`；`_end_round()` 音效从 `hearts > 0` 改为 `score > 0`（有得分=success，无得分=fail）；结算页去掉「剩余生命」行，其余行（分数/切中/最高连击/最佳成绩）保留；HUD 去掉「生命」与心形；`--shot-state=result` 的 `hearts=7` 删除。
- 为什么保留小飘字：`+分`/`漏掉了`/`炸弹！` 是操作反馈不是生命机制；用户只要求取消生命并保留连击。
- 备选：炸弹扣时/扣分（未选）。

### D3 设置页版式（仅排版，不改交互）
- 首页设置页：面板加大到能容纳 16 行 + 提示（建议 `Rect2(290, 40, 700, 640)`）；行 `y` 起点上移到约 150、行距保持约 29–30；高亮条高度改为 ≤ 行距（约 28–30，垂直覆盖本行不压邻行）；「关闭」行与底部提示留出 ≥ 24px 间距（提示基线约 628–636）。保持全部 16 行、顺序、索引、`SETTINGS_ROWS`、Enter/←→/Esc 行为不变（`home.gd`、`_settings_adjust`、`_handle_key` 不因排版而改索引）。
- 跑酷暂停设置（`_build_settings_pause_ui`，700×680）：核对 15 行 + 底部提示不溢出；如溢出则加大面板或减小行高/字号（不改条目顺序与 `_settings_adjust`/`_settings_activate` 索引）。
- 验证：`ui_acceptance.py` 的 `home_settings` 在 1280×720 / 1024×768 / 1600×720 三尺寸重拍；跑酷暂停设置至少拍一张（可加 `--settings` 截图参数或临时脚本，若加参数按稳定接口实现）。
- 为什么不下调行数/不折叠：用户选了「只修重叠/排版，不改手势交互」；条目数与顺序保持不变。

### D4 手臂控制设置页方案（仅设计，本 change 不实施）
目标：老人/儿童不用瞄准、不用记很多手势，只靠「举手」就能把设置改完。约束：沿用现有手势词汇（左举/右举/双手上举/交叉双臂），复用 `GestureNav` 的 0.4s 保持防误触与底部进度环，不新增识别能力。

1. **进入设置即「单卡大字」模式**：屏幕中央一次只显示 1 个设置项（大标题 + 大号当前值 + `◀ ▶` 提示 + `第 k / N 项`），不再是一屏 16 行小字；底部常驻手势条与候选进度环（复用 `GestureNav` HUD）。
2. **选项目**：举左手 = 上一项，举右手 = 下一项（保持 0.4s 确认；手放下取消，防误触机制不变）。
3. **确认/进入**：双手上举 = 确认：开关项直接切换；数值项进入「调整态」（卡片变金色描边 + 提示「举左手减 / 举右手加 / 双手确认」）；「进入」类项目（延迟校准、摄像头验证、导出日志、高级）直接执行/进入。
4. **调整态**：举左手 = 减/上一个选项，举右手 = 加/下一个选项（步进沿用现有键盘步进，如音量 5、质量 1 档、镜像 10%）；双手上举 = 保存并退出调整态；交叉双臂 = 放弃本次调整。
5. **返回**：交叉双臂 = 返回上一级（高级子页）或关闭设置。
6. **条目分组（只移动位置，不改语义）**：主卡依次为 音乐音量 → 音效音量 → 画质档位 → 自适应画质 → 关卡主题 → 摄像头自动启动 → 手势导航 → 骨骼反馈 → **高级设置 ›**（内含 开发半速、镜像上/下、延迟校准、摄像头验证、导出日志包、日志目录）→ 关闭。主卡 10 项以内，常用项全在前。
7. **兜底**：键盘/鼠标仍完全可用（同一状态机）；`手势导航=关` 时只显示键鼠提示；设置值保存方式（`GameSettings.save_all()`）不变。

未采用：上下挥手选行（需新增手势识别、易误触）；长按/持续举双手调值（保持判定不可靠、儿童难控）。

### D5 自检与截图
- 律动判定/计分自检（`rules_selftest.gd`、`perception_selftest.gd`）保持通过说明「判定未变」；切水果生命相关无现成单测，新增/更新自检可在实施阶段按需补（如 `rules_selftest` 里对切水果无生命常量的引用）。
- 截图：`ui_acceptance.py` 重跑三尺寸；另拍律动 fp/leader 进行态、切水果进行态（`--autostart --shot-state=play`）与结算（`--shot-state=result`）、首页设置（三尺寸）与跑酷暂停设置（若可拍）。

## Risks / Trade-offs

- [去掉右侧判定文字后，Perfect/Good/Miss 的即时反馈变弱] → 命中爆闪/环形扩散/音效仍在（`_on_note_hit` 的 flash/burst 不动），领舞提示面板仍在；连击里程碑给正向反馈。
- [里程碑显示每 10 连击、音效里程碑仍按 8/16/24…] → 音效与文字会在部分节点错开；本次按用户选择只改显示、不动音效（音效属判定自检范围）；后续可另开 change 统一阈值。
- [切水果无生命后一局固定 2 分钟，儿童可能觉得长] → 保留原倒计时时长（改时长属玩法节奏，未要求）；结果页与连击仍给出目标感。
- [首页设置面板加大后在窄窗（1024×768）可能贴边] → 首页画布使用按宽度缩放（现有机制），三尺寸截图验收；若裁切则回退到减小行距方案。
- [跑酷暂停设置面板 15 行文字为单 Label 自动换行/溢出] → 先截图核对，必要时加大面板高度或分成两列/两组；不改索引与顺序。
- [手势方案写入设计但未实施，读者可能误以为已可用] → proposal/design/tasks 明确标注「本 change 不实施」，且 spec 用 No Gesture Setting Changes 约束现状不变。

## Migration Plan

- 无数据/格式迁移；仅 UI 与切水果规则调整。回滚：按提交回退即可（无存档兼容影响）。
- 实施顺序：律动 HUD → 切水果 → 设置版式 → 自检/截图 → RULES 记录。

## Open Questions

- 右上角「V 领舞儿童模式」标注的处理（改名/保留/去除）——用户看完第一视角后尚未答复；本 change 明确不改，留待后续决定。
- 设置页手势方案是否、何时实施——本 change 只记录设计。
