# Design

## Context

- 感知经 v2 UDP 帧给 13 个图像归一化点（DEBUG_IDX）：鼻 0、左肩 1、右肩 2、左肘 3、右肘 4、
  **左腕 5、右腕 6**、左髋 7、右髋 8、左膝 9、右膝 10、左踝 11、右踝 12；30 fps。
  `PerceptionClient.last_debug[0]` 可取 points / aspect / metrics / at。
- 现有事件里没有“运球/下拍”类动作；律动只有 STEP_* / HAND_* / RAISE_* / PUNCH 等。
- 曲目/难度/拍点/谱面生成：`RhythmData` + `ChartGenerator.generate()`；BGM 为
  `res://assets/audio/rhythm_{song}_{diff}.ogg`；判定窗口常量在 `logic/rhythm_judgement.gd`
  （PERFECT_WIN 0.12 / GOOD_WIN 0.28 / PERFECT_SCORE 100 / GOOD_SCORE 60 / COMBO_SCORE 2）。

## Goals / Non-Goals

**Goals:**
- 单人跟拍运球：准备（选曲/难度）→ 倒计时 → 进行 → 结算。
- 每个音符给出「左手/右手」提示，玩家对应的手下拍；检测到即判定，未拍/错手 → Miss。
- 检测结果在屏幕上可见：左右手下拍计数、命中/漏拍反馈。
- 首页解锁篮球卡；档案存 `best_basketball`。

**Non-Goals:**
- 不做双人、不做自定义歌曲、不做 3D 角色动画（先 2D 霓虹自绘 + 球）。
- 不改感知协议，不加新事件；下拍检测完全在游戏端用 `last_debug` 算。
- 不做变向走位/身体移动类判定（后续可扩展）。

## Decisions

- **下拍检测（纯逻辑 `logic/bounce_detector.gd`，可无头自检）**
  - 输入：手腕图像 y（0 上、1 下）与该帧游戏时间 t。
  - 平滑：`_y = lerp(_y, y, 0.5)`。
  - 幅度门限：`amp = clamp(0.09 * body_h, 0.045, 0.09)`，其中
    `body_h = ((ank_l.y+ank_r.y)/2) - ((sh_l.y+sh_r.y)/2)`（图像高度单位），
    随距离/身高自适应；身体上的人高约 0.6~0.75 → amp ≈ 0.054~0.068。
  - 状态机：armed 时跟踪最高点 `min_y`；当 `_y - min_y >= amp` → 触发一次下拍并 disarm；
    disarm 后跟踪最低点 `peak`；当 `peak - _y >= amp*0.5` → 重新 arm（回弹到位才允许下一次）。
    另有 0.25s 冷却（`t - last_fire`）。
  - 左右腕各一个实例；返回值是「此刻是否为该手的一次下拍」。
  - 局限：只看图像 y，不判手是否真的拍在球上；交叉/移动会被当作下拍——先用幅度+回弹门限，
    实测后再调（这也是本次要看「检查效果」的原因之一）。
- **谱面 → 手侧**：复用 `ChartGenerator.generate(song, diff)` 的 notes（时间/BPM/动作）。
  `step_1/step_2/hand_lu/hand_ld` → 左手；`step_3/step_4/hand_ru/hand_rd` → 右手。
- **判定**：每个 note 初始 pending。检测到某手的下拍时（用感知帧的 `t_event` 对齐后的歌曲时间）：
  在 pending 音符中找**同手侧**、时间差 ≤ GOOD_WIN 的最近一个 → 按 |dt| ≤ PERFECT_WIN 判
  Perfect，否则 Good，并计分/连击（100/60 + combo*2）；找不到则不消耗任何音符（错手不消耗）。
  每个 pending note 当 `song_t > time + GOOD_WIN` → 判 Miss、连击清零。
- **歌曲时间**：同律动，`--song_clock`：优先用 `bgm.get_playback_position() + since_last_mix -
  output_latency`（>0 且与本帧累计差 <2s 才采用），否则 `song_t += delta` 兜底。
- **倒计时**：4 拍（`sections[0].spb * 4`），显示 3-2-1 + 起拍提示。
- **界面**：2D 自绘（Control + `_draw`）。黑底霓虹圆环（与切水果同款）、地面线、弹跳的球
  （每拍触地：`y = floor - h * abs(sin(pi * beat_phase))`）、中央大提示「左手/右手」、
  判定词弹窗（Perfect/Good/Miss）、左上分数/连击/命中率、两个手侧检测计数「左 N · 右 N」、
  顶部 BPM/时间、CameraStatus 胶囊。
- **状态/输入**：ready→countin→play→result（+暂停）。←→ 选曲、↑↓ 难度、回车开始/再来一局、
  Esc 返回/暂停；鼠标左键=回车、右键=Esc（仅菜单，`_mouse_to_key` 同前两个场景）；
  手势导航复用 `GestureNav`（ready/result 激活）。
- **存档**：`ProfileStore` 新增 `best_basketball: {"score": int}`（DEFAULTS/_normalize/
  best_basketball()/save_best_basketball()）；结算 `record_session("basketball", 歌曲时长, kcal 估算)`。
- **首页**：GAMES 里篮球项 `locked=false, scene="res://basketball.tscn"`；
  `_game_card` 的 best 选择加 index 2 → best_basketball；`_load_bests` 读它。
- **截图参数**：`--shot= --shot-frame= --autostart --shot-state=ready|countin|play|result`
  （与切水果一致，便于出图验证）。

## Risks / Trade-offs

- 下拍检测的误报/漏报（手腕上下晃动、捡东西等）——幅度门限 + 回弹门限 + 冷却，先粗调；
  真实使用后按日志再调。
- 与律动共用谱面：谱面里的动作（踏步/伸手）被当作手侧使用，节奏密度与律动一致但语义不同；
  若难度不适配可后续单独出一份篮球谱。
- 判定用感知帧时间（30fps，±33ms），比键盘输入粗一点；判定窗 0.28s 有余量。
- 摄像头未连接/未 tracking 时无法检测：界面显示状态胶囊，跳过检测并全部 Miss。
