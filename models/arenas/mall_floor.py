"""Inlaid terrazzo and soft ceiling reflections for the arcade."""
from math import cos, sin, tau
from random import Random
from PIL import Image, ImageChops, ImageDraw, ImageFilter

SAND = "#edc495"
CYAN = "#8de1e0"
JADE = "#477889"
PLUM = "#504f72"
INK = "#263550"


def draw(brush, rect, line, _stripes):
    rng = Random(405)
    for i in range(-18, 18):
        for j in range(-14, 14):
            x, y = i * 1.5, j * 1.5
            v = rng.randint(157, 176)
            color = (v, v + 3, v + 14)
            if j < -11 or abs(i + .5) > 15:
                color = (v - 46, v - 38, v - 22)
            rect(brush, x, y, 1.5, 1.5, color)
    # Continuous inlays signal a walkable path over both floors.
    for sign in (-1, 1):
        for i in range(5):
            y = -16 + i * 8
            x = sign * 24.9
            rect(brush, x - 1.74, y - 2.44, 3.48, 4.88, PLUM)
            rect(brush, x - 1.65, y - 2.35, 3.30, 4.70, JADE)
        for x in (17.87, 20.60):
            for d, c, w in [(0, PLUM, .36), (0, SAND, .11), (.33, INK, .086)]:
                rect(brush, sign * (x + d) - w / 2, -21, w, 42, c)
        for y in (1.69, -1.69):
            for d, c, w in [(0, INK, .34), (0, CYAN, .08)]:
                rect(brush, 0 if sign > 0 else -17.91, y + d - w / 2, 17.91, w, c)
    for y in (-7.68, -10.97, -14.08, -17.52):
        rect(brush, -17.6, y, 35.2, .26, PLUM)
        rect(brush, -17.6, y + .09, 35.2, .08, SAND)
    for y in (8.06, 10.96):
        rect(brush, -17.6, y, 35.2, .21, JADE)
    for j in range(-14, 14):
        line(brush, (-27, j * 1.5), (27, j * 1.5), "#686e7d", .035)
        line(brush, (-27, j * 1.5 + .043), (27, j * 1.5 + .043), "#c7cace", .023)
    for i in range(-18, 18):
        line(brush, (i * 1.5, -21), (i * 1.5, 21), "#686e7d", .035)
    for sign in (-1, 1):
        for x in (4.22, 6.84):
            for k in range(4):
                y = 1.57 - k * .36
                line(brush, (x * sign, y), (x * sign, y - .12), JADE, .21)


def reflections(base, point):
    # The central compass inlay is continuous all the way around the planter.
    p = ImageDraw.Draw(base)
    for r, w, c in [(5.66, 4, INK), (5.5, 2, SAND), (4.03, 17, PLUM),
                    (3.99, 2, SAND), (3.81, 5, JADE), (3.29, 2, INK)]:
        p.ellipse((point(-r, r), point(r, -r)), outline=c, width=w)
    for i in range(36):
        a = i * tau / 36
        p.polygon([point(r * cos(t), r * sin(t)) for r, t in [
            (4.1, a - .084), (5.33, a), (4.1, a + .084), (4.32, a)]],
            fill=JADE if i % 2 == 0 else PLUM)
    haze = Image.new("RGB", base.size)
    shine = ImageDraw.Draw(haze)
    for sign in (-1, 1):
        for x in (9.6, 14.3, 19.3, 25.2):
            for y in range(-18, 19, 6):
                a, b = sign * x, y * 1.0
                hue = (25, 59, 69) if b > 0 else (64, 34, 52)
                shine.ellipse((point(a-1.6, b+.92), point(a+1.6, b-.92)), fill=hue)
        shine.line((point(4.2 * sign, -7.3), point(16.2 * sign, -7.3)), (71, 33, 18), width=35)
        shine.line((point(6.7 * sign, 6.0), point(16.2 * sign, 6.0)), (28, 54, 59), width=35)
    r = 3.55
    shine.ellipse((point(-r, r), point(r, -r)), outline=(20, 139, 151), width=43)
    base = ImageChops.add(base, haze.filter(ImageFilter.GaussianBlur(25)))
    p = ImageDraw.Draw(base, "RGBA")
    for x in range(-24, 25, 6):
        for y in range(-18, 19, 6):
            if abs(x) > 8 or abs(y) > 6:
                p.rectangle((point(x-1.2, y+.14), point(x+1.2, y-.14)), (245, 249, 253, 47))
    return base


def levels(draw, xy):
    # Preserve downstairs cover, trace the mezzanine and stair entrances above.
    for x, y, xx, yy in [(-8.55, 6.9, 8.55, 6.9), (-8.55, 6.9, -8.55, 21),
                         (8.55, 6.9, 8.55, 21)]:
        for i in range(0, 40, 2):
            draw.line([xy(x + (xx - x) * n / 40., y + (yy - y) * n / 40.)
                       for n in (i, i + 1)], "#8df1ec", width=4)
    for x, y, xx, yy in [(-3.52, 18.5, 3.52, 21), (-3.42, 6.9, 3.42, 7.08)]:
        draw.rectangle((xy(x, yy), xy(xx, y)), fill="#263951", outline="#8df1ec", width=3)
    for sign in (-1, 1):
        for i in range(1, 5):
            draw.line([xy((8.55 + i * .91) * sign, y) for y in (12.28, 15.47)], "#8df1ec", width=3)
            draw.line([xy(x * sign, 6.9 - i * .91) for x in (3.9, 7.15)], "#8df1ec", width=3)
