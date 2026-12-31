# Tasks

## 1. 感知端画面流

- [x] 1.1 `VideoFeed` 独立线程：最新帧覆盖、15fps 节流、320×240、JPEG q55、UDP `BKV1` 头 + JPEG
- [x] 1.2 `_style_scene`：压暗冷调 + 自拍分割人影（冷青剪影+描边辉光）；分割每 3 帧一次、异常自动关闭
- [x] 1.3 主循环只多 `frame.copy()+submit()`；`--no-video/--video-port/--video-fps` 参数
## 2. 篮球场景重写（实拍计数）

- [x] 2.1 绑定 UDP 9528，只保留最新包，`Image.load_jpg_from_buffer` + 复用 `ImageTexture.update`
- [x] 2.2 4:3 整幅显示（不裁人）；无画面时降级背景 + 「等待实拍画面…」；右下显示画面延迟
- [x] 2.3 球发光圈（conf≥0.5 且新鲜）+ 手腕即时高亮（pose）
- [x] 2.4 纯计数（总/左/右）+ 10 段进度 + 状态档（热身→达标→进阶→大师）+ 满 10 横幅/金闪/音效
- [x] 2.5 去掉选曲/谱面/判定/BGM；暂停（Esc）、B 结束结算、result 存档 best_basketball
- [x] 2.6 ready/result 菜单键盘+鼠标+手势

## 3. 验证

- [x] 3.1 感知 `--selftest`、rules/arch/palette/perception/bounce 自检、godot-check 通过
- [x] 3.2 实链路：外部起感知（真摄像头）→ 篮球场景截图：出现视频、人影、计数与达标横幅
