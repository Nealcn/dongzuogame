"""输入源：把不同来源统一成 ActionEvent 列表。
键盘：玩家1 WASD，玩家2 方向键（单人时两套都可用）。
摄像头识别（M0 验证后）实现同样的接口接入。
"""
import pygame
from actions.events import Action, ActionEvent

KEYMAP_P1 = {
    pygame.K_s: Action.SQUAT,
    pygame.K_w: Action.JUMP,
    pygame.K_a: Action.DODGE_LEFT,
    pygame.K_d: Action.DODGE_RIGHT,
    pygame.K_q: Action.RAISE,
    pygame.K_e: Action.PUNCH,
    pygame.K_r: Action.BALANCE,
    pygame.K_f: Action.HIGH_KNEE,
}
KEYMAP_P2 = {
    pygame.K_DOWN: Action.SQUAT,
    pygame.K_UP: Action.JUMP,
    pygame.K_LEFT: Action.DODGE_LEFT,
    pygame.K_RIGHT: Action.DODGE_RIGHT,
    pygame.K_SPACE: Action.JUMP,
}


class KeyboardSource:
    def poll(self, pygame_events, num_players=1):
        """返回每个玩家的 ActionEvent 列表。"""
        out = [[] for _ in range(num_players)]
        for e in pygame_events:
            if e.type != pygame.KEYDOWN:
                continue
            if e.key in KEYMAP_P1:
                out[0].append(ActionEvent(KEYMAP_P1[e.key]))
            if e.key in KEYMAP_P2:
                idx = 1 if num_players == 2 else 0
                out[idx].append(ActionEvent(KEYMAP_P2[e.key]))
        return out
