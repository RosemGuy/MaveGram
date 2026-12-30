#!/usr/bin/env python3
"""Простой фон окна установки (заготовка; текущий фон нарисован вручную): светлый, с обводками мест под MaveGram.app и «Программы».
Пишет Resources/dmg-background.png (560×360) и @2x (1120×720).
Координаты совпадают с scripts/make_dmg.sh: иконки 112 pt, центры (150,170) и (410,170)."""
import os
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
W, H = 560, 360
SPOTS = [(150, 170), (410, 170)]
BOX_W, BOX_H = 150, 166          # иконка 112 + подпись Finder под ней
RADIUS = 20
DASH, GAP = 7, 5


def dashed_round_rect(d, box, r, k, color):
    x0, y0, x1, y1 = box
    # контур скруглённого прямоугольника как ломаная
    import math
    pts = []
    for cx, cy, a0 in ((x1 - r, y0 + r, -90), (x1 - r, y1 - r, 0), (x0 + r, y1 - r, 90), (x0 + r, y0 + r, 180)):
        for i in range(0, 91, 3):
            a = math.radians(a0 + i)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    pts.append(pts[0])
    # пунктир по длине контура
    on, left, draw = True, DASH * k, []
    for (ax, ay), (bx, by) in zip(pts, pts[1:]):
        seg = math.hypot(bx - ax, by - ay)
        t = 0.0
        while t < seg:
            step = min(left, seg - t)
            p = (ax + (bx - ax) * t / seg, ay + (by - ay) * t / seg)
            q = (ax + (bx - ax) * (t + step) / seg, ay + (by - ay) * (t + step) / seg)
            if on:
                d.line([p, q], fill=color, width=2 * k)
            t += step
            left -= step
            if left <= 1e-6:
                on = not on
                left = (DASH if on else GAP) * k


def render(k):
    S = 4  # суперсэмплинг для гладких линий
    s = k * S
    im = Image.new("RGB", (W * s, H * s))
    d = ImageDraw.Draw(im)
    for y in range(H * s):  # едва заметный вертикальный градиент
        t = y / (H * s - 1)
        c = tuple(int(a + (b - a) * t) for a, b in zip((248, 249, 251), (236, 239, 243)))
        d.line([(0, y), (W * s, y)], fill=c)
    for cx, cy in SPOTS:
        box = ((cx - BOX_W / 2) * s, (cy - 64) * s, (cx + BOX_W / 2) * s, (cy - 64 + BOX_H) * s)
        d.rounded_rectangle(box, RADIUS * s, fill=(255, 255, 255))
        dashed_round_rect(d, box, RADIUS * s, s, (176, 184, 196))
    return im.resize((W * k, H * k), Image.LANCZOS)


if __name__ == "__main__":
    import sys
    # Фон в Resources нарисован вручную — без --force не затираем
    if os.path.exists(os.path.join(ROOT, "Resources", "dmg-background.png")) and "--force" not in sys.argv:
        sys.exit("Resources/dmg-background.png уже есть. Перезаписать: --force")
    render(1).save(os.path.join(ROOT, "Resources", "dmg-background.png"))
    render(2).save(os.path.join(ROOT, "Resources", "dmg-background@2x.png"))
    print("Resources/dmg-background.png, Resources/dmg-background@2x.png")
