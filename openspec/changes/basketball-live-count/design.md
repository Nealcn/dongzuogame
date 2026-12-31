# Design

## Context

- 现状：`basketball.gd`（v28）是选曲+谱面+Perfect/Good 判定的跟拍玩法，2D 霓虹假球；
  `perception` v2 JSON 协议只传骨骼/事件/球坐标（`ball` 字段），不传画面。
- 感知主循环 30fps：`cap.read` → pose → 检测 → UDP 9527 发送；推理约 31ms。
- 延迟目标：**计数反馈必须走已有 30fps 路径，不能被画面编码/传输拖慢**。
- 摄像头画面 640×480（4:3），游戏窗口 1280×720（16:9）。

## Goals / Non-Goals

**Goals:**
- 全屏实拍（人影冷青剪影）+ 球发光 + 总数/左手/右手计数 + 每 10 个状态档 + 达标横幅。
- 画面流独立线程、只发最新帧、低延迟；测量并显示画面延迟。
- 去掉选曲/谱面判定，纯计数。

**Non-Goals:**
- 不做双人、不做变向走位判定、不改球检测算法。
- 不把计数改成基于球弹跳（后续再定）。

## Decisions

### 视频流（延迟优先）
- 感知端 `VideoFeed`（`threading.Thread`）：
  - 主循环每帧 `submit(frame.copy())`（约 0.2~0.5ms）→ 线程只取**最新一帧**（`_has_new` 标志，不排队）。
  - 线程按 `1/video_fps`（默认 15fps）节流；缩放 320×240 → `_style_scene` 增强 → `cv2.imencode('.jpg', q=55)`
    → UDP `BKV1` 头（`<4sIdHH`: magic, seq, t, w, h，20 字节）+ JPEG 发到 `127.0.0.1:9528`。
  - 自拍分割（`mp.solutions.selfie_segmentation`, model_selection=0）在**视频线程**里跑，每 3 帧一次；
    线程异常时自动禁用剪影（只发压暗画面）。
  - UDP 只发不重发；发送失败忽略；没有任何阻塞式确认。线程为 daemon，主循环退出时 `stop()`。
- 游戏端 `basketball.gd`：
  - `PacketPeerUDP.bind(9528, "127.0.0.1")`；每帧 `_poll_video()` 把可用包读空、**只保留最后一包**；
    `Image.load_jpg_from_buffer` → 复用 `ImageTexture.update`（不重建纹理）。
  - 画法：4:3 画面**整幅** fit 进 16:9（两边留黑），不裁头/脚。骨骼点/球坐标经同一 `_video_dst` 映射。
  - 画面延迟 = `perception.now_game() - (t_send + clock_offset)`（用 v2 帧估计的 `clock_offset` 对齐时钟），
    右下角显示「画面延迟 N ms」；`--no-video` 或没包时显示降级背景 + 「等待实拍画面…」。
  - 球：`last_ball`（conf ≥ 0.5 且 ≤0.35s 新鲜）→ 橙色光晕 + 黄圈 + `球 0.xx`；否则不画。
  - 手腕即时高亮：由 `last_debug.points[5]/[6]` 画青/粉点+命中闪环（不依赖画面流，反馈最快）。

### 计数与状态
- 计数：`BounceDetector`（已有，手腕 y 下压→回弹），左右手独立；每次命中 `count_left/right += 1`，
  `count_total = 左+右`；不再做 Perfect/Good、不消耗音符、无 Miss。
- 状态：`STAT_NAMES = [热身, 达标, 进阶, 大师]`；`status_idx = min(count_total/10, 3)`。
- 每 `count_total % 10 == 0` 且 >0：横幅 `"<状态> <N> 个！"` 2 秒 + 金边闪光 + `success` 音效；其它命中 `hit` 音效。
- 10 段进度条（`count_total % 10`，满则填满），「第 N 轮 · 每 10 个达标」，底部提示（再拍 N 个到下一档）。
- 状态机：ready → countin(3 秒) → play（无限计数）→（Esc 暂停 → B 结束）→ result；
  result：回车再来一局、Esc 回准备页；`_end_round` 存 `best_basketball`（=总个数）并 `record_session`。
- 菜单输入：回车/鼠标左键、Esc/鼠标右键、手势导航（仅 ready）。

### 延迟取舍
- pose/计数路径保持 30fps 不变；画面线程只多占一次 memcpy + 后台 CPU（编码+分割）。
- 画面最多落后 1 个发送周期（~66ms） + 解码/显示1帧（≤16ms）；计数反馈由 pose 帧直接触发，
  **不等待画面**。若 CPU 吃紧，可把 `--video-fps` 降到 10 或 `--no-video`。

## Risks / Trade-offs

- 线程 + MediaPipe 分割与主线程 pose 抢 CPU：已限 15fps + 每 3 帧分割 + 320×240；必要时可降帧/关剪影。
- UDP 大包（20~30KB）在 localhost 分片可能丢：丢帧只会让画面旧一帧，下一帧覆盖；无累积延迟。
- `Image.load_jpg_from_buffer` 每帧解码 320×240 JPEG 约 1~3ms，60fps 下可接受。
- 分割偶尔抖动：只影响观感，不影响计数。
- 球检测是橙色 HSV（低置信度，多误检）：显示门槛 0.5；检测本身不参与计数。
