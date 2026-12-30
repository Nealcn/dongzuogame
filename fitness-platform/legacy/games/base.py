"""游戏基类：新增游戏继承它，在 app.py 注册即可，不改平台代码。"""


class Game:
    game_id = "base"
    name = "未命名游戏"
    actions_used = []

    def start(self):
        pass

    def update(self, dt, events):
        """dt 秒；events 为 ActionEvent 列表。返回 'game_over' 表示结束。"""
        return None

    def draw(self, screen, font, big_font):
        pass

    def result(self):
        return {"score": 0, "duration_sec": 0}
