# 体感健身游戏 · 感知端

主线游戏在 `../godot-runner/`（Godot 4.3：体感跑酷 + 音乐律动跟练）。
本目录只保留感知端：

- `perception/` MediaPipe 姿态识别 -> UDP 事件/骨骼流（协议见 `docs/perception-protocol.md`）
- `docs/` 感知协议等文档
- `legacy/` 2D pygame 版（M1，已归档，不再维护；运行需在 legacy/ 内执行 main.py 并自行处理相对导入）

感知端启动见 `perception/README-mediapipe.md`（如有）或协议文档。
