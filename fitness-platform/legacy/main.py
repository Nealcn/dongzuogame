"""体感健身游戏平台 M1：大厅 + 障碍跑酷（键盘版）。
运行：python main.py   （或双击 启动.bat）
自测：python main.py --selftest
"""
import sys
import pygame

from perception.sources import KeyboardSource
from platform_core import storage
from games.runner import Runner

W, H = 1280, 720
GAMES = [Runner()]          # 新游戏在这里注册
COMING = ["拍篮球（M2）", "接水果（M3）", "深蹲挖矿（M3）"]


def make_fonts():
    names = ["microsoftyahei", "simhei", "pingfangsc", "notosanscjksc", "arial"]
    return (pygame.font.SysFont(names, 30),
            pygame.font.SysFont(names, 54, bold=True),
            pygame.font.SysFont(names, 26))


def draw_lobby(screen, font, big_font, small, profile):
    screen.fill((245, 248, 250))
    title = big_font.render("体感健身游戏", True, (30, 90, 160))
    screen.blit(title, (W / 2 - title.get_width() / 2, 90))
    sub = font.render("键盘版 M1 · 摄像头识别接入中", True, (110, 110, 110))
    screen.blit(sub, (W / 2 - sub.get_width() / 2, 165))

    y = 270
    for i, g in enumerate(GAMES):
        rect = pygame.Rect(W / 2 - 320, y, 640, 92)
        pygame.draw.rect(screen, (255, 255, 255), rect, border_radius=16)
        pygame.draw.rect(screen, (30, 90, 160), rect, 3, border_radius=16)
        name = font.render(f"{i + 1}. {g.name}", True, (30, 30, 30))
        screen.blit(name, (rect.x + 32, rect.y + 14))
        rec = profile["games"].get(g.game_id)
        info = (f"最佳 {rec['best_score']} 分 · 玩过 {rec['plays']} 次"
                if rec else "还没玩过")
        screen.blit(small.render(info, True, (130, 130, 130)),
                    (rect.x + 32, rect.y + 54))
        y += 116
    for name in COMING:
        rect = pygame.Rect(W / 2 - 320, y, 640, 64)
        pygame.draw.rect(screen, (235, 238, 240), rect, border_radius=16)
        t = font.render(name, True, (160, 160, 160))
        screen.blit(t, (rect.x + 32, rect.y + 16))
        y += 82
    hint = font.render("按 1 单人 · 按 2 双人分屏 · Esc 退出", True, (90, 90, 90))
    screen.blit(hint, (W / 2 - hint.get_width() / 2, H - 64))


def draw_game_over(screen, font, big_font, game, record):
    screen.fill((245, 248, 250))
    r = game.result()
    lines = [
        (big_font, "游戏结束", (30, 90, 160), 170),
        (font, (f"玩家1 {r['scores'][0]} 分 VS 玩家2 {r['scores'][1]} 分 · "
                + ("平局" if r['scores'][0] == r['scores'][1]
                   else f"玩家{1 if r['scores'][0] > r['scores'][1] else 2} 获胜"))
         if len(r.get('scores', [])) == 2
         else f"本局得分 {r['score']} · 坚持了 {r['duration_sec']} 秒",
         (40, 40, 40), 280),
        (font, f"历史最佳 {record['best_score']} 分 · 共玩 {record['plays']} 次",
         (110, 110, 110), 335),
        (font, "回车 再来一局 · Esc 返回大厅", (90, 90, 90), 450),
    ]
    for f, text, color, y in lines:
        s = f.render(text, True, color)
        screen.blit(s, (W / 2 - s.get_width() / 2, y))


def main():
    selftest = "--selftest" in sys.argv
    pygame.init()
    screen = pygame.display.set_mode((W, H))
    pygame.display.set_caption("体感健身游戏")
    font, big_font, small = make_fonts()
    clock = pygame.time.Clock()
    source = KeyboardSource()
    profile = storage.load_profile()

    state = "lobby"          # lobby / playing / game_over
    game = None
    record = None
    frames = 0

    while True:
        dt = min(clock.tick(60) / 1000, 0.05)
        events = pygame.event.get()
        for e in events:
            if e.type == pygame.QUIT:
                return
            if e.type == pygame.KEYDOWN:
                if state == "lobby":
                    if e.key == pygame.K_ESCAPE:
                        return
                    if e.key in (pygame.K_1, pygame.K_2, pygame.K_RETURN):
                        game = GAMES[0]
                        game.start(2 if e.key == pygame.K_2 else 1)
                        state = "playing"
                elif state == "playing" and e.key == pygame.K_ESCAPE:
                    state = "lobby"
                elif state == "game_over":
                    if e.key == pygame.K_RETURN:
                        game.start(game.num_players)
                        state = "playing"
                    elif e.key == pygame.K_ESCAPE:
                        state = "lobby"

        if selftest:  # 无头自测：自动开局，随机动作跑 600 帧
            import random
            from actions.events import Action, ActionEvent
            if state == "lobby":
                game = GAMES[0]
                game.start(2)
                game.phase = "play"
                state = "playing"
            fake = [[ActionEvent(random.choice(list(Action)[:4]))]
                    if frames % 45 == 0 else [],
                    [ActionEvent(random.choice(list(Action)[:4]))]
                    if frames % 60 == 0 else []]
            if game.update(1 / 60, fake) == "game_over":
                game.start(2)
                game.phase = "play"
            game.draw(screen, font, big_font)
            frames += 1
            if frames >= 600:
                print("SELFTEST OK", game.result())
                return
            continue

        if state == "lobby":
            draw_lobby(screen, font, big_font, small, profile)
        elif state == "playing":
            game.handle_keys(events)
            if game.update(dt, source.poll(events, game.num_players)) == "game_over":
                record = storage.record_result(game.game_id, game.result())
                profile = storage.load_profile()
                state = "game_over"
            else:
                game.draw(screen, font, big_font)
        elif state == "game_over":
            draw_game_over(screen, font, big_font, game, record)
        pygame.display.flip()


if __name__ == "__main__":
    main()
