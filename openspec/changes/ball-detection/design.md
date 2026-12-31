# Design

## Context

- 感知端 `mediapipe_source.py` 用 MediaPipe Pose 输出 13 个图像归一化骨骼点（`debug.points`），
  协议 v2 帧顶层字段：v/t/seq/players/swapped/stats/pose/events。`cv2` 已在 `run_camera` 内导入。
- 游戏端 `PerceptionClient._handle` 解析顶层字段与各玩家的 debug（points/aspect/metrics）。
- 篮球玩法（`basketball.gd`）当前只用手腕图像 y 做「下压→回弹」检测，没有球信息。

## Goals / Non-Goals

**Goals:**
- 用最轻的方法感知「画面里有没有橙色球」及其位置/半径/置信度；
- 通过协议传给游戏端；篮球界面显示检测标记；
- 关掉检测（`--no-ball`）与自检。

**Non-Goals:**
- 不训练/不引入目标检测模型（后续如误检多再做）；
- 不把判定改成基于球（本变更只展示）；
- 不做球轨迹/速度/弹跳频率分析。

## Decisions

- **检测算法（`detect_ball(img)`，纯 OpenCV）**
  - 缩小到宽 ≤480 再处理（省 CPU）；
  - `cv2.inRange(HSV, (5,110,90), (26,255,255))` 橙色范围；
  - 5×5 椭圆核开运算 + 闭运算去噪；
  - 轮廓筛选：面积 ≥ 画面 0.2%、最小外接圆半径 ≥ 8px、圆度（面积/πr²）≥ 0.55、
    外接矩形长宽比 0.65~1.5；
  - 取评分最高（圆度×面积权重）的候选，返回 `{x, y, r, conf}`（x、y、r 归一化到画面宽/高/宽）。
  - 每帧调用一次，结果放入帧顶层 `"ball"`（没有则 `{}`）。
- **协议**：`build_frame_v2(..., ball=None)` 增加 `"ball"` 字段；不影响旧字段。
  `--no-ball` 关闭检测（默认开）。
- **客户端**：`PerceptionClient` 在 `_handle` 中解析 `data.get("ball")`：
  若为非空字典且数值有限 → `last_ball = {x,y,r,conf,at}`，`last_ball_at = recv`；
  若为空字典/无效 → 清空；没有该字段（如 simulator）→ 保持不变（按 `at` 新鲜度判断）。
  值域钳制：x,y∈[0,1]，r∈[0,0.5]，conf∈[0,1]。
- **篮球界面**：`basketball.gd._draw_court` 中，若 `last_ball` 新鲜（≤0.35s）：
  在屏幕 `(1-x)*W, y*H` 画一个圈（半径 `r*W`），并显示「球 检测中 · conf」；
  否则显示「球 未检测到」。不改判定。
- **自检（`--selftest`）**：合成 480×360 黑底橙圆 → detect_ball 返回中心附近且 r 正确；
  全黑图 → None；绿色圆（非橙色）→ None。

## Risks / Trade-offs

- 橙色/肤色/木地板可能被当球（阈值与圆度/长宽比过滤后仍有误检空间）；置信度可见，
  后续可加形状/面积/时序稳定性约束或换模型。
- CPU 开销：每帧一次 HSV+轮廓，约 1~3ms（480 宽）。
- 画面镜像：感知端 `--flip-x` 与游戏端镜像语义沿用骨骼点同一约定（客户端按 x 镜像显示）。
- 球检测不到时游戏继续按手腕判定（不阻塞玩法）。
