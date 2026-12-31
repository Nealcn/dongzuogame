# Tasks

## 1. 真实骨骼接入

- [x] 1.1 `_update_preview()` 读取 `perception.last_debug[0]`：判断 `tracking` + 数据新鲜（≤0.5 秒）
- [x] 1.2 把 13 点映射到 head/neck/hip/sh/el/wr/kn/ft 坐标键（镜像 + aspect + 包围盒居中缩放 + 平滑）
- [x] 1.3 有真实数据时标题显示「真人」，否则回退模拟骨架并显示「演示」
- [x] 1.4 保留原有模拟骨架（待机摆动 + 领舞动作）作为回退

## 2. 验证

- [x] 2.1 用 `--record-v27 --fp --shot=` 出图验证面板不报错、无布局回归
- [x] 2.2 运行 rules/arch/palette/perception 自检 + godot-check 校验器
