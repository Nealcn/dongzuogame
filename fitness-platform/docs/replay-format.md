# 脱敏回放录制格式与离线回放（OpenSpec 5.1–5.4）

## 格式（JSONL，`.jsonl`）

第一行 header，其后每行一帧。只存骨骼点与可见度，**默认不存画面/视频**；
`video_ref` 仅为可选本地引用字符串（路径或编号），不随样本分发，
真人录制分发前须去掉或脱敏。玩家只用序号 `player_id`，不存身份信息。

```json
{"format": "dongzuo-replay", "version": 1, "source": "synthetic",
 "video_ref": null, "privacy": "landmarks+visibility only; no image/video",
 "num_players": 1, "scenario": "normal_actions",
 "labels": [{"action": "SQUAT", "t": 2.333, "player_id": 0}]}
{"t": 0.0, "players": [{"landmarks": [[0.1, 0.0, 0.0, 1.0], "...共33点"],
                        "hip_img_x": 0.5}],
 "infer_ms": 10.0, "latency_ms": 20.0}
```

| 字段 | 说明 |
|---|---|
| `header.format/version` | 固定 `dongzuo-replay` / `1`，不符拒绝读取 |
| `header.source` | `synthetic`（合成）/ `camera`（真人录制，须脱敏） |
| `header.video_ref` | 可选视频引用，默认 `null` |
| `header.labels[]` | 标注动作 `{action, t, player_id}`；`t` 为**期望触发时刻**（秒，录制时间轴）。也可逐帧放在帧的 `labels` 里 |
| `frame.t` | 帧时间戳（秒，单调） |
| `frame.players[].landmarks` | 33 点 `[[x,y,z,visibility], ...]`，MediaPipe world 坐标约定（原点髋部，y 向下）；`null` 表示该玩家本帧无检测（出画/丢失）。visibility 可省略（视为 1.0） |
| `frame.players[].hip_img_x` | 髋中心图像 x（0~1），双人身份匹配用；省略为 0.5 |
| `frame.infer_ms` / `frame.latency_ms` | 可选：该帧推理耗时 / 端到端延迟（毫秒）。缺失时回放器用本机处理耗时代替 |

读写：`perception/replay.py` 的 `write_recording` / `read_recording`
（格式/版本/帧时间戳校验，损坏抛 `ValueError`）。

## 固定样本集（合成，可本地复现）

`perception/replay_samples/`，由 `python perception/replay.py
--make-samples perception/replay_samples` 确定性生成：

- `normal_actions.jsonl` — 校准后下蹲/举左手/跳
- `boundary.jsonl` — 浅蹲（不触发）与深蹲（触发）边界
- `occlusion.jsonl` — 低可见度下蹲不触发、可见度恢复后触发
- `out_of_frame.jsonl` — 出画 1 秒（跟踪丢失）后回来下蹲
- `multi_cross.jsonl` — 双人交叉换位后 P1 下蹲（身份跟随人）

当前合成样本在默认配置下误触发/漏触发均为 0（`--selftest` 断言）。

## 离线回放运行器与指标

```bash
python perception/replay.py perception/replay_samples/normal_actions.jsonl
python perception/replay.py <录制.jsonl> --config perception/perception_config.json --tolerance 0.75
```

输出 JSON：`events`（事件序列：t/player_id/action/amplitude/confidence/
phase/quality/source）与 `metrics`：

- `matched/false_positives/false_negatives/precision/recall`：标注与事件
  按同动作/同玩家/容差（默认 0.75s）贪心最近匹配；未匹配事件=误触发，
  未匹配标注=漏触发
- `tracking_lost_episodes/tracking_lost_frames`：跟踪丢失段数与帧数
- `dropped_invalid_frames`：骨骼点非法被整帧丢弃数
- `infer_ms_p50/p95`、`latency_ms_p50/p95`：推理耗时与端到端延迟分位

同一录制 + 同一配置产出相同事件序列（确定性，`--selftest` 断言），
可用于改阈值/状态机前后的回归对比。

## 未完成（需真机）

5.5 目标 Windows 设备 + 实际摄像头连续运行测试、5.6 基于实测的性能门槛
尚未做：合成样本的 infer/latency 是占位值，不得当作实测性能。
真人录制样本（正常/边界/遮挡/出画/多人交叉的真实版本）也待摄像头到位后
按本格式补录并脱敏。
