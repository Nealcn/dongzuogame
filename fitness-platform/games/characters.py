"""人物形象定义与绘制（2D 卡通，程序绘制）。"""
import math
import pygame

CHARACTERS = [
    {"name": "阳光小子", "skin": (250, 205, 160), "hair": (43, 43, 43),
     "top": (240, 127, 19), "top2": (255, 179, 71), "pants": (46, 74, 158),
     "shoe": (230, 60, 40), "style": "cap"},
    {"name": "活力少女", "skin": (255, 217, 184), "hair": (107, 52, 16),
     "top": (236, 64, 122), "top2": (244, 143, 177), "pants": (94, 53, 177),
     "shoe": (255, 255, 255), "style": "ponytail"},
    {"name": "机器人 R2", "skin": (207, 216, 220), "hair": (120, 144, 156),
     "top": (38, 166, 154), "top2": (128, 203, 196), "pants": (69, 90, 100),
     "shoe": (38, 50, 56), "style": "robot"},
    {"name": "功夫熊猫", "skin": (255, 255, 255), "hair": (33, 33, 33),
     "top": (67, 160, 71), "top2": (129, 199, 132), "pants": (33, 33, 33),
     "shoe": (33, 33, 33), "style": "panda"},
]


def draw_character(screen, x, y, s, c, t, squat=False, front=False):
    """x,y 为脚底中心，s 为缩放（约等于身高像素/1.5）。"""
    leg = (0.36 if squat else 0.55) * s
    torso = (0.52 if squat else 0.66) * s
    run = math.sin(t * 11) * 0.17 * s
    if not front:
        pygame.draw.ellipse(screen, (80, 150, 70),
                            (x - 0.36 * s, y - 0.08 * s, 0.72 * s, 0.16 * s))
    for dx, ph in ((-0.15, run), (0.15, -run)):
        foot_x = x + dx * s + (0 if squat or front else ph)
        pygame.draw.line(screen, c["pants"], (x + dx * s, y - leg),
                         (foot_x, y), max(3, int(0.14 * s)))
        pygame.draw.ellipse(screen, c["shoe"],
                            (foot_x - 0.12 * s, y - 0.06 * s,
                             0.24 * s, 0.12 * s))
    # 躯干（渐变用两段色近似）
    rect = pygame.Rect(x - 0.32 * s, y - leg - torso, 0.64 * s, torso)
    pygame.draw.rect(screen, c["top"], rect, border_radius=int(0.16 * s))
    pygame.draw.rect(screen, c["top2"],
                     (rect.x, rect.y, rect.w, rect.h * 0.45),
                     border_top_left_radius=int(0.16 * s),
                     border_top_right_radius=int(0.16 * s))
    for dx, ph in ((-0.36, -run), (0.36, run)):
        hand = (x + (dx + (-0.14 if dx < 0 else 0.14)) * s,
                y - leg - torso * 0.42 + (-0.12 * s if squat
                                          else 0 if front else ph * 0.6))
        pygame.draw.line(screen, c["top"],
                         (x + dx * s, y - leg - torso + 0.14 * s), hand,
                         max(3, int(0.12 * s)))
    hy = y - leg - torso - 0.26 * s
    if c["style"] == "ponytail":
        pygame.draw.line(screen, c["hair"], (x + 0.18 * s, hy - 0.18 * s),
                         (x + 0.4 * s, hy + 0.45 * s), max(3, int(0.13 * s)))
    if c["style"] == "panda":
        for dx in (-0.2, 0.2):
            pygame.draw.circle(screen, (33, 33, 33),
                               (int(x + dx * s), int(hy - 0.2 * s)),
                               int(0.11 * s))
    pygame.draw.circle(screen, c["skin"], (int(x), int(hy)), int(0.26 * s))
    if c["style"] == "cap":
        pygame.draw.arc(screen, (43, 43, 43),
                        (x - 0.26 * s, hy - 0.36 * s, 0.52 * s, 0.52 * s),
                        0, math.pi, int(0.2 * s))
        pygame.draw.rect(screen, (230, 60, 40),
                         (x - 0.26 * s, hy - 0.16 * s, 0.52 * s, 0.09 * s))
    elif c["style"] == "ponytail":
        pygame.draw.arc(screen, c["hair"],
                        (x - 0.26 * s, hy - 0.34 * s, 0.52 * s, 0.52 * s),
                        0, math.pi, int(0.2 * s))
    elif c["style"] == "robot":
        pygame.draw.line(screen, c["hair"], (x, hy - 0.26 * s),
                         (x, hy - 0.44 * s), max(2, int(0.05 * s)))
        pygame.draw.circle(screen, (255, 82, 82),
                           (int(x), int(hy - 0.48 * s)), int(0.07 * s))
        pygame.draw.rect(screen, (38, 50, 56),
                         (x - 0.2 * s, hy - 0.12 * s, 0.4 * s, 0.2 * s),
                         border_radius=int(0.06 * s))
        for dx in (-0.1, 0.1):
            pygame.draw.circle(screen, (105, 240, 174),
                               (int(x + dx * s), int(hy - 0.02 * s)),
                               int(0.045 * s))
    elif c["style"] == "panda":
        for dx in (-0.11, 0.11):
            pygame.draw.ellipse(screen, (33, 33, 33),
                                (x + dx * s - 0.07 * s, hy - 0.11 * s,
                                 0.14 * s, 0.18 * s))
    if front and c["style"] != "robot":
        for dx in (-0.1, 0.1):
            pygame.draw.circle(screen, (38, 50, 56),
                               (int(x + dx * s), int(hy - 0.02 * s)),
                               max(2, int(0.035 * s)))
        pygame.draw.arc(screen, (38, 50, 56),
                        (x - 0.1 * s, hy - 0.02 * s, 0.2 * s, 0.2 * s),
                        math.pi * 1.15, math.pi * 1.85, max(2, int(0.04 * s)))
