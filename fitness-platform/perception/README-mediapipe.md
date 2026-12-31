# MediaPipe 感知端（摄像头到了三步联调）

## 安装（Windows，一次）
```
pip install mediapipe opencv-python
```
Python 3.10–3.12 兼容性最好；3.13 若装不上 mediapipe，装一个 3.11 并存。

## 三步联调
1. 先自测换算（无摄像头）：
   ```
   python perception/mediapipe_source.py --selftest
   ```
   应输出 `SELFTEST ALL PASS`。
2. 开游戏（Godot 版或打包 exe），再开感知端：
   ```
   python perception/mediapipe_source.py --camera 0 --preview
   ```
   站到镜头前约 1.5m，站直不动 2 秒校准（控制台打印 `calibrated:`）。
3. 做动作验证：下蹲/跳/举左手/举右手/出拳/单脚/高抬腿，
   以及律动八动作——踏左外/左内/右内/右外（`STEP_1..4`，抬脚落下时触发，
   落点决定方块）、左上/左下/右上/右下伸手（`HAND_LEFT_UP/DOWN`、
   `HAND_RIGHT_UP/DOWN`，向外伸手才触发，垂手/中线附近不触发），
   控制台应打印对应 `EVENT`，游戏里 Avatar 同步镜像。
   - 左右反了：加 `--flip-x` 重跑（STEP/HAND 左右映射随之自动一致）。
   - 摄像头序号不对：`--camera 1` 试。
   - 判定太灵/太钝：改 `perception_config.json` 里的阈值/冷却/滤波参数
     （蹲髋降 0.18m、举手腕高过肩 0.25m、出拳腕速 1.6m/s；
     STEP 抬脚峰值 0.07m/外侧边界约 0.19m、HAND 上方位离中线 0.20m/
     下方位 0.36m，均为保守初值，待真人实测回写），无需改代码；
     `--config 其它.json` 可指定配置文件，损坏自动回退默认。
   - 校准基线可保存复用：`--calibration-file cal.json`（首次校准后保存，
     下次直接加载；文件损坏/版本不兼容回退重新校准）。
   - 离线回放回归：`python perception/replay.py perception/replay_samples/normal_actions.jsonl`
     输出事件序列与误触发/漏触发/跟踪丢失/P50/P95 指标，格式见
     `docs/replay-format.md`。

## 说明
- 输出协议 v2 UDP 127.0.0.1:9527，与模拟器完全一致，游戏层无感知切换。
- 手臂走方向向量 `pose.dirs`，腿/躯干走欧拉角；事件默认发 1 帧按 event_id 去重。
- 双人同框：`--players 2`（左 P1 右 P2，换位游戏内提示），需先下载
  PoseLandmarker 模型放到 `pose_landmarker.task`（或 `--model 路径`）：
  https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/latest/pose_landmarker_lite.task
- 双腕胸前交叉保持 0.5 秒 = PAUSE 暂停/继续。
- 无摄像头时可用视频文件调试：`--video test.mp4`（按视频本身帧率回放，时间轴与真实一致）。

## 预览窗口（`--preview`）
- 骨架叠加：左侧绿 / 右侧橙 / 躯干白，只画身体不画脸。
- 画面左右镜像，与游戏里 Avatar 镜像方向一致（调 `--flip-x` 时不用再猜左右）。
- 左上角状态面板：校准进度、是否检测到人体、实测帧率 / 单帧推理耗时 / 已发帧数 / UDP 失败数、
  `hips_y`、左右腕高肩差、踝离地、膝弯角、大腿前抬角（每项后面标着判定阈值，调阈值不用盲猜），
  以及 ActionDetector 当前状态位。
- 事件触发时顶部闪出动作名与 amplitude。
- 未检测到人体时画面中央红字 `NO PERSON DETECTED`。
- 主循环按 30fps 节流；相机模式推理输入降到 640x360。
