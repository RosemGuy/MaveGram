#!/usr/bin/env python3
"""Логотип для окна входа в духе OS X Lion: иконка + «MaveGram» хромом с отражением.

Шрифт — Source Sans 3 (Adobe, SIL OFL 1.1, vendor/fonts): открытый гуманистический
гротеск, близкий к Myriad, которым набраны логотипы OS X (Myriad платный, встраивать нельзя).
Пишет Resources/LoginLogo.png и LoginLogo@2x.png (прозрачный фон).
Запуск: python3 scripts/make_wordmark.py
"""
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
sys.path.insert(0, HERE)
from make_icon import render as render_icon  # noqa: E402

FONT = os.path.join(ROOT, "vendor", "fonts", "SourceSans3-Regular.ttf")
TEXT = "MaveGram"
ICON = 64          # pt
GAP = 10           # между иконкой и надписью, pt
CAP = 54           # размер шрифта, pt
REFLECT = 0.42     # высота отражения относительно высоты объекта
SS = 4             # суперсэмплинг


def lerp(a, b, t):
    return a + (b - a) * t


def gradient_column(h, stops):
    """Вертикальный градиент серого по опорным точкам [(t, value)]."""
    col = Image.new("L", (1, h))
    px = col.load()
    for y in range(h):
        t = y / max(1, h - 1)
        for (t0, v0), (t1, v1) in zip(stops, stops[1:]):
            if t0 <= t <= t1:
                px[0, y] = int(lerp(v0, v1, (t - t0) / max(1e-6, t1 - t0)))
                break
    return col


def chrome_text(scale):
    font = ImageFont.truetype(FONT, int(CAP * scale))
    asc, desc = font.getmetrics()
    box = font.getbbox(TEXT)
    w, h = box[2] + int(4 * scale), asc + desc
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).text((int(2 * scale), 0), TEXT, font=font, fill=255)
    top, base = box[1], asc   # верх заглавных и базовая линия
    # Хром как в логотипах Lion: светлеет к середине, резкий тёмный «горизонт», внизу снова светлее
    # Горизонт чуть выше верха строчных, чтобы и «ave»/«ram» получили светлую часть
    stops = [(0.0, 142), (0.40, 205), (0.455, 222), (0.47, 92), (0.60, 70), (0.88, 136), (1.0, 160)]
    g = gradient_column(base - top, stops).resize((w, base - top))
    fill = Image.new("L", (w, h), 176)
    fill.paste(g, (0, top))
    rgb = Image.merge("RGB", (fill, fill, fill.point(lambda v: min(255, v + 6))))
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    # Тонкая тёмная кромка — чтобы светлый верх букв не терялся на светлом окне
    edge = mask.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.GaussianBlur(scale * 0.35))
    out.paste(Image.new("RGBA", (w, h), (60, 60, 64, 70)), (0, 0), edge)
    out.paste(rgb, (0, 0), mask)
    return out, base


def reflect(img, base_y):
    """Отражение под объектом: перевёрнутая копия, плавно гаснущая."""
    obj = img.crop((0, 0, img.width, base_y))
    flip = obj.transpose(Image.FLIP_TOP_BOTTOM)
    rh = int(obj.height * REFLECT)
    flip = flip.crop((0, 0, flip.width, rh))
    fade = gradient_column(rh, [(0, 70), (1, 0)]).resize((flip.width, rh))
    a = ImageChops.multiply(flip.getchannel("A"), fade)
    flip.putalpha(a)
    return flip


def render(scale):
    s = scale * SS
    text, base = chrome_text(s)
    icon = render_icon(int(ICON * s))
    gap = int(GAP * s)
    # Базовая линия надписи — на уровне низа «стекла» иконки (иконка с отступом под тень)
    icon_bottom = int(ICON * s * 0.90)
    W = icon.width + gap + text.width
    top_pad = max(0, base - icon_bottom)
    H = max(icon.height, top_pad + icon_bottom + (icon.height - icon_bottom))
    obj = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ty = top_pad + icon_bottom - base
    iy = top_pad
    obj.alpha_composite(icon, (0, iy))
    obj.alpha_composite(text, (icon.width + gap, ty))
    floor = top_pad + icon_bottom
    ref = reflect(obj, floor)
    out = Image.new("RGBA", (W, floor + int(2 * s) + ref.height), (0, 0, 0, 0))
    out.alpha_composite(obj.crop((0, 0, W, floor)), (0, 0))
    out.alpha_composite(ref, (0, floor + int(2 * s)))
    bbox = out.getbbox()
    out = out.crop(bbox)
    return out.resize((max(1, out.width // SS), max(1, out.height // SS)), Image.LANCZOS)


if __name__ == "__main__":
    r1 = render(1)
    r2 = render(2)
    # @2x ровно вдвое больше @1x — иначе NSImage покажет его не в том размере
    r2 = r2.resize((r1.width * 2, r1.height * 2), Image.LANCZOS)
    r1.save(os.path.join(ROOT, "Resources", "LoginLogo.png"))
    r2.save(os.path.join(ROOT, "Resources", "LoginLogo@2x.png"))
    print("LoginLogo.png", r1.size, "LoginLogo@2x.png", r2.size)
