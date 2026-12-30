#!/usr/bin/env python3
"""Рисует иконку MaveGram (синий «леденцовый» квадрат в духе 10.8 с белым облачком)
и собирает AppIcon.icns из PNG-блоков, которые понимает OS X 10.7+.
Запуск: python3 scripts/make_icon.py Resources/AppIcon.icns
"""
import io
import os
import struct
import sys

from PIL import Image, ImageDraw, ImageFilter


def render(size):
    s = 4  # суперсэмплинг для гладких краёв
    S = size * s
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # Тень
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [S * 0.09, S * 0.11, S * 0.91, S * 0.95], radius=S * 0.2, fill=(0, 0, 0, 90))
    img.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(S * 0.025)))

    # Тело с вертикальным градиентом
    grad = Image.new("RGBA", (S, S))
    gd = ImageDraw.Draw(grad)
    top, bottom = (92, 178, 245), (22, 104, 206)
    for y in range(S):
        t = y / (S - 1)
        gd.line([(0, y), (S, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([S * 0.08, S * 0.07, S * 0.92, S * 0.91], radius=S * 0.2, fill=255)
    img.paste(grad, (0, 0), mask)

    # Глянцевый блик сверху
    gloss = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(gloss).ellipse([S * -0.1, S * -0.45, S * 1.1, S * 0.48], fill=(255, 255, 255, 60))
    gm = Image.new("L", (S, S), 0)
    gm.paste(mask)
    img.paste(Image.alpha_composite(img, gloss), (0, 0), gm)

    # Белое облачко-реплика
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([S * 0.22, S * 0.25, S * 0.78, S * 0.66], radius=S * 0.14, fill=(255, 255, 255, 255))
    d.polygon([(S * 0.33, S * 0.6), (S * 0.27, S * 0.79), (S * 0.48, S * 0.64)], fill=(255, 255, 255, 255))
    # Три точки «печатает…»
    for i, x in enumerate((0.36, 0.5, 0.64)):
        r = S * 0.045
        d.ellipse([S * x - r, S * 0.455 - r, S * x + r, S * 0.455 + r], fill=(38, 124, 222, 255))

    return img.resize((size, size), Image.LANCZOS)


def png(size):
    buf = io.BytesIO()
    render(size).save(buf, "PNG")
    return buf.getvalue()


def main(out):
    """Пишет набор PNG (AppIcon.iconset). .icns собирает iconutil на Mac:
    `iconutil -c icns AppIcon.iconset` — он кладёт форматы, которые 10.8/10.9
    правильно читают в мелких размерах (самодельный icns с PNG 16/32 px
    Центр уведомлений показывал «шумом»)."""
    os.makedirs(out, exist_ok=True)
    for size in (16, 32, 128, 256, 512):
        for k in (1, 2):
            render(size * k).save(os.path.join(out, "icon_%dx%d%s.png" % (size, size, "@2x" if k == 2 else "")))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "AppIcon.iconset")
