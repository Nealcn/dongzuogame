# 感知端打包说明（PyInstaller one-folder）

游戏已内置进程守护（`godot-runner/core/perception_supervisor.gd`）：
启动时自动拉起感知进程、心跳监控、崩溃退避重启、退出回收。
玩家无需装 Python、无需手动开感知端。

## 构建（Windows 实机，一次）

前提：Python 3.11 x64（mediapipe 对 3.13 支持不稳，勿用）。

```bat
cd fitness-platform\perception
packaging\build_windows.bat
```

脚本依次：装锁定依赖（`requirements-perception.txt`）→ 跑感知自测 →
PyInstaller 按 `perception.spec` 打 one-folder 包。

## 部署布局

把产物整文件夹拷到游戏 exe 同目录，守护按此顺序查找：

```
游戏目录/
  体感健身.exe            （Godot 导出）
  perception/
    perception.exe        ← 守护首选
    _internal/            （PyInstaller 运行时，勿删）
    pose_landmarker.task  （双人模式模型，手动放，见下）
```

也支持 `perception.exe` 直接放游戏目录；开发期找不到 exe 时守护回退到
同级 `fitness-platform/perception/mediapipe_source.py` 用系统 Python 跑。

双人模型下载（单人不需要）：
https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/latest/pose_landmarker_lite.task
下载后改名 `pose_landmarker.task` 放进 `perception/` 文件夹。

## 守护行为

- 设置里「摄像头自动启动」开关（默认开）；`--no-perception` 启动参数强制不拉。
- 外部已手动启动感知（帧新鲜）时守护不重复拉起，不抢摄像头。
- 崩溃：0.5s 后首重启，退避 0.5→1→2→4s 封顶，崩溃 5 秒内恢复；
  连续重启 10 次仍失败则放弃，游戏内提示「摄像头进程异常」。
- 假死（进程活着但断流 >5s；启动期宽限 12s 等 MediaPipe 加载）：杀掉重启。
- 连续健康 30s 后重启计数清零。游戏退出时回收感知进程。
- 摄像头序号：设置存档 `perception_camera`（默认 0）。

## 注意

- 体积预估 300–500MB（mediapipe+opencv），one-folder 启动约 2–5s。
- 未签名 exe 可能触发 SmartScreen/杀软误报；正式分发建议代码签名，
  不要开 UPX（spec 已关）。
- 升级依赖版本后重跑自测 + 真机冒烟（单人/双人各一局）再发布。
- 本配置未在 Windows 实机构建验证（开发机为 Linux），首次构建以实机结果为准。
