# 合成回放固定样本集

格式与指标见 `../../docs/replay-format.md`。重新生成（确定性）:

```bash
python perception/replay.py --make-samples perception/replay_samples
python perception/replay.py perception/replay_samples/normal_actions.jsonl
```

样本: normal_actions（正常动作）/ boundary（动作边界）/
occlusion（遮挡低可见）/ out_of_frame（出画跟踪丢失）/
multi_cross（双人交叉）。默认配置下误触发/漏触发均为 0。
