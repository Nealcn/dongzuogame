# Proposal

## Why

律动第一视角左下角的动作预览在摄像头已经检测到人时仍显示模拟骨架和「演示」字样，
玩家会以为摄像头没有生效。预览内容应优先反映摄像头真实识别到的骨骼。

## What Changes

- 律动第一视角左下预览面板：当感知状态为 tracking 且骨骼 debug 数据新鲜时，
  改用真实的 13 点骨骼（镜像、按画面宽高比还原、包围盒居中自适应缩放）来绘制。
- 面板标题在有真实数据时显示「真人」；回退到模拟骨架时才显示「演示」。
- 数据过期（>0.5 秒）或未 tracking 时保持现状：面板隐藏或回退模拟骨架。

## Capabilities

### New Capabilities

- `rhythm-preview`: 律动第一视角的动作预览面板（真实骨骼优先、模拟骨架回退、标题状态）。

### Modified Capabilities

（无）

## Impact

- `godot-runner/rhythm.gd`：`_update_preview()` 及预览面板标题。
- 依赖已有的 `PerceptionClient.last_debug`（13 点 + aspect + metrics），不改协议。
