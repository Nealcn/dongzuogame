# 体感跑酷 RULES.md

> 规则固化文档（game-rules-core 规范）。每次改版先对照本文验收（game-testing），规则变更先改本文再改代码。
> 标注「现状」= 代码已实现数值；「目标」= 已定方向未实现，验收时按缺口报告。

## 1. 基本盘

- 引擎：Godot 4.3，Compatibility 渲染；3D 第三人称背影，单跑道，无横向移动。
- 输入：键盘（现状）/ 摄像头感知事件（目标，协议见 fitness-platform/docs/perception-protocol.md）。
- 帧率无关：所有移动/判定用 delta 时间积分，禁止按帧计数推进逻辑（现状：dist/movers 均 `SPEED * delta`）。
- 随机可种子化：路边道具随机摆放须可设种子复现（目标：现状 randf 未设种子，障碍顺序为固定表）。

## 2. 状态机

`lobby -> select -> countdown -> play -> result -> countdown(再来) / lobby(Esc)`

| 状态 | 进入条件 | 退出条件 | 画面 |
|---|---|---|---|
| lobby | 启动 / result 按 Esc | 回车 | 标题、最佳成绩、操作说明，Avatar 正面待机（面板靠左半屏，Avatar 站右侧可见，禁止遮挡） |
| select | lobby 回车 | 回车确认 | ←→ 切换人物（活力少女 / Fumiriya / 阳光小子占位），面板靠左、人物在右可见 |
| countdown | select 回车 | 3.6 秒后自动 | 3-2-1-GO 大字，重置本局 |
| play | countdown 结束 | lives <= 0 | 跑酷 HUD：分数/爱心/距离/连击/下一个预告 |
| result | lives <= 0 | 回车再来 / Esc 大厅 | 分数/距离/最高连击/消耗千卡/最佳对比 |

规则：状态转换必须显式（`_enter_state`），禁止静默跳转；非 play 状态场景静止、人物待机。

## 3. 障碍与动作（六种，星星分左右共七个判定项）

| kind | 障碍 | 动作 | 感知事件 | 键盘 | 颜色编码 | 提示文案 |
|---|---|---|---|---|---|---|
| mudpit | 污泥坑（宽深棕泥+气泡） | 跳 | JUMP | W / ↑ | 橙标签+棕泥蓝水光（未来=品红能量坑） | 跳过泥坑！ |
| bar | 红白横杆 | 蹲 | SQUAT | S / ↓ | 红 | 下蹲！ |
| star_left | 左上方金星 | 举左手 | RAISE_LEFT / HAND_LEFT_UP（别名） | Q | 金 | 左手摘星！ |
| star_right | 右上方金星 | 举右手 | RAISE_RIGHT / HAND_RIGHT_UP（别名） | E | 金 | 右手摘星！ |
| brick | 紫砖墙（带靶心） | 出拳 | PUNCH | F | 紫 | 出拳！ |
| beam | 独木桥 | 单脚平衡 | BALANCE | R | 青 | 单脚平衡！ |
| puddle | 浅水洼（小蓝水面） | 高抬腿 | HIGH_KNEE | T | 蓝 | 高抬腿过水洼！ |

硬规则：
- 星星左右必须与举手左右一致，错手不算成功。
- 泥坑 vs 水洼必须视觉+文案双区分：泥坑宽深棕色=跳，水洼浅小蓝色=高抬腿，禁止混淆。
- 障碍 3D 标签与 HUD 预告条文字同色编码。
- 障碍顺序现状固定表循环：mudpit, bar, star_left, brick, beam, puddle, star_right, mudpit。
  目标：程序生成 + 种子可复现，且生成间距保证可通过（见 §6）。

## 4. 判定窗口

坐标约定：人物 z=2.4，障碍由远（负 z）向近移动，速度 SPEED=8.5 m/s。

| 规则 | Trigger | Condition | Effect | Edge case |
|---|---|---|---|---|
| 动作触发 | 按键/感知事件 | 最近未判定障碍 z ∈ (-7.0, 1.4) 且 kind 匹配 | 该障碍 cleared=true，播放动作+音效 | 窗口外按键只播动作不判定；错动作不 cleared |
| 结算成功 | 障碍 z >= 1.4 | cleared=true | combo+1，得分 50+combo*5，飘字，成功音（音调随连击 +4%/连） | — |
| 结算失败 | 障碍 z >= 1.4 | cleared=false | combo=0，lives-1，红闪+震屏+撞击音 | lives 归零立即进 result |
| 预告 | 每帧 | 取最近未 done 障碍 | HUD「下一个：文案」同色显示 | 无障碍时不显示 |

判定窗口换算时间：z ∈ (-7.0, 1.4) 共 8.4m，8.5 m/s 下约 0.99 秒反应窗。
摄像头版目标：感知事件 amplitude 参与计分/动画强度；判定宽容度按真人延迟（识别+传输约 100-200ms）放宽窗口下限，实测后回写本文。

## 5. 生命 / 计分 / 连击 / 里程碑

- 生命：3 条命，失败扣 1，无无敌时间（单跑道障碍间隔足够，不连扣同一障碍：done 标记防重复结算）。
- 计分：成功得分 = 50 + combo*5（combo 先 +1 后计分）；无上限。
- 连击：连续成功累积，失败清零；combo 每满 5 播放连击乐句；记录 max_combo。
- 里程碑：每 100m 播放里程碑音，milestone_m += 100。
- 结算消耗估算：kcal = dist*0.055 + max_combo*0.4（粗估，文案须带「约」）。
- 重开重置：score/combo/max_combo/dist/lives/resolved/milestone 全部归零，障碍位置与标记重置；最佳成绩保留。

## 6. 速度与生成（难度曲线）

- 现状：SPEED 恒定 8.5 m/s；障碍初始 z=-26 起、间距 19m，循环回收（z>16 时 z-=168 并重置标记）。
- 生成间距保证可通过：相邻障碍时间间隔 = 19/8.5 ≈ 2.24 秒，必须 >= 动作时长+反应时间下限 1.2 秒，任何速度下成立。
- 目标速度递增：每 200m +0.5 m/s，上限 12 m/s；递增时同步放大障碍间距保持时间间隔 >= 1.6 秒。未实现，验收记缺口。
- 路边道具（树/房/栅栏等）只做视觉，不参与判定，禁止遮挡跑道与障碍提示。

## 7. 存档

- 文件：`user://best.json`，字段 {score, dist}。
- 写入：进 result 时，若本局 score > best.score 则覆盖（dist 随分数一并更新）。
- 读取：启动时读入，lobby 与 result 显示；文件缺失/损坏按 {0,0} 处理不崩溃。
- Web 版存浏览器 IndexedDB，换浏览器/清缓存重置，属已知限制。

## 8. 输入规则

- play 状态按键即时触发动作，无输入缓冲（现状）；同一障碍窗口内可多次按键，只有匹配 kind 的 cleared 生效。
- 非 play 状态动作键无效；回车=确认/开始/再来，Esc=result 回大厅，←→=选人。
- 目标：摄像头事件与键盘走同一 `_do_action(kind)` 入口，判定逻辑不分来源。

## 9. 验收清单（game-testing 对照项）

1. 状态机五态转换与文案正确，无静默跳转。
2. 七个判定项逐个：窗口内对动作成功、错动作/不动作扣命、星星左右不错位。
3. 计分公式、连击清零、满 5 连击音、100m 里程碑逐项核对。
4. 3 命扣完进结算，结算数字与本局一致，最佳成绩存档读写正确。
5. 障碍间距时间间隔 >= 1.2 秒；回收后标记重置不重复结算。
6. 30/60/144 FPS 下距离推进与判定结果一致（帧率无关）。
7. 视觉：描边连续无虚线点点、人物四肢完整（无腿消失）、泥坑/水洼可区分、HUD 远距离可读。
   补充（2026-12-29 显示优化）：窗口放大/宽屏/4K 下 HUD 贴边、字号随缩放可读；星星不被自身标签遮挡；泥坑/水洼在两个主题下都能一眼区分；远景雾生效（地平线无硬接缝）；远处路缘/虚线不闪烁；退出双人后大厅无残留道具。
8. 音效：成功/失败/连击/里程碑/BGM 触发正确不爆音。

## 10. 双人分屏与道具（2026-12-29 原型）

- 入口：大厅按 1 单人 / 2 双人（Tab 切换），回车进选人；双人时 P1 用所选人物，P2 自动用下一人物（命令行 --model2 可指定）。
- 分屏：左右 SubViewport 各一半、独立 World3D，每人独立跑道/障碍/HUD/命数/分数/连击/距离；分隔为世界内中央隔离带（奶油路缘+绿化带+玩家色彩旗，P1 右缘/P2 左缘拼合于画面正中），禁止屏幕层级竖线；底部 P1 蓝/P2 橙标，中央奶油色计时牌。
- 键盘：P1 W跳 S蹲 Q左手 E右手 F出拳 R单脚 T高抬腿，空格用道具；P2 ↑跳 ↓蹲 1左手 2右手 3出拳 4单脚 5高抬腿（主键盘/小键盘均可），回车或小键盘0用道具。
- 对局：每人 3 命；一方命尽立即结束对方获胜；90 秒到时按分数、再按距离判胜负，平局明示。结算对比分数/距离/最高连击/剩余命，回车再来、Esc 回大厅。
- 道具获取：摘星成功必得，或每累计 3 次成功得一个；已有道具时再得 +20 分不替换。随机四种，HUD 显示道具与触发键。
- 道具效果：滑行路=5 秒速度 x1.45 且自动通过障碍（滑板视觉+侧展姿态）；加砖墙=对方跑道前方加一块砖墙，放置避开现有障碍保持 >=7m 间距、一次性不循环；护盾=抵一次扣命（连击仍清零）；双倍分=30 秒成功得分 x2。
- 判定规则与单人一致（§3-§6），道具砖墙按最近障碍判定，星星左右不错位。
- 性能档：分屏关描边 next_pass、MSAA 2X、路边道具与路段减量、阴影距离 45m；总像素与单人相同但 draw call 约双倍，N100 实机帧率待验证。
- 演示：--demo2p 自动双人（道具自动使用），--record2p 录制版对局缩短为 15.5 秒。

## 11. 关卡主题（2026-12-29 小样）

- 主题：田园（pastoral，默认）/ 未来赛道（future，科幻霓虹）。大厅按 T 切换，重建场景生效；单人双人共用同一选择；命令行 --theme=future 可直达。
- 主题只换视觉，不换规则：判定窗口、计分、障碍种类与动作对应、颜色编码语义（橙跳/红蹲/紫拳/金星/青单脚/蓝水洼）两主题一致，禁止主题间判定差异。
- 未来赛道视觉：灰白赛道+黄边线+蓝色发光导引线、两侧发光护栏、深蓝夜空+城市剪影+星空、路边灯柱/全息牌/悬浮光环；障碍科幻化（能量坑/能量横杆/全息砖墙/光星/发光独木桥），提示标签文案不变。
- 双人分隔：世界内隔离带（田园=绿化带+彩旗；未来=中央能量墙，半透明蓝+滚动能量流 shader）与画面正中细竖线并存；竖线必须锚点居中（anchor 0.5、offset ±2px、奶油白半透明）随窗口宽度自适应，禁止写死像素位置。
- 性能：能量墙/全息牌为单个 shader 面片，辉光阈值未来主题 0.85；分屏仍关辉光（性能档），能量墙靠 shader 自发光呈现。N100 实机帧率待验证。
- 辉光说明（2026-12-29 核实）：Compatibility 渲染器的辉光是单级 12-tap 模糊 + clamp(0,1) + 硬编码 screen 混合（LDR 源），glow_blend_mode/glow_bloom/glow_levels 基本无效，只有 glow_intensity 与阈值有效。未来赛道改用深板岩路面（0.30/0.25）避免过曝，自发光物件靠 emission + 阈值呈现霓虹。
- 双人外侧：分屏双方跑道外缘同样有路缘/护栏/木栏（田园），未来主题外侧为发光护栏，与单人「两侧护栏」一致。

## 12. 开发慢速（2026-12-29）

- 默认正常速度；大厅按 F9 开/关开发慢速，命令行 `--slow` 可启动即开启。
- 开启后 `Engine.time_scale=0.5`，障碍移动、人物动画、粒子与 UI 同步 0.5x；判定窗口的空间范围与计分规则不变，只是反应时间变长。
- 大厅显示半速开/关，游戏 HUD 显示「半速」标记；主题重载后保持选择，重新启动默认关（除非带 --slow）。

## 13. 角色与画质（2026-12-29）

- 角色共 5 个：活力少女 / Fumiriya / 机器人 / 雪人 / Q版少女，选人 ←→ 切换；双人 P2 自动取下一人物。
- 机器人（Quaternius RobotExpressive，CC0）与雪人（Quaternius Ultimate Monsters Yeti，CC0，不染色改名）用模型自带动画：跑/跳/出拳/挥手摘星（左右不分）/雪人 Duck 蹲；机器人蹲为卡通压扁；单脚平衡叠加侧平举、高抬腿加速跑。判定/计分与 VRM 角色一致。
- Q版少女为比例演示：同少女模型骨骼比例改大头（头 x1.9）小身（四肢 x0.72），髋高靠触地校正适配；非独立模型。
- 画质档（毛边修复）：高=MSAA4+FXAA+1.25x 超采样 + 4 级联阴影/60m/4096，中=MSAA2+FXAA + 2 级联/45m/2048（默认），低=关 AA+0.85x + 2 级联/35m/2048；大厅 F10 切换、--quality=0/1/2 直达。N100 核显 1080p 建议中档。双人视口高档封顶 MSAA2+FXAA+1.0x。
- 远景裁剪：路边道具、路面段、障碍设 visibility_range_end=110（雾终点 105m + 余量），超出不提交绘制；未来主题城市剪影（楼/窗/星空）改 MultiMesh。
- 阴影：高=4 级联，中/低=2 级联；阴影贴图 2048（中/低）。
- 描边：Box/Cylinder 硬边模型改「平滑法线外壳」（按位置焊接平均法线外扩），不再用面片法线 next_pass，棱角处连续不裂。
- 描边颜色融合：MToon/toon 描边改柔和紫灰并提高光照混合，不再纯黑贴纸边。

## 14. 设置 / 暂停 / 新手引导（2026-12-29 v20）

- 设置入口：大厅按 O，或暂停菜单选「设置」。↑↓ 选择、←→ 调整、回车确认、Esc 返回。
- 设置项：音乐音量、音效音量（0-100，步进 10）、画质档位（与 F10 同一档位）、关卡主题（与 T 同一选择；大厅改即重载生效，暂停中改回大厅生效，不打断本局）、开发半速（与 F9 同一开关）、键位查看、新手引导入口。
- 设置存档：`user://settings.json`，字段 {music_volume, sfx_volume, quality, theme, dev_slow, tutorial_done}；启动加载，命令行参数（--quality/--theme/--slow）覆盖存档；文件缺失/损坏用默认值不崩溃。Web 版存浏览器 IndexedDB。
- 暂停：单人/双人游戏中 Esc 打开暂停菜单（继续/重新开始/设置/回大厅，↑↓+回车，Esc 继续）。暂停时 `Engine.time_scale=0` 全局冻结（障碍/动画/粒子/UI/双人同步停），BGM 暂停；继续后恢复原速度（含半速设置）。
- 新手引导：首次进入（tutorial_done=false 且非演示）自动进入；大厅按 H 或设置内可重进。逐个练七个判定动作（跳/蹲/左手/右手/出拳/单脚/高抬腿），当前障碍展示在人物前方，提示条显示动作+按键+要领，成功有飘字/粒子/音效反馈后自动下一项，错动作提示重试；Esc 跳过。全部练完标记 tutorial_done 并进选人。键盘版先行，文案预留摄像头版（「直接做这个动作」）。
- 状态机扩展：`tutorial` 为独立状态，不计分不扣命，判定不走正式窗口；正式判定规则（§3-§6）不变。
- 演示：`--record-v20` 自动走设置→引导→游戏→暂停→继续。

## 15. KayKit + Quaternius 角色组（2026-12-29 v21）

- 角色共 9 个，选人 ←→ 切换，双人 P2 自动取下一人物：游侠 / 骑士（KayKit Adventurers，CC0，藏武器盾牌）为默认主角组，休闲女孩 / 休闲男孩（Quaternius Ultimate Animated Character，CC0，材质校正为运动配色）补充，活力少女 / Fumiriya / 机器人 / 雪人 / Q版少女保留可选。默认 sel_idx=0 游侠，双人默认游侠 vs 骑士。
- native 角色动作映射（MODEL_ANIMS）：跑/跳/出拳/摘星用模型自带 clip（KayKit Running_A/Jump_Full_Short/Unarmed_Melee_Attack_Punch_A/Cheer；Quaternius Run/Jump/Punch/Victory）；蹲无专用 clip，程序叠加屈膝屈髋+躯干前倾+双臂前伸+压扁（雪人用 Duck）；摘星左右靠手臂方向叠加区分（斜上举，防 Q 版短臂被头挡）；单脚=慢跑+侧平举+提膝叠加；高抬腿=加速跑+交替提膝叠加。判定/计分与 VRM 一致。
- 骨骼别名：KayKit 小写骨骼（upperarm.l 等）与 Quaternius Fist.L/R 已加入 avatar.gd ALIASES，真人镜像骨骼流可映射；set_bone_direction 改用子骨骼方向计算肢体朝向（KayKit/Quaternius 骨骼 Y 轴非肢体方向）。
- 缩放/触地：KayKit x0.62、脚底偏移 0.16m；Quaternius 女 x0.505/男 x0.487、偏移 0.01m；统一约 1.6m 占屏。toon 描边本地宽度 KayKit 0.018、Quaternius 0.022。
- 许可证：assets/LICENSE-KayKit.txt、assets/LICENSE-Quaternius-Casual.txt（Quaternius 文件经 GitHub 镜像取得、官方包 CC0，材质压暗已在代码校正，正式发布前建议官方包复核）。

## 16. 游戏选择与音乐律动跟练（2026-12-30 v22）

- 大厅按 G 切换游戏（体感跑酷 / 音乐律动跟练），回车进入所选游戏；选择跨场景保留，
  律动 Esc 回大厅后仍停留在律动选项。命令行 `--rhythm` 直达律动，`--record-v22` 录制演示。
- 律动为独立场景 rhythm.tscn，复用 Avatar 领舞（KayKit 游侠默认）与感知事件路由；
  规则细节见 RULES-rhythm.md（BPM 三段递增、七动作、Perfect/Good/Miss 儿童宽松窗）。

## 17. 画面六技升级（2026-12-30 v28）

- 程序化表面：草地/土路/泥坑/水洼/未来板岩/紫砖墙使用 tools/make_surface_textures.py
  生成的可平铺贴图（噪点 albedo 调制 + 法线 + 粗糙度，assets/textures/，256px）。
  albedo 为近白调制不改色相；泥坑低粗糙湿润反光、水洼/板岩半光滑、草地土路近哑光，
  高光由 toon shader 粗糙度驱动。纯色块地面禁止回退。
- 调色：饱和度田园 1.07 / 未来 1.12（>=1.0 治偏灰），亮度 0.98，对比度 1.05，
  环境光田园 0.24 / 未来 0.26（首帧实测 0.34 过曝发白回调）。跑酷色板 RunnerData.PALETTE 16 色内，新增颜色先入板；全站分模式色板见 §37。
- 颜色编码变更：拳=紫（原橙），跳=橙，两者禁止同色系；§3/§11 已同步。
- 柔和阴影：shadow_blur 随画质档 0.8/1.3/1.8，shadow_opacity 0.70，
  bias 0.18 / normal_bias 0.9 防法线地面痤疮。
- 粒子：脚下扬尘 30 粒；环境漂浮层（田园落叶/未来霓虹微尘）36 粒环绕玩家，
  分屏减半；田园命中附加落叶爆发。粒子总量受 N100 约束，新增须报数量。
- 性能：贴图共 15 张约 0.7MB，材质缓存共享；shader 表面分支只在地面/障碍材质启用。

## 18. 规则层抽取（2026-12-30 架构阶段2）

- 纯逻辑层 `logic/`（无节点/UI/音频，可无头测试）：
  `judgement_system.gd`（判定窗/得分/道具资格/砖墙放置/消耗纯函数）、
  `run_session.gd`（一局状态：分数/连击/生命/距离/里程碑/道具计时，
  信号 milestone_reached/obstacle_resolved/item_granted/item_used）。
- runner3d.gd 只做表现：状态经属性委托 session，监听信号做飘字/粒子/音效/震屏，
  障碍节点 meta（done/cleared/triggered）仍为表现层标记，判定吃快照字典。
- 玩法数值不变（§3-§6/§10）；无头测试 `tools/rules_selftest.gd`
  合成事件断言验收项（窗口边界/星星左右/计分/护盾/道具/里程碑/帧率无关）。

## 19. 风格统一（2026-12-30 v29，方向A明亮扁平）

- 障碍语法：地面动作色垫 + 厚实主体 + 单字圆形徽章（跳/蹲/左/右/拳/衡/抬，
  动作色圆盘+白环+白字）。文字标签只留最近一个未判定障碍，其余靠徽章+色垫+形状；
  教学状态标签照常显示当前障碍。
- UI 一套化：白色圆角卡（_white_card）+ 玩家色底边（P1 蓝 / P2 橙）+ 柔和投影，
  HUD 分数/预告、大厅/选人/结算、设置/暂停、教学、双人计时/结算统一；
  白卡上文字深色、红心、连击橙。禁止回退深蓝/奶油混搭面板。
- 玩家色：脚下光环与 HUD 强调色同色（P1 蓝 / P2 橙），呼吸脉冲。
- 远景：三层剪影山（远浅近深、压扁剪影）+ 扁底云，替圆锥山/球云；未来主题不变。
- 右上摄像头状态小窗占位：状态点（灰未连接/黄等待真人/绿已连接）+ 真人画面预留框，
  状态由 PerceptionClient 帧新鲜度驱动；摄像头联调后换真人画面/骨骼流。
- 角色保留现有分工不删（跑酷 KayKit 主角、篮球 Casual、机器人/雪人可选）；
  跑酷色板仍 16 色内（RunnerData.PALETTE），全站分模式色板见 §37；新增颜色先入对应模式色板。

## 20. 去掉障碍文字提示（2026-12-30 v30）

- 正式跑酷去掉跳/蹲/拳等单字徽章与文字标签提示（含指向箭头），
  靠地面动作色垫 + 障碍形状/颜色区分动作；HUD 预告条保留。
- 教学模式保留徽章+文字标签提示当前障碍，练完自动隐藏。

## 21. 通用首页（2026-12-30 v31，C 电视大屏式 + A 顶部数据条）

- 启动入口为首页 `home.tscn`（project.godot main_scene）；顶部数据条账号区
  （头像首字母/昵称/等级/今日时长/热量/连续天数）读 `user://profile.json`，
  缺失写默认值（Neal Lv.12 / 25 分钟 / 186 千卡 / 7 天），暂无真实运动累计写入。
- 游戏大卡片横向：体感跑酷/音乐律动跟练可进，篮球运球/太极八段锦锁定
  （回车抖动 + 「敬请期待」提示）；最佳成绩读现有存档
  （跑酷 `user://best.json`、律动 `user://rhythm_best.json` 取各曲目难度最高），
  无成绩显示「尚未游玩」。
- 底部入口成就/周报/设置：成就/周报为占位页（功能开发中）；
  设置与跑酷共用同一份静态设置状态与 `user://settings.json`
  （音乐/音效/画质/主题/开发半速），首页改完进游戏即生效，禁止再写一份设置存储。
- 键盘：←→ 选择、↑↓ 在游戏行/底部入口行间切换、回车进入；
  游戏内 Esc 回首页（跑酷大厅 Esc、律动选歌/暂停 Esc/B），
  跑酷暂停菜单「回大厅」仍回跑酷大厅，再 Esc 回首页。

## 22. 架构阶段3（2026-12-30）
- 双人协调抽到 `core/match_controller.gd`（MatchController 持有两份 RunnerView+分屏+计时+结算），`embedded` 更名 `split_view`，runner3d 脚本类名 RunnerView；单人=1份视图。
- 输入路由 `core/input_router.gd`：player_id 键位表 + 感知事件->kind 单一来源；双人感知按 player_id 路由（协议 v2 前默认 P1）。

## 23. 架构阶段4（2026-12-30）
- 数据资源化：`data/runner_data.gd`（角色/障碍/道具/教学）、`data/rhythm_data.gd`（动作/曲目/难度）单一来源，游戏脚本只留别名；新增角色/障碍/曲目改数据不改主循环。
- 枚举状态机 `core/state_machine.gd`：跑酷/律动状态枚举+允许转换表，非法转换拒绝警告，同状态重入合法；对外字符串名不变。
- `core/save_store.gd` 版本化存档（{version,data}，旧格式迁移，损坏回退默认）；`core/game_settings.gd` 设置单一来源，首页/跑酷/律动共用。
- 自检 `tools/arch_selftest.gd` 15 项。

## 24. 架构阶段5（2026-12-30）
- 合批：路面段（42段×4-6盒）/双人绿化带彩旗/能量墙与护栏立柱按材质合并 MultiMesh（`_batch_box/_finalize_batches/_update_batches`），锚点仍随 movers 滚动回收；城市剪影此前已合批。路边模型道具（树/房）为异构模型未合批。
- 随机种子：场景随机走 `rng`（默认种子 20261230，`--seed=N` 覆盖），路边景物可复现。
- 演示/调试外置：录制流程与观测工具移到 `tools/dev/dev_harness.gd`（DevHarness），游戏逻辑只留开关字段与调用点。
- 2D pygame 遗留归档 `fitness-platform/legacy/`，README 主入口改为 Godot+感知端。

## §25 视图拆分/成就周报/amplitude（2026-12-30）
- runner 视图层拆分：view/runner_scene.gd（场景生成/材质/障碍）→ view/runner_menus.gd（菜单设置暂停教学）→ view/runner_hud_fx.gd（HUD/特效/音频）→ runner3d.gd（主循环/Avatar/输入协调），行为不变。
- 成就周报真实累计：core/profile_store.gd 按日 history 记录时长/千卡/次数（跑酷结算 play_seconds+session.kcal，律动结算 song_dur+summary.kcal，演示不计），首页今日/连续天数、成就 8 项、周报周一至周日柱状图由此派生。
- amplitude 动作质量：感知幅度驱动动画包络（0.45+0.55amp）、成功粒子数量与飘字评价（≥0.8 完美动作/≥0.5 不错继续/<0.5 再深一点），不进计分；键盘默认满值不评价。

## §26 摄像头预备五项（2026-12-30）
- 延迟校准：`latency_calib.tscn` 跟拍 8 拍（90BPM+4 拍预备），偏差去极值均值存 `latency_offset_ms`，PerceptionClient 判定时刻整体提前补偿；入口首页/跑酷设置。
- 双人多数姿态：感知端 `--players 2` 走 Tasks PoseLandmarker num_poses=2（需 pose_landmarker.task 模型文件），髋中心最近邻+速度预测保持身份，左 P1 右 P2，交叉换位 swapped 提示不静默交换；协议 v2 `players[]`（id/status/calib/pose/events）+顶层 P1 兼容；每人独立检测器基线冷却；游戏按 player_id 路由，双人分屏双 Avatar 分别镜像。
- 镜像混合：设置滑杆 mirror_upper（默认 100%）/mirror_lower（默认 30%），镜像姿态与程序动画按骨骼分组 slerp 混合。
- 摄像头状态：`core/camera_status.gd` 共享 HUD + 跑酷小窗，状态 disconnected/no_frame/no_person/calibrating（进度%）/waiting/swapped/tracking。
- PAUSE 检测器：双腕胸前交叉（越中线、髋~肩高）保持 0.5s 触发，解开复位；跑酷/律动已接暂停。
- 待实机：Tasks 双人帧率/身份稳定性、PAUSE 阈值、镜像比例手感、校准偏差真实值、UDP Windows。

## §27 打磨五项（2026-12-30，不做速度递增）
- 音效 BGM 升级：跑酷 BGM 改 16 小节 120BPM 分段编曲（前奏/主歌/副歌/收尾，
  tools/make_runner_bgm.py 生成 bgm_loop.ogg 无缝循环，替 16s wav）；
  音效分层 play_sfx_layered（成功=主音+金币+高八度闪光，撞击=撞击+失败+低频垫，
  里程碑三层）。
- 性能自适应画质：core/adaptive_quality.gd 纯逻辑，帧率 <45 持续 2s 降一档、
  >57 持续 8s 升一档（不超用户设定画质上限），调整后 3s 冷却防抖；
  设置「自适应画质」可关（关=固定设定档）。跑酷/律动共用，演示录制不参与。
- 障碍种子生成保证可过：logic/obstacle_generator.gd 同种子同序列（--seed 同步），
  16 个障碍循环，间距按动作恢复+准备时间（>=1.75s，难切换更长）保证可过，
  7 种动作全覆盖、不三连同，validate() 循环校验（含末尾->首个间距）。
- 律动新歌：《晨光跃动》第三首，三难度谱面约束校验通过（见 RULES-rhythm §11）。
- 多档案切换：user://profiles.json 多档案（最多 6 个），首页「档案」入口
  ↑↓选择/回车切换/N 新建（预设家人名），各档案独立历史/成就/跑酷与律动最佳；
  旧 profile.json+best.json+rhythm_best.json 首次自动迁移为第一个档案。

## §28 感知端打包守护（2026-12-30）
- 守护单例 `core/perception_supervisor.gd` 挂根节点跨场景：首页/感知客户端创建时 ensure，游戏自动拉起感知进程，退出回收。
- 查找顺序：游戏 exe 同目录 `perception/perception.exe`（PyInstaller one-folder）→ 同目录 `perception.exe` → 开发期同级 `fitness-platform/perception/mediapipe_source.py` 系统 Python。外部已手动启动（帧新鲜）不重复拉起。
- 心跳：进程存活 + 帧新鲜度。崩溃退避重启 0.5→1→2→4s 封顶（5 秒内恢复），连续 10 次失败放弃并游戏内提示；假死断流 >5s（启动宽限 12s）杀掉重启；健康 30s 计数清零。
- 设置「摄像头自动启动」开关（首页/跑酷设置，默认开），摄像头序号存档 `perception_camera`；`--no-perception`/演示/录制/headless 不拉起。
- 打包配置 `fitness-platform/perception/packaging/`：perception.spec（one-folder）、requirements-perception.txt 依赖锁定、build_windows.bat、README-打包说明.md。Windows 实机构建待验。
- 验证：架构自检新增守护决策 10 项（36 项全过）；真进程崩溃测试 `tools/supervisor_crash_test.gd` 注入立即退出进程，自动重启 2 次 PASS。

## §29 摄像头验证页（2026-12-30）
- 独立场景 `camera_check.tscn`，首页底部「验证」入口：左骨骼叠加
  （绿左橙右、镜像显示、取景参考框、双人 P2 半透明），右 KayKit 角色
  实时镜像；16 动作计数（蹲/跳/踏1-4/手四方位/举手/出拳/平衡/抬腿/
  暂停，最近动作高亮）；感知 FPS/推理 ms/延迟/帧数/丢弃/校准进度；
  阈值条（髋高/左右腕过肩/踝离地，橙线=触发阈值）。
- 数据：协议每玩家 `debug {points, metrics}`（13 骨骼图像点+阈值指标，
  不传画面流）；感知端/模拟器同步产出，客户端校验钳制。
- Esc 返回首页 · R 清空计数 · Tab 单/双人期望；--demo-check 合成演示。
- 待实机：真人骨骼稳定性、阈值条与触发一致性、UDP Windows 路径。

## §30 帧时间剖析与瓶颈优化（2026-12-30）
- 剖析工具 `tools/dev/perf_profile.gd`：逻辑微基准（手动步进 _process 中位数）+
  场景普查 + 渲染计数/拆解。软件渲染帧时无参考，渲染只看 draw/图元。
  用法：`godot --headless --path . --script tools/dev/perf_profile.gd -- --mode=runner|runner2p|rhythm|rhythm-leader`，
  渲染计数加 xvfb + `--render`。
- 基线（优化前）：逻辑中位 跑酷单人 0.471ms / 双人 1.039ms / 律动第一视角
  0.518ms / 领舞 0.451ms；渲染跑酷 849 draws / 281651 prims，阴影通道占
  33% draws / 40% prims（最大头），粒子/HUD/Avatar 均小。
- 剖析发现真 bug：状态机缺 lobby->countdown，分屏玩家 _ready 直进倒计时被拒
  卡 lobby（录制/fxshot 同理）；已补转换 + 架构自检回归项（40 项）。
- 优化：金星旋转改缓存节点列表（原每帧 16 障碍 get_meta 缺失 meta 刷 ERROR，
  双人 28 条/帧）；合批并行数组免字典查找（77->54us）；movers wrap/is_obstacle
  平行缓存免 get_meta；小装饰（草/花/蘑菇）与房子细节关阴影投射
  （casters 381->237）；律动 demo 扫描早退（原每帧全表 225）。
- 优化后：逻辑 跑酷 0.218ms（-54%）/ 双人 0.566ms（-46%）/ 律动 0.235ms /
  领舞 0.150ms；渲染跑酷 763 draws（-10%）/ 258475 prims（-8%）。
  逻辑远低于 16.67ms 预算，N100 瓶颈在渲染（阴影/MSAA/glow），靠自适应画质档兜底，实机帧率仍待验证。

## §31 脚贴地修复（2026-12-30）
- 根因三叠加：①路面盒顶 y=0.045 高于鞋底基准 y=0，Casual/机器人/雪人鞋被吞 4.5cm；
  ②旧机位 (0,2.45,5.15) 人物 z=2.4 脚底投影贴画面底边，前方路面遮小腿以下；
  ③_ground_avatar 写 avatar.position.y=ground_offset 覆盖 MODEL_Y_OFFSET（KayKit 沉 0.16m），
  且 native 角色根本不走触地校正、双脚 AO 被隐藏。
- 修复：路面/边线/虚线整体下移使路面顶 y=0；接触阴影/光环/脚 AO 贴 y≈0.02；
  机位后移上抬单人 (0,2.60,6.10)/分屏 (0,2.75,6.50) pitch -15°，脚底落在画面约 85% 高；
  ground_offset 改为相对 MODEL_Y_OFFSET 的修正量；逐角色脚踝贴地高度 MODEL_ANKLE_Y
  （tools/dev/ground_probe.gd 实测：KayKit 0.250/Casual 0.021/机器人 0.010/雪人 0.028/VRM 0.090）；
  native 角色只防穿地不拉回腾空，切换角色重置 ground_offset。
- 验证：九角色 idle/run 截图脚均贴地可见（展示58-脚贴地.png）；规则 93/架构 40/感知自检全过。

## §32 碰撞/穿模全面审计（2026-12-30）
- 地面色垫顶 0.0575->0.005、泥坑/水洼盘顶 ~0.09->0.02、平衡木垫顶 0.08->0.01：脚踩过不沉。
- 砖墙/金星/失败平衡木在 z>2.0（人物 z=2.4）隐藏本体，不穿人物与镜头；循环/重置恢复可见。
- 平衡木成功人物升到木顶 0.69 通过（旧版木穿身），滑行板人物升 0.08 站板面。
- 横杆 1.72->1.86 高个角色蹲下不碰头；金星降到 (±0.85,2.05) 手能摘到。
- 双人分隔（绿化带/能量墙 x=±2.42，内缘 2.11）与人物无接触，截图验证。
- 律动：领舞 LEADER_Y 0.34->0.39 脚不沉舞台内盘；脚印方块目标 y 0.16->0.20 不穿边框；
  手球目标 z +0.18 停在目标圈前方，轨道环不穿圈面；四方块/四圈相邻不重叠。
- 验证：展示59-穿模审计.png 逐项截图（六障碍/双人/律动/领舞/未来主题）。

## §33 字体构建检查 + 日志系统（2026-12-30）

- 字体检查 `tools/check_font.py`：扫描 .gd/.tscn/.cfg 字符串字面量（排除 addons/tools/注释）
  vs 子集 cmap，缺字列清单退出码 1；`--fix` 从完整 NotoSansCJK-Bold 源字体一键补子集
  （保留现有字形 + 动态兜底字：档案名/日期单位）。架构自检同口径扫描，缺字即 FAIL。
  首跑抓到验证页「肩」等 3 个真缺字，已补至 1231 字形。
- 日志 `core/game_log.gd`（GameLog）：结构化行 `时间 [等级] [标签] 消息`，
  落盘 `user://logs/game-日期.log` 按日轮转、保留 14 天、单日 2MB 轮转 .1、逐行 flush。
  等级 DEBUG/INFO/WARN/ERROR（release 不记 DEBUG）。埋点：启动头、感知守护拉起/崩溃/假死/放弃、
  感知接收绑定、存档失败、非法状态转换、自适应画质升降档、长帧/持续低帧、窗口关闭。
  首页设置新增「导出日志包」（zip 含全部日志+引擎 godot.log+环境说明）与日志目录路径行。
  Godot 4.3 无自定义 Logger API，引擎自身错误靠 godot.log 随包导出。

## §34 手势导航（2026-12-30）
- `core/gesture_nav.gd`（GestureNav）：首页/档案/设置、跑酷大厅/选人、律动选歌/结算
  举左手左移、举右手右移、双手上举确认、交叉双臂（PAUSE）返回；键盘并存。
- 防误触：候选手势保持 0.4s，腕高指标（wrist_l/r）持续校验，放手取消；
  单手候选期间另一手举起升级双手确认；触发后须双手放下才可再触发（防连跳）。
  底部提示条 + 候选动作名 + 进度环。仅 P1；设置「手势导航」开关（默认开，
  首页/跑酷设置，GameSettings.gesture_nav）。游戏中手势不导航（判定优先）。
- 验证：架构自检新增 8 项（保持/取消/锁定/双手确认/打叉返回/P2 忽略/开关），
  展示60-手势导航.png；真人手感（阈值/保持时长）待摄像头实机标定。

## §35 视图/界面层拆分与模块边界（2026-12-31，improve-game-experience）

- 分层约定（职责单一，依方向依赖）：
  - `core/` 服务层：跨场景服务与共享状态——`input_router.gd`（实例路由/会话与置信度过滤）、
    `match_controller.gd`、`state_machine.gd`、`perception_supervisor.gd`、`camera_status.gd`、
    `gesture_nav.gd`、`latency_calib.gd`、`game_settings.gd`、`profile_store.gd`、`save_store.gd`、
    `game_log.gd`、`adaptive_quality.gd`、`ui_style.gd`。不直接做场景绘制。
  - `logic/` 规则层：`run_session.gd`、`rhythm_session.gd`、`judgement_system.gd`、
    `rhythm_judgement.gd`、`chart_generator.gd`、`custom_songs.gd`、动作/球检测等纯逻辑；
    不引用场景节点，headless 自检覆盖判定/计分/谱面。
  - `view/` 表现层：`runner_scene.gd`（场景与状态基类）、`runner_menus.gd`（菜单/教学）、
    `runner_hud_fx.gd`（HUD/摄像头小窗/特效/音频 + 角色表现）、`rhythm_ui.gd`（律动界面层）、
    `home_pages.gd`（首页滚轮与各页绘制/命中区）、`camera_check_view.gd`（验证页绘制）。
    view 层只读状态/登记命中区/做表现，不做判定、计分、存档。
  - 场景脚本只做装配与流程：`home.gd` 保留 page 状态/输入/手势/档案流程；`rhythm.gd` 保留
    状态机/`RhythmSession` 判定/音频时钟/输入；`runner3d.gd` 保留主循环/动作入口/输入/双人；
    `camera_check.gd` 保留感知/诊断逻辑。绘制与 UI 节点委托 view 模块。
- 本轮拆分（OpenSpec `improve-game-experience` 1.1–1.3）：
  - `rhythm.gd` → `view/rhythm_ui.gd`：Control 树构建、布局缩放、选歌/结算文案、飘字/节拍环闪光、
    鼠标命中区映射（`mouse_to_key`）、左下骨架预览绘制（`update_preview`）。
  - `home.gd` → `view/home_pages.gd`：`_draw` 全部绘制（顶部数据条/滚轮/更多/档案/成就/周报/设置页）
    与 `_hits` 命中区登记。
  - `runner3d.gd` → `view/runner_hud_fx.gd`：`_apply_idle_pose`、`_action_envelope`、`_jump_lift`、
    `_jump_hips_curve`、`_native_anim`、`_update_native_avatar`、`_update_avatar`、`_ground_avatar`
    （角色动画/触地/影子表现）。
  - `camera_check.gd` → `view/camera_check_view.gd`：骨骼叠加/指标阈值条/计数绘制。
- 约定：UI 节点与绘制只在 view/UI 模块；判定/计分只在 logic；场景脚本只装配与分发输入；
  新增界面先改对应 view 模块；`palette_selftest.gd` 的 ALLOWLIST 条目随代码迁移（拆分时给新文件
  补同原因豁免，色板收敛见后续任务）。
- 验证（2026-12-31）：`rules_selftest` 99 checks / `arch_selftest` 56 checks / `palette_selftest` 9 checks
  全部通过，`perception_selftest` 通过；律动 4 张截图（ready/fp/leader/leader_ready）与拆分前一致
  （fp 仅时间相位造成少量像素差）；首页 7 张截图 SHA256 完全一致；摄像头验证页截图一致；
  跑酷 demo/default 截图仅时间相位差（<0.4% 像素）。

## §36 设计令牌 / UIKit / 视觉验收截图集（2026-12-31，improve-game-experience 组2）

- `core/ui_style.gd`：间距 `SP_XS..SP_XXL`（4/8/12/16/24/32）、圆角 `RADIUS_S/M/L/XL/PILL`、
  阴影 `SHADOW_SIZE/OFFSET/COLOR`、颜色令牌 `COLOR_BG/CARD/TEXT/MUTED/LINE/ACCENT/ACCENT_SOFT/ON_ACCENT/SUCCESS/DANGER/WARNING`
  （有彩色引用 `RunnerData.PALETTE`，中性灰由色板自检豁免）、按钮五态 `BUTTON_STATES`
  （default/hover/pressed/disabled/focus）；字体缓存 `font_bold/font_regular/font_for`
  （>= TITLE Bold，其余 Regular，与旧首页 `_font_for` 同规则）。
- `core/ui_kit.gd`（UIKit）：立即模式 `draw_panel/draw_card/draw_button/draw_label/draw_label_centered/draw_popup/draw_chip`；
  节点模式 `stylebox/panel_style/make_label/style_label`。已接入：
  `home_pages.gd`（_rect/_txt/_txt_c/_font_for）、`rhythm_ui.gd`（_panel_style/_label）、
  `camera_check_view.gd`（_rect/_txt/_txt_c）、`runner_menus.gd`（选人/暂停/设置面板与 Label）。
  等价性验证：首页 7 张与验证页截图逐像素一致；律动仅时间相位差（≤0.7% 像素）。
- 视觉验收截图集：`godot-runner/tools/ui_acceptance.py`，输出 `style-ref/ui_acceptance/{base,narrow,wide}/`：
  base=1280×720（12 页），narrow=1024×768、wide=1600×720（7 个关键页：首页/设置/档案/
  律动 ready + fp play/跑酷 play/验证页）。`--list` 列名字、`--only ...` 单跑、`--sizes base` 只跑基准；
  每张图由 Godot 真实场景的 `--shot` 机制截取。
- 2.3/2.4 已完成（见 §37）：UIKit 颜色改为引用分模式色板（Palettes.*），各页面颜色/字号/圆角均走令牌+UIKit。

## §37 分模式色板（2026-12-31，improve-game-experience 2.4）

- 决策（用户选定方案 3）：共享中性灰 + 每个模式一套 ≤16 色色板；不再用全站单一 16 色。
- `data/palettes.gd`（`class_name Palettes`）：
  - `UI` 16 色（首页/验证页/通用服务/选人菜单）：bg/ink/muted/line/accent + 五模式封面 cover_* +
    green/green_soft/orange/cyan/yellow/blue。
  - `CHARACTER` 12 色（avatar.gd 角色材质）。
  - `RHYTHM` 16 色（午夜蓝底 + 电光青 + 玫粉 + 紫/蓝/金等；左青右粉保持）。
  - `BASKETBALL` 16 色（球场蓝/木地板橙/奶油白；左青右粉保持）。
  - `FRUIT` 16 色（深靛蓝/柑橘橙/青柠绿/冰青）。
  - `TAICHI` 10 色（松石绿/米白/淡金，入口锁定预留）。
  - 跑酷沿用 `RunnerData.PALETTE` 16 色（田园/未来主题共用；障碍语义色不变：橙跳/红蹲/紫拳/金星/青单脚/蓝水洼）。
- 文件归属（`tools/palette_selftest.gd` FILE_GROUPS）：home/camera_check/home_pages/camera_check_view/
  core 服务/ui_style/ui_kit → UI；avatar → CHARACTER；runner3d/runner_scene/runner_menus/runner_hud_fx/
  runner_data → RUNNER；rhythm/rhythm_ui/rhythm_data → RHYTHM；basketball → BASKETBALL；fruit_slice → FRUIT。
- 收敛：476 处裸 `Color(...)` 换成 `Palettes.*["key"]` / `RunnerData.PALETTE["key"]`（仅非中性、非透明）；
  中性灰保留；带 alpha 的写成 `Color(Palettes.X["k"], a)`。ALLOWLIST 只剩演示页
  （home_demo / basketball_casual_demo / perception_demo / avatar_demo）与遗留 main.gd。
- 自检：`tools/palette_selftest.gd` 34 checks：各色板 ≤16 / 唯一 / 键非空；按文件归属校验裸色；
  KIND_COLORS/KENNEY 引用检查；白名单仅 5 项。`arch_selftest` / `rules_selftest` / `perception_selftest` /
  `bounce_selftest` / `ball_bounce_selftest` 全过。
- 视觉：首页/验证页与收敛前一致；律动、篮球、切水果、跑酷（田园/未来）关键色保持（截图 `.tools/palette_after`）。
  验收截图集 `style-ref/ui_acceptance/` 已在收敛后重新生成。

## §38 HUD 安全区 / 统一状态反馈 / 骨骼反馈开关 / 低端画质（2026-12-31，improve-game-experience 组3）

- 安全区：`UIStyle.SAFE_MARGIN := 24`（1280×720 基准，随窗口高度缩放；`safe_margin()` / `safe_rect()`）。
  HUD 按安全区锚定：跑酷（runner_hud_fx 面板/摄像头小窗 ±24、camera_status 胶囊 (24,24)）、律动
  （rhythm_ui 分数面板/顶部 BPM/模式标签/左下预览）、篮球（basketball `_draw_hud` 左右/底部）、
  切水果（fruit `_draw_hud` 左上）。基准分辨率下与旧位置一致（仅换成安全区表达式）。
- 状态反馈（UIStyle 令牌）：`FEEDBACK_PERFECT/GOOD/MISS`（金/绿/蓝，强/中/弱）、判定飘字时长 0.95s、
  起始缩放 1.35、回落 0.30s、面板弹跳 1.14/0.28s、小飘字 0.8s、暂停标题「暂停」。
  四游戏统一：律动 Perfect/Good/Miss 与摄像头动作评价、跑酷 quality_text/撞上与 hud_popup 颜色、
  切水果 +分/漏掉/炸弹飘字、篮球 banner/金边闪光；暂停标题四处统一为「暂停」。
- 骨骼反馈开关：`GameSettings.skeleton_feedback`（默认关；首页/跑酷设置页「骨骼反馈」行；
  `--skeleton-feedback` / `--no-skeleton-feedback` 可覆盖）。开启后律动第一视角左下显示实时骨骼预览；
  关闭时正式玩家视图不出现骨骼线；验证页 camera_check、演示页不受影响。只改绘制/可见性，不改判定。
- 低端画质（quality 0 / 自适应降档）：跑酷与律动关 MSAA、降 scaling；跑酷 Sun 阴影只在 effective>0 且非录制时开启；
  Env 辉光在 effective==0 关闭；保留 toon 轮廓与颜色。验证：`runner3d --demo --quality=0` 截图可读。
- 验证：四游戏 headless 无脚本错；rules 99 / arch 56 / palette 34 / perception 通过；
  用 UDP 驱动（.tools/drive_preview.py）同数据对比 `--skeleton-feedback` / `--no-skeleton-feedback`
  截图（.tools/group3_after）：开→左下骨骼预览，关→无；判定路径未改。

## §39 摄像头状态拆分与统一提示（2026-12-31，improve-game-experience 4.1–4.3）

- `core/camera_status.gd`：camera 与 tracking 分开呈现（4.1）。`CameraStatus.state_parts(conn, sub, sup, calib)`
  纯函数：camera ∈ ok/no_frame/unavailable/disconnected/starting/failed/not_found/disabled/unknown；
  tracking ∈ tracking/no_person/calibrating/waiting/swapped/idle。摄像头/链路异常时 tracking 置 idle，
  不再把原因误报成「未检测到人」。`parts_for(perception, demo)` / `line(perception, demo)` 供各处调用。
- 文案统一（4.2）：未连接→「摄像头未连接 · 检查摄像头/USB」；无画面→「摄像头无画面 · 重连中…」；
  不可用→「摄像头不可用 · 检查摄像头/USB」；未检测到人→「未检测到人 · 后退一步，让全身入镜」；
  校准中→「校准中 · 站直不动 N%」；等位/换位/已检测到人。`PerceptionSupervisor.state_name()` 暴露守护状态
  （starting/failed/not_found/disabled 优先覆盖摄像头状态）。
- 统一组件复用（4.3）：首页胶囊（home_pages）、各玩法准备/进行页的 `CameraStatus` HUD
  （律动/篮球/切水果/延迟校准）、跑酷摄像头小窗（runner_hud_fx）、验证页顶栏（camera_check_view）
  共用同一文案；验证页诊断提示（`_diagnosis_text`）直接引用同一张文案表。
- 截图模式（`--shot/--demo/--record/无头`）下守护保持 idle，不再显示「感知已关闭」；只有设置里
  关掉「摄像头自动启动」才显示 disabled。
- 站位提示改为「约 2 米」（适配 91.7° 无畸变的 C 摄像头；自动站位提示仍按骨架判断「后退一步」等）。
- 验证：`perception_selftest` 新增 8 项状态组合/文案/颜色检查全过；rules 99 / arch 56 / palette 34 通过；
  截图（.tools/group4_after）确认首页/篮球准备页/律动准备页/跑酷大厅/验证页文案一致。

## §40 各玩法视觉身份（2026-12-31，improve-game-experience 5.1–5.5）

- 跑酷（5.1）：田园默认主题（三层剪影山 / 树群 / 土路层次 / 扁底云）+ 未来主题（深石板蓝 + 青蓝霓虹 + 品红能量坑，
  避开过曝）；障碍走 toon 材质 + 反转外壳描边（`_outline_shell`）；P1 柔和蓝 / P2 柔和橙（`_player_accent`）+ 内侧隔离带。
  验证：`--record --theme=pastoral|future` 截图（.tools/group5_before）。
- 律动（5.2）：霓虹隧道圆环分层（ea96267 大气化）；`_fp_target` 四角目标圈固定不漂移；命中爆闪 + 环形扩散；
  左青右粉（RHYTHM 色板）；领舞模式更亮。验证：fp / leader 截图。
- 篮球（5.3）：街头卡通训练场（球场蓝看台 + 木地板橙 + 奶油白球场线 + 篮架篮网）；球体渲染（橙皮 + 球缝 + 高光，
  拍球瞬间 squash & stretch：`_ball_squash`）；HUD 左手青 / 右手橙（`_side_color`）；阶段刻度（10 段进度 + 四阶段名）。
  只改绘制，计数逻辑（BallBounceDetector / BounceDetector）不动。
- 切水果（5.4）：4 种独立轮廓（苹果 / 橙子 / 柠檬 / 西瓜片）；切面内瓤 + 籽；果汁飞溅（bits）；
  刀光冰青外辉 + 冰白内刃；炸弹黑铁 + 红环 + 火花；顶部 HUD 固定在安全区。
- 太极（5.5）：新增概念演示页 `taichi_preview.tscn`（松石绿 / 米白 / 淡金、三层晨雾山峦、呼吸光环、大字短句、
  起势—展开—收势三段），首页入口仍锁定；截图 .tools/group5_after/taichi_preview.png。
- 验证：篮球/水果场景 headless 无脚本错；`perception_selftest` / `palette_selftest` 通过（截图见 .tools/group5_after）。

## §41 全部回归与验证（2026-12-31，improve-game-experience 6.1–6.3）

- 6.1 自检全过：rules 99 / arch 56 / palette 34 / perception（15+8 组状态检查）ALL PASS；
  bounce 12 / ball_bounce 9 ALL PASS；supervisor_crash_test PASS（测试改为自动探测 python3/python/py/.tools/python311）。
  `godot-check` 校验：0 错误 / 2 警告（均为 addon 既有警告：`$XDG_DATA_HOME`、`$SHELL`）。
- 6.2 截图回归：`tools/ui_acceptance.py` 已扩到 19 页（新增篮球准备/进行、切水果准备/进行、太极演示、
  跑酷田园/未来主题），base 19 + narrow 12 + wide 12 = 43 张，全部 3 尺寸重生成于 `style-ref/ui_acceptance/`；
  抽查 narrow 首页设置（16 行不溢出）、narrow 跑酷未来主题（摄像头小窗文案完整）、wide 篮球进行中（HUD/提示不重叠）。
  首页胶囊在打开设置/更多页时被页面遮罩压住属既有层级设计。
- 6.3 判定不变：`godot-runner/logic/` 与 `fitness-platform/` 自提案提交以来 0 改动（git diff 空）；
  rules / bounce / ball_bounce / perception 自检在每次改动前后均 ALL PASS；本 change 全部改动为 UI/色板/绘制层。
- 字体子集：重建后 1245 字形；本机 Godot 编辑器的 import 不刷新 (`--import` 被 addon 挂起)，
  UI 文案统一改用现有字形覆盖（新文案无缺字）；`check_font.py` 通过、arch_selftest 字体项通过。

## §42 律动 HUD / 切水果去生命 / 设置版式（2027-01-01，simplify-play-hud-and-settings）

- 律动 HUD：右侧只保留「连击 xN」读数（锚右、右距 SAFE_MARGIN；领舞模式让到右侧节拍轨道左侧）；左上分数面板只留 ★ 分数，
  并下移到 CameraStatus 胶囊下方（避免被盖）；判定/评语/章节/提示/连击飘字不再弹出（rhythm.gd 的 show_popup 调用删除），
  仅 `combo % 10 == 0` 时顶部中间「太棒了！」（`RhythmUI.show_milestone`，位置固定、两种模式居中）；判定/计分/音效
  COMBO_MILESTONES 不变；右上 V 模式标注不改。
- 切水果：无生命（HEARTS_MAX/hearts/生命 HUD/剩余生命 删除）；只倒计时归零结束；炸弹/漏切只清零连击（不扣分、不扣时、不结束），
  小飘字保留；结算音效按 score>0 选 success/fail；结果页保留分数/切中/最高连击/最佳。滑动切果判定/得分公式/生成节奏不变。
- 设置版式：首页设置面板 Rect2(290,40,700,640)、标题 y=110、行 y=150+i*29、高亮/命中条高 29 不压邻行、提示 y=632；
  16 行、顺序、索引、键鼠与手势语义不变。跑酷暂停设置（700×680，15 行）核对无重叠；新增 `runner3d --open-settings`
  仅截图/调试用（不改手势映射）。
- 手臂控制设置页方案（单卡大字、左右切项、双手确认/调整、调整态左右改值、交叉双臂返回、高级子页）记录在
  `openspec/changes/simplify-play-hud-and-settings/design.md` D4，未实施。
- 验证：rhythm/home/fruit/runner headless 无脚本错；rules 99 / arch 56 / palette 34 / perception 通过；截图见
  .tools/simplify_after（rhythm_fp_play、rhythm_fp_600 里程碑、rhythm_leader_play、fruit_play/fruit_result、
  home_settings 三尺寸、runner_settings）。

## §43 切水果「霓虹版」入口（2027-01-02）

- 主玩法 `fruit_slice` 保留（2 分钟 / 无生命 / 炸弹与漏切只断连击）；准备页新增线上 WarmingFUN 双刀版式入口：
  按 `N` 或点击按钮「N 霓虹版（线上 WarmingFUN 双刀版式）」→ `res://neon_fruit_demo.tscn`（独立场景）。
- `neon_fruit_demo`：Esc 返回切水果准备页（原回 home）；HUD 左下文案加「Esc 返回切水果」；`--neon-fruit` CLI 与 home 隐藏入口保留。
- 准备页规则文案同步为「2 分钟 · 挥动手臂切水果 · 别切到炸弹（只断连击）」（去掉遗留的「10 颗心」）。
- `tools/ui_acceptance.py` 新增 `neon_fruit_play`；`style-ref/ui_acceptance/base/fruit_ready.png`、`neon_fruit_play.png` 已更新。
- Demo 贴图/字体兜底：`neon_fruit_demo.gd` / `ink_fruit_demo.gd` 新增 `_load_tex()`——`load()` 拿不到（项目未导入、
  `.godot/imported` 无 ctex）时直接从源 PNG/JPG 用 `Image.load` + `ImageTexture.create_from_image` 兜底；ink 的
  `serif.ttf` 用 `FontFile.load_dynamic_font` 兜底；绘制前判空。两个 Demo 不再依赖编辑器导入即可显示水果。

## §44 霓虹切水果 Demo 修复 + 体感双刀（2027-01-02）

- 横幅：移到顶部 HUD 下方（`y=196/236`），不再压水果/飘字；`banner_sub` 只在关卡横幅（LEVEL 3）显示，
  金色水果的「BONUS!」不再附带「第三关…」副标题。
- 障碍：`_draw_wall` 尺寸上限（z≤0.80、lane ±1.0、高 ×0.55、不透明度 0.62）；`_draw_hurdle` z≤0.86；
  绘制顺序改为「先障碍后水果」，水果永远不被墙/跨栏遮住。
- 提示：`_update_prompt()` 每帧按「z 最大、未完成」的物品刷新图标/文案（墙 DUCK / 跨栏 JUMP / 水果 SLICE FAST），
  不再由 `_spawn` 决定而滞后。
- 体感双刀：非 demo 游玩时 `neon_fruit_demo` 建 `PerceptionClient`，取 `last_debug[0].points` 的左右手腕
  （pts[5]/pts[6]，与主切水果同源镜像坐标）驱动左（蓝）/右（粉）光剑；无骨骼/未接摄像头退回鼠标（左右半屏各一把）；
  Q/E/S/W 键保留。左下文案「双手各控一把刀」。
- 验证：headless 无脚本错；arch 56 / palette 34 通过；驱动模拟双手（.tools/drive_hands.py）截图两把剑分别跟随两手；
  `style-ref/ui_acceptance/base/neon_fruit_play.png` 已刷新。
