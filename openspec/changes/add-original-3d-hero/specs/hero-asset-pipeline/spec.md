# Spec Delta

## Purpose

定义原创角色从 Blender 源文件到 Godot 可导入 GLB 的生产、导出与校验流程，保证资产可编辑、可复现、可验收。

## ADDED Requirements

### Requirement: Blender Source
角色资产 MUST 保留可编辑的 Blender 源文件（含模型、材质、骨骼、动画）。修改源文件后 MUST 能重新导出与当前接入兼容的 GLB。

#### Scenario: Modify character
- **WHEN** 美术人员需要修改角色模型或动画
- **THEN** MUST 能够使用源文件继续编辑
- **AND** MUST 能够重新导出兼容的 GLB 资源

### Requirement: GLB Export
角色资源 MUST 使用统一的 GLB 导出规范：资源命名、原点与朝向、骨骼层级、动画名称与时长、材质与贴图、循环设置 MUST 在导出时一并检查。

#### Scenario: Import into Godot
- **WHEN** 合规的 GLB 文件被导入 Godot
- **THEN** 模型、骨骼、材质与动画 MUST 正确导入
- **AND** MUST 保持约定的资源命名与动画名称

### Requirement: Asset Validation
角色资产 MUST 在正式接入前通过检查：模型比例（约 3.2 头身）、面数（目标约 8000–15000 三角面）、材质数（约 4–6 个）、贴图（目标 2048）、骨骼层级与权重、动画完整性（14 个动画齐全且 `run` 为 in-place）、Godot 导入结果。

#### Scenario: Validation report
- **WHEN** 角色资产提交接入
- **THEN** 检查 MUST 输出可核对的报告，逐项列出通过/失败
- **AND** 未通过项 MUST 阻止接入（或记录明确的豁免理由）
