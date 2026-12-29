"""障碍跑酷（2D 精致版）：选人 + 单人/双人分屏。
真透视投影，障碍恒定速度接近。键盘：P1 WASD，P2 方向键。
摄像头版动作事件一一对应（下蹲/跳/左右躲）。
"""
import math
import random
import pygame
import os
from actions.events import Action
from games.base import Game
from games.characters import CHARACTERS, draw_character

W, H = 1280, 720
HOR = 405
CAM_H = 1.35
PLAYER_D = 2.9
LANE_W = 2.0
KIND = {"bar": ("↓ 下蹲", (230, 90, 40)),
        "hurdle": ("↑ 跳", (192, 57, 43)),
        "star": ("Q 举手摘星", (240, 180, 30)),
        "brick": ("E 出拳打砖", (180, 80, 60)),
        "beam": ("R 单脚平衡", (90, 160, 200)),
        "puddle": ("F 高抬腿", (70, 140, 220))}


ASSETS = {}
def asset(name):
    if name not in ASSETS:
        path = os.path.join(os.path.dirname(__file__), "..", "assets", name)
        ASSETS[name] = pygame.image.load(path).convert_alpha()
    return ASSETS[name]

_SCALE_CACHE = {}
def scaled(img, width):
    width = max(4, int(width / 4) * 4)
    key = (id(img), width)
    if key not in _SCALE_CACHE:
        if len(_SCALE_CACHE) > 400:
            _SCALE_CACHE.clear()
        h = int(img.get_height() * width / img.get_width())
        _SCALE_CACHE[key] = pygame.transform.smoothscale(img, (width, h))
    return _SCALE_CACHE[key]

def blit_scaled(view, img, cx, bottom, width):
    s = scaled(img, width)
    view.blit(s, (cx - s.get_width() / 2, bottom - s.get_height()))
    return s.get_height()

class Obstacle:
    def __init__(self, kind, lane):
        self.kind, self.lane, self.d, self.passed = kind, lane, 48.0, False


class Player:
    def __init__(self, sel):
        self.sel = sel
        self.lane = self.lane_x = 0
        self.jump_h = self.jump_v = self.squat_t = 0.0
        self.obstacles, self.parts = [], []
        self.spawn_in = random.uniform(3, 7)
        self.score = self.combo = 0
        self.lives = 3
        self.flash = self.msg_t = 0.0
        self.pose = {}
        self.popups = []
        self.shake = 0.0
        self.msg = ""
        self.over = False
        self.road_off = 0.0
        self.dist = 0.0
        self.milestone = 500

    def act(self, action):
        if self.over:
            return
        if action == Action.DODGE_LEFT:
            self.lane = max(-1, self.lane - 1)
        elif action == Action.DODGE_RIGHT:
            self.lane = min(1, self.lane + 1)
        elif action == Action.JUMP and self.jump_h == 0:
            self.jump_v, self.squat_t = 4.6, 0.0
        elif action == Action.SQUAT and self.jump_h == 0:
            self.squat_t = 0.55
        elif action in (Action.RAISE, Action.PUNCH, Action.BALANCE, Action.HIGH_KNEE):
            self.pose[action] = 0.8

    def update(self, dt, speed):
        if self.over:
            return
        self.road_off = (self.road_off + speed * dt) % 4
        self.dist += speed * dt
        if self.dist >= self.milestone:
            self.msg, self.msg_t = f"{self.milestone} 米！", 1.2
            self.milestone += 500
        self.lane_x += (self.lane - self.lane_x) * min(1, dt * 9)
        if self.jump_h > 0 or self.jump_v > 0:
            self.jump_h += self.jump_v * dt
            self.jump_v -= 11 * dt
            if self.jump_h <= 0:
                self.jump_h = self.jump_v = 0.0
        self.squat_t = max(0.0, self.squat_t - dt)
        self.pose = {k: v - dt for k, v in self.pose.items() if v > dt}
        self.shake = max(0.0, self.shake - dt * 2.2)
        self.popups = [[t, x, y - dt * 60, life - dt]
                       for t, x, y, life in self.popups if life > dt]
        self.flash = max(0.0, self.flash - dt)
        self.msg_t = max(0.0, self.msg_t - dt)
        self.spawn_in -= speed * dt
        if self.spawn_in <= 0:
            self.spawn_in = random.uniform(16, 24)
            self.obstacles.append(Obstacle(
                random.choice(list(KIND)), 0))
        for ob in self.obstacles:
            ob.d -= speed * dt
            if not ob.passed and ob.d <= PLAYER_D:
                ob.passed = True
                self._resolve(ob)
        self.obstacles = [o for o in self.obstacles if o.d > PLAYER_D - 0.4]
        self.score += dt * 10
        if self.jump_h == 0 and random.random() < 0.5:
            self.parts.append([random.uniform(-0.3, 0.3), 0.0,
                               random.uniform(-0.5, -0.2),
                               random.uniform(-0.4, -0.15), 0.5])
        for pt in self.parts:
            pt[0] += pt[2] * dt
            pt[1] += pt[3] * dt
            pt[4] -= dt * 1.4
        self.parts = [pt for pt in self.parts if pt[4] > 0]

    def _good(self):
        self.combo += 1
        gain = 50 + self.combo * 5
        self.score += gain
        self.popups.append([f"+{gain}", 0.5, 0.62, 0.9])
        if self.combo % 5 == 0:
            self.msg, self.msg_t = f"{self.combo} 连击！", 1.0

    def _resolve(self, ob):
        if False:
            self._good()
        elif ob.kind == "bar" and self.squat_t > 0:
            self._good()
        elif ob.kind == "hurdle" and self.jump_h > 0.35:
            self._good()
        elif ob.kind == "star" and Action.RAISE in self.pose:
            self._good()
        elif ob.kind == "brick" and Action.PUNCH in self.pose:
            self._good()
        elif ob.kind == "beam" and Action.BALANCE in self.pose:
            self._good()
        elif ob.kind == "puddle" and Action.HIGH_KNEE in self.pose:
            self._good()
        else:
            self.lives -= 1
            self.combo = 0
            self.flash = 0.35
            self.shake = 1.0
            self.msg, self.msg_t = f"撞上了！{KIND[ob.kind][0]}", 1.3
            if self.lives <= 0:
                self.over = True


class Runner(Game):
    game_id = "runner"
    name = "障碍跑酷"
    actions_used = [Action.SQUAT, Action.JUMP,
                    Action.DODGE_LEFT, Action.DODGE_RIGHT]

    def start(self, num_players=1):
        self.num_players = num_players
        self.players = [Player(0), Player(1)][:num_players]
        self.phase = "select"      # select / play
        self.time = 0.0

    def handle_keys(self, key_events):
        """选人阶段的原始按键；返回 True 表示已消费。"""
        if self.phase != "select":
            return False
        for e in key_events:
            if e.type != pygame.KEYDOWN:
                continue
            if e.key == pygame.K_a:
                self.players[0].sel = (self.players[0].sel - 1) % 4
            elif e.key == pygame.K_d:
                self.players[0].sel = (self.players[0].sel + 1) % 4
            elif self.num_players == 2 and e.key == pygame.K_LEFT:
                self.players[1].sel = (self.players[1].sel - 1) % 4
            elif self.num_players == 2 and e.key == pygame.K_RIGHT:
                self.players[1].sel = (self.players[1].sel + 1) % 4
            elif e.key in (pygame.K_RETURN, pygame.K_SPACE):
                self.phase = "play"
        return True

    def update(self, dt, actions_by_player):
        self.time += dt
        if self.phase != "play":
            return None
        speed = 7.0 + min(6.0, self.time * 0.1)
        for p, actions in zip(self.players, actions_by_player):
            for a in actions:
                p.act(a.action)
            p.update(dt, speed)
        return "game_over" if all(p.over for p in self.players) else None

    def result(self):
        return {"score": int(max(p.score for p in self.players)),
                "duration_sec": round(self.time, 1),
                "scores": [int(p.score) for p in self.players]}

    # ---------- 绘制 ----------
    def draw(self, screen, font, big_font):
        if self.phase == "select":
            self._draw_select(screen, font, big_font)
            return
        vw = W // self.num_players
        for i, p in enumerate(self.players):
            view = screen.subsurface(pygame.Rect(i * vw, 0, vw, H))
            self._draw_view(view, p, i, font, big_font)
        if self.num_players == 2:
            pygame.draw.rect(screen, (255, 255, 255), (W // 2 - 3, 0, 6, H))

    def _proj(self, vw, x_m, d):
        s = min(vw * 0.62, 520) / max(d, 0.1)
        return vw * 0.5 + x_m * s, HOR + CAM_H * s, s

    def _draw_bg(self, view, vw):
        """扁平卡通背景：渐变天空+太阳+云+山形剪影（程序绘制，零贴图成本）。"""
        hor = int(H * 0.60)
        for y in range(0, hor, 4):
            t = y / hor
            c = (int(110 + 90 * t), int(190 + 40 * t), int(245 - 15 * t))
            pygame.draw.rect(view, c, (0, y, vw, 4))
        pygame.draw.circle(view, (255, 225, 120), (int(vw * 0.82), 95), 42)
        pygame.draw.circle(view, (255, 240, 170), (int(vw * 0.82), 95), 34)
        for i in range(6):
            cx = (i * 260 + self.time * (6 + i * 2)) % (vw + 240) - 120
            cy = 60 + (i % 3) * 55
            for dx, dy, r in ((0, 0, 34), (36, 6, 26), (-36, 8, 24)):
                pygame.draw.ellipse(view, (255, 255, 255),
                                    (cx + dx - r, cy + dy - r * 0.55, r * 2, r * 1.1))
        # 远山/近山剪影（慢速横移视差）
        for layer, (base, amp, col, spd) in enumerate(
                [(hor, 120, (140, 195, 215), 3), (hor, 80, (105, 185, 150), 7)]):
            pts = [(0, hor)]
            off = self.time * spd
            for x in range(0, vw + 40, 40):
                y = base - amp * (0.55 + 0.45 * math.sin((x + off) / 170 + layer * 2))
                pts.append((x, y))
            pts.append((vw, hor))
            pygame.draw.polygon(view, col, pts)

    def _draw_ground(self, view, vw, p):
        """伪3D分段道路：草地/路肩/路面/车道线交替色带向镜头流动。"""
        seg = 4.0
        offset = p.road_off
        d = PLAYER_D - 0.5
        i = int((self.time * 7) / seg)
        while d < 55:
            d2 = d + seg
            idx = int((d + offset) / seg)
            grass = (116, 200, 82) if idx % 2 == 0 else (102, 186, 72)
            road_c = (240, 214, 165) if idx % 2 == 0 else (228, 198, 145)
            a = [self._proj(vw, x, d) for x in (-30, -1.7, 1.7, 30)]
            b = [self._proj(vw, x, d2) for x in (-30, -1.7, 1.7, 30)]
            pygame.draw.polygon(view, grass,
                                [(a[0][0], a[0][1]), (a[3][0], a[3][1]),
                                 (b[3][0], b[3][1]), (b[0][0], b[0][1])])
            pygame.draw.polygon(view, road_c,
                                [(a[1][0], a[1][1]), (a[2][0], a[2][1]),
                                 (b[2][0], b[2][1]), (b[1][0], b[1][1])])
            if idx % 2 == 0:
                for lane in ():
                    x1, y1, s1 = self._proj(vw, lane, d)
                    x2, y2, s2 = self._proj(vw, lane, d2)
                    pygame.draw.polygon(view, (255, 252, 240),
                                        [(x1 - 0.05 * s1, y1), (x1 + 0.05 * s1, y1),
                                         (x2 + 0.05 * s2, y2), (x2 - 0.05 * s2, y2)])
            # 草地花点/路肩石子（确定性伪随机，随段流动）
            for k in range(6):
                seed = (idx * 37 + k * 17) % 100 / 100
                side = -1 if k % 2 == 0 else 1
                fx, fy, fs = self._proj(vw, side * (3.8 + seed * 4), d + seed * seg)
                if fy < H:
                    pygame.draw.circle(view, (255, 240, 160) if k % 3 else (255, 180, 200),
                                       (int(fx), int(fy)), max(1, int(0.05 * fs)))
            d = d2

    def _draw_view(self, view, p, idx, font, big_font):
        vw = view.get_width()
        self._draw_bg(view, vw)
        self._draw_ground(view, vw, p)
        # 路面中心流动标记
        d = PLAYER_D + (4 - p.road_off)
        while d < 45:
            x, y, sc = self._proj(vw, 0, d)
            pygame.draw.ellipse(view, (255, 250, 235),
                                (x - 0.09 * sc, y - 0.05 * sc,
                                 0.18 * sc, 0.1 * sc))
            d += 4
        # 路边道具向镜头流动
        d = 6 + ((10 - (p.road_off * 2.5) % 10))
        k = 0
        while d < 50:
            for lane in (-2.9, 2.9):
                x, y, sc = self._proj(vw, lane, d)
                kind = (k + (0 if lane < 0 else 2)) % 4
                u = sc  # 1米像素
                if kind == 0:  # 圆树
                    pygame.draw.rect(view, (140, 95, 60),
                                     (x - 0.09 * u, y - 1.1 * u, 0.18 * u, 1.1 * u))
                    for dx, dy, r in ((0, -1.7, 0.85), (-0.55, -1.25, 0.6), (0.55, -1.25, 0.6)):
                        pygame.draw.circle(view, (70, 170, 80),
                                           (int(x + dx * u), int(y + dy * u)), int(r * u))
                elif kind == 1:  # 松树
                    pygame.draw.rect(view, (120, 85, 55),
                                     (x - 0.08 * u, y - 0.7 * u, 0.16 * u, 0.7 * u))
                    for i, (w2, yy) in enumerate([(1.1, -0.6), (0.85, -1.3), (0.55, -2.0)]):
                        pygame.draw.polygon(view, (45, 145, 95),
                                            [(x - w2 * u, y + yy * u), (x + w2 * u, y + yy * u),
                                             (x, y + (yy - 0.9) * u)])
                elif kind == 2:  # 彩旗杆
                    pygame.draw.rect(view, (150, 150, 160),
                                     (x - 0.04 * u, y - 2.2 * u, 0.08 * u, 2.2 * u))
                    cols = [(240, 90, 80), (250, 200, 70), (90, 180, 240)]
                    for i, c in enumerate(cols):
                        fy = y - (2.1 - i * 0.45) * u
                        pygame.draw.polygon(view, c,
                                            [(x, fy), (x + 0.8 * u, fy + 0.18 * u), (x, fy + 0.36 * u)])
                else:  # 花丛
                    for dx in (-0.5, 0, 0.5):
                        pygame.draw.circle(view, (90, 185, 95),
                                           (int(x + dx * u), int(y - 0.25 * u)), int(0.42 * u))
                    for dx, dy in ((-0.4, -0.5), (0.1, -0.65), (0.5, -0.45)):
                        pygame.draw.circle(view, (255, 150, 190),
                                           (int(x + dx * u), int(y + dy * u)), max(2, int(0.13 * u)))
            d += 10
            k += 1
        for ob in sorted(p.obstacles, key=lambda o: -o.d):
            self._draw_obstacle(view, vw, ob, font)
        px, py, ps = self._proj(vw, p.lane_x * LANE_W, PLAYER_D)
        for pt in p.parts:
            pygame.draw.circle(view, (210, 190, 150),
                               (int(px + pt[0] * ps), int(py + pt[1] * ps)),
                               max(2, int(0.05 * ps)))
        shadow = pygame.Surface((int(0.9 * ps), int(0.22 * ps)), pygame.SRCALPHA)
        pygame.draw.ellipse(shadow, (60, 50, 30, 90), shadow.get_rect())
        view.blit(shadow, (px - shadow.get_width() / 2, py - shadow.get_height() / 2))
        # 人物精灵动画：双帧交替（男孩）/ 浮动+摆动（其他）
        bob = abs(math.sin(self.time * 11)) * 0.07 * ps
        if p.sel in (0, 1):
            img = asset(f"char{p.sel}_{int(self.time * 8) % 4}.png")
        else:
            img = asset(f"char{p.sel}.png")
        stretch = 1.18 if Action.RAISE in p.pose else 1.0
        h = int(0.98 * ps * (0.78 if p.squat_t > 0 else stretch))
        w = int(img.get_width() * h / img.get_height())
        sprite = scaled(img, w)
        if p.sel >= 2:
            sprite = pygame.transform.rotate(
                sprite, math.sin(self.time * 11) * 3)
        if Action.PUNCH in p.pose:
            sprite = pygame.transform.rotate(sprite, -10)
        if Action.BALANCE in p.pose:
            sprite = pygame.transform.rotate(
                sprite, math.sin(self.time * 6) * 7)
        if Action.HIGH_KNEE in p.pose:
            bob = abs(math.sin(self.time * 18)) * 0.16 * ps
        view.blit(sprite, (px - sprite.get_width() / 2,
                           py - p.jump_h * ps - sprite.get_height() - bob))
        # HUD
        label = "P1" if idx == 0 else "P2"
        if self.num_players == 1:
            label = "单人"
        pygame.draw.rect(view, (16, 42, 74),
                         (14, 12, 240, 86), border_radius=16)
        view.blit(font.render(f"★ {int(p.score)}", True, (255, 255, 255)), (28, 20))
        view.blit(font.render(
            f"{label} · {int(p.dist)}m · 连击 x{p.combo} · {'♥' * max(0, p.lives)}",
            True, (255, 190, 90)), (28, 58))
        nxt = min((o for o in p.obstacles if not o.passed),
                  key=lambda o: o.d, default=None)
        pygame.draw.rect(view, (255, 248, 235), (vw - 330, 12, 316, 52),
                         border_radius=12)
        text = (f"下一个：{KIND[nxt.kind][0]}" if nxt else "下一个障碍：—")
        surf = font.render(text, True, (90, 55, 30))
        view.blit(surf, (vw - 172 - surf.get_width() / 2, 23))
        for text, fx, fy, life in p.popups:
            surf = big_font.render(text, True, (255, 170, 30))
            view.blit(surf, (vw * fx - surf.get_width() / 2, H * fy))
        if p.msg_t > 0:
            m = big_font.render(p.msg, True, (230, 60, 40))
            view.blit(m, (vw / 2 - m.get_width() / 2, 130))
        if p.flash > 0:
            overlay = pygame.Surface((vw, H), pygame.SRCALPHA)
            overlay.fill((255, 0, 0, int(100 * p.flash / 0.35)))
            view.blit(overlay, (0, 0))
        if p.over:
            overlay = pygame.Surface((vw, H), pygame.SRCALPHA)
            overlay.fill((0, 0, 0, 115))
            view.blit(overlay, (0, 0))
            m = big_font.render(f"结束 · {int(p.score)} 分", True, (255, 255, 255))
            view.blit(m, (vw / 2 - m.get_width() / 2, 300))

    def _draw_obstacle(self, view, vw, ob, font):
        if ob.kind in ("star", "brick", "beam", "puddle"):
            x, y, sc = self._proj(vw, ob.lane * LANE_W, ob.d)
            u = sc
            pygame.draw.ellipse(view, (90, 75, 45),
                                (x - 0.8 * u, y - 0.1 * u, 1.6 * u, 0.2 * u))
            if ob.kind == "star":
                cy = y - 2.0 * u
                pts = []
                for i in range(10):
                    r = (0.75 if i % 2 == 0 else 0.32) * u
                    a = -math.pi / 2 + i * math.pi / 5 + self.time * 2
                    pts.append((x + r * math.cos(a), cy + r * math.sin(a)))
                pygame.draw.polygon(view, (255, 205, 50), pts)
                pygame.draw.polygon(view, (230, 160, 20), pts, max(2, int(0.05 * u)))
            elif ob.kind == "brick":
                pygame.draw.rect(view, (190, 90, 70),
                                 (x - 1.0 * u, y - 1.9 * u, 2.0 * u, 1.9 * u),
                                 border_radius=max(2, int(0.08 * u)))
                for r in range(4):
                    yy = y - (0.45 + r * 0.45) * u
                    pygame.draw.line(view, (150, 65, 50), (x - 1.0 * u, yy),
                                     (x + 1.0 * u, yy), max(1, int(0.04 * u)))
                pygame.draw.circle(view, (255, 230, 200), (int(x), int(y - 0.95 * u)),
                                   int(0.32 * u))
            elif ob.kind == "beam":
                pygame.draw.rect(view, (160, 110, 70),
                                 (x - 0.28 * u, y - 0.55 * u, 0.56 * u, 0.55 * u))
                pygame.draw.rect(view, (200, 150, 95),
                                 (x - 1.15 * u, y - 0.75 * u, 2.3 * u, 0.22 * u),
                                 border_radius=max(2, int(0.06 * u)))
            else:  # puddle
                pygame.draw.ellipse(view, (90, 170, 235),
                                    (x - 1.15 * u, y - 0.32 * u, 2.3 * u, 0.5 * u))
                pygame.draw.ellipse(view, (160, 215, 250),
                                    (x - 0.7 * u, y - 0.24 * u, 1.0 * u, 0.22 * u))
            label = KIND[ob.kind][0]
            surf = font.render(label, True, (255, 255, 255))
            bg = pygame.Rect(x - surf.get_width() / 2 - 10,
                             y - 2.95 * u, surf.get_width() + 20, 34)
            pygame.draw.rect(view, KIND[ob.kind][1], bg, border_radius=10)
            view.blit(surf, (x - surf.get_width() / 2, bg.y + 4))
            return
        x, y, s = self._proj(vw, ob.lane * LANE_W, ob.d)
        w = 2.3 * s
        pygame.draw.ellipse(view, (90, 75, 45),
                            (x - w * 0.5, y - 0.07 * s, w, 0.14 * s))
        img = asset(ob.kind + ".png")
        h = blit_scaled(view, img, x, y, w)
        top = y - h
        text, color = KIND[ob.kind]
        surf = font.render(text, True, color)
        scale = min(1.0, s / 110)
        if scale < 0.45:
            return
        surf = pygame.transform.smoothscale(
            surf, (int(surf.get_width() * scale),
                   int(surf.get_height() * scale)))
        tw, th = surf.get_width() + 22, surf.get_height() + 10
        ly = top - 0.18 * s - th
        pygame.draw.rect(view, (255, 255, 255), (x - tw / 2, ly, tw, th),
                         border_radius=9)
        pygame.draw.rect(view, color, (x - tw / 2, ly, tw, th), 3,
                         border_radius=9)
        view.blit(surf, (x - surf.get_width() / 2, ly + 5))

    def _draw_select(self, screen, font, big_font):
        self._draw_bg(screen, W)
        title = big_font.render(
            "双人选人物" if self.num_players == 2 else "选择你的人物",
            True, (255, 255, 255))
        screen.blit(title, (W / 2 - title.get_width() / 2, 60))
        hint = font.render(
            "玩家1 用 A/D 切换 · 玩家2 用 ←→ 切换 · 回车开始"
            if self.num_players == 2 else "A/D 或 ←→ 切换 · 回车开始",
            True, (255, 255, 255))
        screen.blit(hint, (W / 2 - hint.get_width() / 2, 130))
        for i, c in enumerate(CHARACTERS):
            x, y = 140 + i * 260, 200
            pygame.draw.rect(screen, (255, 255, 255), (x, y, 220, 310),
                             border_radius=20)
            bob = math.sin(self.time * 6) * 6 if any(
                p.sel == i for p in self.players) else 0
            img = asset(f"char{i}.png")
            h = 235
            w = int(img.get_width() * h / img.get_height())
            screen.blit(pygame.transform.smoothscale(img, (w, h)),
                        (x + 110 - w / 2, y + 245 + bob - h))
            name = font.render(c["name"], True, (38, 50, 56))
            screen.blit(name, (x + 110 - name.get_width() / 2, y + 262))
            for pi, p in enumerate(self.players):
                if p.sel == i:
                    color = (240, 127, 19) if pi == 0 else (38, 166, 154)
                    pygame.draw.rect(screen, color,
                                     (x + pi * 6, y + pi * 6,
                                      220 - pi * 12, 310 - pi * 12),
                                     5, border_radius=20)
                    badge = font.render(f"玩家{pi + 1}", True, (255, 255, 255))
                    pygame.draw.rect(screen, color,
                                     (x + 10 + pi * 100, y + 10, 92, 40),
                                     border_radius=10)
                    screen.blit(badge, (x + 24 + pi * 100, y + 17))
        pygame.draw.rect(screen, (240, 127, 19), (W / 2 - 150, 570, 300, 72),
                         border_radius=36)
        start = big_font.render("回车开始", True, (255, 255, 255))
        screen.blit(start, (W / 2 - start.get_width() / 2, 582))
