"""动作事件定义：游戏层只消费事件，不关心来源（键盘/摄像头/回放）。"""
from enum import Enum, auto
from dataclasses import dataclass, field


class Action(Enum):
    SQUAT = auto()          # 下蹲
    JUMP = auto()           # 跳跃
    DODGE_LEFT = auto()     # 左躲
    DODGE_RIGHT = auto()    # 右躲
    HAND_RAISE_LEFT = auto()
    HAND_RAISE_RIGHT = auto()
    DRIBBLE = auto()        # 拍球（M2）
    RAISE = auto()          # 举手摘星
    PUNCH = auto()          # 出拳
    BALANCE = auto()        # 单脚平衡
    HIGH_KNEE = auto()      # 高抬腿


@dataclass
class ActionEvent:
    action: Action
    data: dict = field(default_factory=dict)  # 如拍球: {"hand": "left", "height": 0.6}
