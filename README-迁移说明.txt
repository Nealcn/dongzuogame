体感健身游戏项目迁移说明
========================

一、解压位置
------------
把本压缩包解压到 D:\Dongzuo，得到：
  D:\Dongzuo\godot-runner      Godot 游戏项目（体感跑酷）
  D:\Dongzuo\fitness-platform  感知层 Python 项目
  D:\Dongzuo\README-迁移说明.txt  本文件

二、打开游戏项目（Godot）
------------------------
1. 下载 Godot 4.3 标准版（非 .NET 版）：https://godotengine.org/download/windows/
   注意版本必须是 4.3.x，项目用 4.3 开发，高版本打开可能改格式。
2. 打开 Godot，点「导入」，选择 D:\Dongzuo\godot-runner\project.godot。
3. 首次打开会自动重新生成 .godot 缓存（迁移包已排除缓存，属正常现象，等导入完成）。
4. 按 F5 运行游戏。键盘操作：
   W 跳泥坑 / S 蹲 / Q 左手摘星 / E 右手摘星 / F 出拳 / R 单脚 / T 高抬腿
   回车开始，Esc 暂停/返回，O 设置，H 新手引导
   大厅按 1 单人 / 2 双人，按 T 切换主题（田园/未来赛道），F9 开发半速，F10 画质档位
   双人 P2：方向键 + 数字键 1-5，回车用道具；P1 空格用道具
5. 导出 Windows/网页版需要在 Godot 里安装 4.3 导出模板（编辑器→管理导出模板），
   导出预设已在 export_presets.cfg 配置好（Windows 单文件 exe / Web 单线程）。

三、感知层（Python，摄像头接入时用）
----------------------------------
目录 D:\Dongzuo\fitness-platform
1. 安装 Python 3.11，勾选 Add Python to PATH。
2. 安装依赖：pip install mediapipe opencv-python pygame
   （requirements.txt 在目录内，也可 pip install -r requirements.txt 后再装 mediapipe）
3. 摄像头联调三步：
   a. 先启动 Godot 游戏（或感知演示场景）
   b. 运行 python perception\mediapipe_source.py（参数见 perception\README-mediapipe.md）
   c. 游戏自动接收 UDP 127.0.0.1:9527 骨骼流，人物实时镜像、动作真实判定
4. 无摄像头测试：python perception\simulator.py 模拟骨骼流。
5. 协议文档：docs\perception-protocol.md（骨骼命名/事件/角度约定，改协议前先读）。
6. 2D 旧版跑酷：双击 启动.bat（pygame 版，已被 3D 版取代，仅留档）。

四、现成可玩版本（不用开编辑器）
--------------------------------
网页版和 Windows 版不在本迁移包内（避免重复打包大文件），在 Muse 发的
「体感跑酷-网页版.zip」「体感跑酷-Windows.zip」里：
- 网页版：解压后双击 启动网页版.bat（需 Python），浏览器打开 localhost:8000
- Windows 版：单文件 exe，未签名，SmartScreen 点「更多信息→仍要运行」

五、项目结构
------------
godot-runner\
  project.godot        项目配置（主场景 runner3d.tscn）
  runner3d.gd/.tscn    跑酷主场景（单人/双人/主题/设置/暂停/引导都在这）
  avatar.gd            VRM 角色加载、骨骼重定向、描边/明暗修复
  perception_client.gd 感知层 UDP 客户端
  RULES.md             游戏规则固化文档（判定/计分/验收清单，改规则先改它）
  assets\              模型（VRM/机器人/雪人）、动画片段、Kenney/Quaternius 场景资产、
                       音效（Kenney CC0）、字体子集、shader（toon/描边/能量墙）
  addons\              godot-vrm + MToon shader 插件（勿删）
  tools\               动画重定向脚本

fitness-platform\
  perception\          mediapipe_source.py（真摄像头）、simulator.py（模拟）、sources.py
  docs\                perception-protocol.md 协议文档
  actions\ games\      2D 版动作事件与游戏（留档）
  main.py 启动.bat     2D 版入口

六、注意事项
------------
- 许可证文件在 assets 内（LICENSE-*.txt），模型/音效多为 CC0，发布前逐个核对。
- 中文字体是子集（只含游戏用字），加新中文文案若出现豆腐块需重新子集化。
- 画质高档（MSAA4+FXAA+1.25x 超采样）对核显压力大，N100 建议中档。
- 双手胸前打叉暂停等体感手势待摄像头接入实现，感知层预留 PAUSE 事件。
