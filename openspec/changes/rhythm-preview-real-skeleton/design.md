# Design

## Context

`rhythm.gd` 的 fp 第一视角左下角有一个预览面板（`preview_panel`），
内含 11 条 Line2D + 5 个关节圆点，坐标由 `_update_preview()` 用 `t` 的 sin 摆动
和 `leader_action` 的领舞动作算出来——它是**模拟骨架**，与摄像头无关。
面板可见性绑定 `fp and tracking`，标题固定为「演示」。

感知端经 `PerceptionClient.last_debug[pid]` 已提供：13 个图像归一化坐标点
（DEBUG_IDX：鼻/肩/肘/腕/髋/膝/踝，左右腕在索引 5、6）、`aspect`、`metrics`、`at`（接收时刻）。
30 fps，数据随 v2 帧持续到达。

## Goals / Non-Goals

**Goals:**
- tracking 且数据新鲜时，预览面板显示真实骨骼（镜像 + aspect + 自适应取景，带平滑）。
- 无真实数据时回退到现有模拟骨架与「演示」标题。

**Non-Goals:**
- 不改感知协议、不改相机验证页。
- 不做全身 33 点；只用现有 13 点。
- 不改变面板的可见性规则（仍为 fp 且 tracking 才显示）。

## Decisions

- **复用现有 Line2D / Polygon2D 骨架节点**：把 `_update_preview()` 的坐标来源改为
  真实 13 点（映射到 head/neck/hip/sh/el/wr/kn/ft 这些键），不用新建节点。
  - head←鼻(0)、sh_l←1、sh_r←2、el_l←3、el_r←4、wr_l←5、wr_r←6、
    hip←髋对(7,8)中点、neck←肩对(1,2)中点、kn_l←9、kn_r←10、ft_l←11、ft_r←12。
  - 镜像：x' = (1 - x) * aspect；按包围盒居中 + 等比缩放铺满 `skel_area`（约 196×218），
    0.15 平滑避免抖动（与 `camera_check.gd` 的自适应取景算法一致）。
  - 用 `perception.now_game() - at <= 0.5` 判断新鲜度；不新鲜或未 tracking 时走原模拟路径。
- **标题**：有真实数据时 `preview_title.text = "真人"`，否则「演示」。
- **回退**：保留现有 sin 摆动 + 领舞动作的模拟实现作为 fallback。

## Risks / Trade-offs

- 13 点不含手肘以下细节，骨架比验证页简化；可接受（面板只有 196×218）。
- 平滑系数过小会滞后、过大仍抖；取 0.15（约 4~6 帧收敛）。
- 人检测丢失（lost）时 `last_debug` 可能滞后，由 0.5s 新鲜度 + tracking 门槛兜住。
