#!/usr/bin/env python3
"""程序化表面贴图生成（画面六技 v28）：噪点 albedo 调制 + 法线 + 粗糙度。

全部可平铺（周期晶格值噪声），256x256，输出到 assets/textures/。
albedo 是近白调制图（乘在材质色上），不改变色板色相；
法线由同一高度场求导；粗糙度为灰度图（泥坑湿润低粗糙、未来板岩半光滑）。
重跑：python3 tools/make_surface_textures.py
"""
import math
import os
import random

from PIL import Image

SIZE = 256
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "textures")


def lattice(period, rng):
    return [[rng.random() for _ in range(period)] for _ in range(period)]


def sample(grid, u, v):
    """周期双线性采样，u/v 为 0..1。"""
    p = len(grid)
    x, y = u * p, v * p
    x0, y0 = int(math.floor(x)) % p, int(math.floor(y)) % p
    x1, y1 = (x0 + 1) % p, (y0 + 1) % p
    fx, fy = x - math.floor(x), y - math.floor(y)
    sx, sy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a = grid[y0][x0] * (1 - sx) + grid[y0][x1] * sx
    b = grid[y1][x0] * (1 - sx) + grid[y1][x1] * sx
    return a * (1 - sy) + b * sy


def fbm(seed, octaves=(4, 8, 16, 32, 64), weights=(0.34, 0.26, 0.2, 0.12, 0.08)):
    rng = random.Random(seed)
    grids = [lattice(p, rng) for p in octaves]
    field = [[0.0] * SIZE for _ in range(SIZE)]
    for y in range(SIZE):
        for x in range(SIZE):
            u, v = x / SIZE, y / SIZE
            field[y][x] = sum(w * sample(g, u, v) for g, w in zip(grids, weights))
    lo = min(min(r) for r in field)
    hi = max(max(r) for r in field)
    return [[(c - lo) / (hi - lo) for c in r] for r in field]


def speckles(seed, count, radius):
    """可平铺的斑点高度层（石子/草簇/气泡）。"""
    rng = random.Random(seed)
    field = [[0.0] * SIZE for _ in range(SIZE)]
    pts = [(rng.random() * SIZE, rng.random() * SIZE, rng.uniform(0.5, 1.0))
           for _ in range(count)]
    r = int(radius * 2)
    for cx, cy, amp in pts:
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                d2 = (dx * dx + dy * dy) / (radius * radius)
                if d2 < 4:
                    x, y = int(cx + dx) % SIZE, int(cy + dy) % SIZE
                    field[y][x] = max(field[y][x], amp * math.exp(-d2 * 1.6))
    return field


def combine(a, b, wa, wb):
    return [[wa * a[y][x] + wb * b[y][x] for x in range(SIZE)] for y in range(SIZE)]


def save_albedo(name, height, lo, hi, tint=(1.0, 1.0, 1.0)):
    img = Image.new("RGB", (SIZE, SIZE))
    px = img.load()
    for y in range(SIZE):
        for x in range(SIZE):
            v = lo + (hi - lo) * height[y][x]
            px[x, y] = tuple(max(0, min(255, int(255 * v * t))) for t in tint)
    img.save(os.path.join(OUT, name + "_albedo.png"))


def save_normal(name, height, strength):
    img = Image.new("RGB", (SIZE, SIZE))
    px = img.load()
    for y in range(SIZE):
        for x in range(SIZE):
            dx = (height[y][(x + 1) % SIZE] - height[y][(x - 1) % SIZE]) * strength
            dy = (height[(y + 1) % SIZE][x] - height[(y - 1) % SIZE][x]) * strength
            inv = 1.0 / math.sqrt(dx * dx + dy * dy + 1.0)
            px[x, y] = (int(255 * (0.5 - 0.5 * dx * inv)),
                        int(255 * (0.5 + 0.5 * dy * inv)),
                        int(255 * inv))
    img.save(os.path.join(OUT, name + "_normal.png"))


def save_roughness(name, height, lo, hi):
    img = Image.new("L", (SIZE, SIZE))
    px = img.load()
    for y in range(SIZE):
        for x in range(SIZE):
            px[x, y] = int(255 * (lo + (hi - lo) * height[y][x]))
    img.save(os.path.join(OUT, name + "_rough.png"))


def panel_lines():
    """未来板岩的拼板缝（可平铺：缝在 0 与 0.5 处）。"""
    field = [[0.0] * SIZE for _ in range(SIZE)]
    for y in range(SIZE):
        for x in range(SIZE):
            du = min(abs(x / SIZE), abs(x / SIZE - 0.5), abs(x / SIZE - 1.0))
            dv = min(abs(y / SIZE), abs(y / SIZE - 0.5), abs(y / SIZE - 1.0))
            seam = min(du, dv) * SIZE
            field[y][x] = 1.0 - math.exp(-seam * seam / 6.0)
    return field


def main():
    os.makedirs(OUT, exist_ok=True)
    # 草地：细噪点 + 草簇斑点，高粗糙
    h = combine(fbm(11), speckles(12, 900, 2.2), 0.62, 0.55)
    save_albedo("grass", h, 0.78, 1.10, (0.94, 1.04, 0.90))
    save_normal("grass", h, 1.6)
    save_roughness("grass", fbm(13), 0.88, 1.0)
    # 土路：中频噪点 + 石子，粗糙偏高
    h = combine(fbm(21), speckles(22, 420, 3.0), 0.7, 0.5)
    save_albedo("dirt", h, 0.80, 1.08, (1.04, 1.0, 0.92))
    save_normal("dirt", h, 2.2)
    save_roughness("dirt", fbm(23), 0.82, 0.98)
    # 泥坑：大块湿泥斑 + 气泡，低粗糙（湿润反光）与干土拉开
    h = combine(fbm(31, (3, 6, 12, 24), (0.42, 0.3, 0.18, 0.1)),
                speckles(32, 160, 4.5), 0.75, 0.45)
    save_albedo("mud", h, 0.72, 1.12, (1.02, 0.96, 0.9))
    save_normal("mud", h, 2.6)
    save_roughness("mud", fbm(33, (3, 6, 12), (0.5, 0.32, 0.18)), 0.28, 0.62)
    # 未来板岩：拼板缝 + 细噪点，半光滑
    h = combine(panel_lines(), fbm(41), 0.72, 0.34)
    save_albedo("slate", h, 0.74, 1.06, (0.94, 0.99, 1.08))
    save_normal("slate", h, 2.4)
    save_roughness("slate", fbm(43), 0.30, 0.52)
    # 砖墙（紫色编码）：细颗粒噪点，中粗糙
    h = combine(fbm(51, (6, 12, 24, 48), (0.36, 0.3, 0.2, 0.14)),
                speckles(52, 500, 1.8), 0.72, 0.4)
    save_albedo("brick", h, 0.80, 1.10)
    save_normal("brick", h, 1.8)
    save_roughness("brick", fbm(53), 0.66, 0.88)
    print("textures written to", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
