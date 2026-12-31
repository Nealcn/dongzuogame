# Tasks

## 1. 篮球界面改骨骼人影

- [x] 1.1 删除视频流接收（UDP 9528 / `_poll_video` / `Image.load_jpg_from_buffer` / `video_tex`）
- [x] 1.2 `_cam_rect()` + `_to_screen()`：按 `debug.aspect` 等比 fit、镜像映射
- [x] 1.3 `_draw_body()`：躯干多边形 + 粗四肢（辉光打底）+ 头 + 骨架线（左青/右粉/中白）+ 关节
- [x] 1.4 球发光圈复用同一映射；手腕高亮保留
- [x] 1.5 ready 页文案更新（骨骼人影），右下角改为骨骼状态

## 2. 感知端

- [x] 2.1 实拍流默认关闭：`--no-video` → `--video-stream`（默认关），保留 `VideoFeed` 备用

## 3. 验证

- [x] 3.1 真摄像头链路截图：骨骼人影与计数正常显示
- [x] 3.2 rules/arch/palette/perception/bounce 自检 + godot-check
- [x] 3.3 Godot MCP：安装 addon + DSH bundle，读工程设置/打开场景/读场景树成功

## 4. 计数可靠性（第二轮修正）

- [x] 4.1 诊断：抓真实摄像头帧 + 采样 10s 骨骼数据，定位「计数不准」根因
      （手腕信号与摆臂同量级，实测峰值速度 2~5/s，跨度 0.67~1.52）
- [x] 4.2 新增 `logic/ball_bounce_detector.gd`（球落地计数）+ `tools/ball_bounce_selftest.gd`（9 项全过）
- [x] 4.3 球检测增强：阈值放宽 + 上一帧位置追踪
- [x] 4.4 `basketball.gd` 改用球弹跳计数；手腕降级为辅助高亮
- [x] 4.5 `bounce_detector.gd` 方向性 bug 修正（y 变大=下落）；自检期望按「辅助信号」定位调整
- [x] 4.6 字体子集补字（追）、arch_selftest 通过
