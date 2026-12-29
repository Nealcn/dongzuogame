"""存档：锻炼记录 JSON，放在 config/profile.json。"""
import json
import os

PATH = os.path.join(os.path.dirname(__file__), "..", "config", "profile.json")


def load_profile():
    try:
        with open(PATH, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, json.JSONDecodeError):
        return {"games": {}}


def record_result(game_id, result):
    """result: {"score": int, "duration_sec": float, ...}"""
    profile = load_profile()
    g = profile["games"].setdefault(
        game_id, {"plays": 0, "best_score": 0, "total_sec": 0})
    g["plays"] += 1
    g["best_score"] = max(g["best_score"], result.get("score", 0))
    g["total_sec"] += result.get("duration_sec", 0)
    os.makedirs(os.path.dirname(PATH), exist_ok=True)
    with open(PATH, "w", encoding="utf-8") as f:
        json.dump(profile, f, ensure_ascii=False, indent=2)
    return g
