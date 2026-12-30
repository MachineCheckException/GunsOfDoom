"""Sector H ceramic panels. The orange return line leads to the south lift."""
from math import cos, sin, tau
from random import Random
from PIL import Image, ImageChops, ImageDraw, ImageFilter

INK = "#263842"
BLUE = "#375664"
STEEL = "#8da2a9"
STRIP = "#c7d7de"
IVORY = "#f4f4e3"
TEAL = "#187586"
ORANGE = "#ff8e31"
GLOW = "#86fbe4"


def draw(brush, rect, line, stripes):
    rng = Random(871)
    rect(brush, -30, -24, 60, 48, INK)
    for i in range(-15, 15):
        for j in range(-12, 12):
            x, y = 2 * i, 2 * j
            v = rng.randint(-7, 7)
            if abs(x + 1) > 24 or abs(y + 1) > 18:
                rgb = (94, 114, 125)
            elif 8 < abs(x + 1) < 18 and 8 < abs(y + 1) < 16:
                rgb = (122, 161, 162) if y > 0 else (166, 152, 145)
            else:
                rgb = (160, 177, 180)
            t = tuple(n + v for n in rgb)
            rect(brush, x + .036, y + .036, 1.916, 1.916, t)
            rect(brush, x + .06, y + .06, 1.86, .034, STRIP)
            rect(brush, x + .06, y + .06, .034, 1.86, STRIP)
            for dx in (.116, 1.82):
                for dy in (.116, 1.82):
                    rect(brush, x + dx, y + dy, .078, .078, BLUE)
            if (i * 13 + 19 * j) % 17 == 0:
                rect(brush, x + .26, y + .49, 1.48, 1.02, INK)
                for k in range(10):
                    rect(brush, x + .32, y + .54 + k * .093, 1.36, .04, STEEL)
    # Continuous divided lanes around the control floor.
    for sign in (-1, 1):
        for r in (4.72, 8.19):
            for d, c, t in [(0, BLUE, .241), (0, IVORY, .069)]:
                x = (r + d) * sign
                rect(brush, x - t / 2, -17.9, t, 35.8, c)
                rect(brush, -19.2, x - t / 2, 38.4, t, c)
        cx = 13.1 * sign
        for y in (-12.1, 12.1):
            color = TEAL if y > 0 else "#bc562b"
            rect(brush, cx - 1.29, y - 1.29, 2.58, 2.58, color)
            rect(brush, cx - 1.21, y - 1.21, 2.42, 2.42, IVORY)
            rect(brush, cx - 1.14, y - 1.14, 2.28, 2.28, color)
            if y > 0:
                rect(brush, cx - .8, y - .27, 1.6, .54, IVORY)
                rect(brush, cx - .27, y - .8, .54, 1.6, IVORY)
            else:
                stripes(brush, cx - .92, y - .28, 4, IVORY, .43, .56)
        for wx in (-22, 22):
            y = sign * 2.92
            rect(brush, wx - 1.96, y - .14, 3.92, .28, INK)
            stripes(brush, wx - 1.84, y - .14, 10, ORANGE, .36, .28)
        for v in (0, 2.15, -2.15):
            for x, y in [(sign * 22, v), (v, sign * 21.2)]:
                rect(brush, x - .8, y - .71, 1.6, 1.42, INK)
                for offset in (-.6, .53):
                    rect(brush, x + offset, y - .55, .07, 1.1, ORANGE)
                    rect(brush, x - .6, y + offset, 1.2, .07, ORANGE)
        for y in (-15, 0, 15):
            x = sign * 28.36
            for offset in (-2.43, 2.43):
                rect(brush, x - 1.52, y + offset, 3.04, .13, IVORY)
    for width, c in ((.42, INK), (.26, ORANGE)):
        rect(brush, 0, -width / 2, 6.35 + width / 2, width, c)
        rect(brush, 6.35 - width / 2, -20.7 - width / 2, width, 20.7 + width / 2, c)
        rect(brush, 6.35, -20.7 - width / 2, 5.55, width, c)
    for y in (-1.9, -5.9, -10.14, -14.21, -18.18):
        for s in (-1, 1):
            line(brush, (6.35 + .62 * s, y + .56), (6.35, y), INK, .28)
            line(brush, (6.35 + .62 * s, y + .56), (6.35, y), ORANGE, .16)
    for w, c in [(5.48, INK), (5.27, ORANGE), (4.93, INK)]:
        rect(brush, 11.9 - w / 2, -20.7 - w / 2, w, w, c)
    for i in range(4):
        for s in (-1, 1):
            y = -19.9 - i * .71
            line(brush, (11.9 + 1.71 * s, y + .75), (11.9, y), ORANGE, .34)


def lighting(base, point):
    p = ImageDraw.Draw(base)
    for r, w, c in [(4.16, 5, INK), (4.04, 17, TEAL), (3.99, 2, IVORY), (3.6, 3, INK)]:
        p.ellipse((point(-r, r), point(r, -r)), outline=c, width=w)
    for i in range(24):
        a = i * tau / 24
        p.line([point(r * cos(a), r * sin(a)) for r in (3.56, 4.12)], IVORY, 3)
    p.ellipse((point(-2.39, 2.39), point(2.39, -2.39)), fill=BLUE, outline=INK, width=6)
    p.ellipse((point(-2.13, 2.13), point(2.13, -2.13)), outline=GLOW, width=3)
    for x in (-1, .41):
        p.rectangle((point(x, 1.13), point(x + .59, -1.13)), fill=IVORY)
    p.rectangle((point(-1, .26), point(1, -.26)), fill=IVORY)
    lightmap = Image.new("RGB", base.size)
    lights = ImageDraw.Draw(lightmap)
    for x in range(-28, 29, 4):
        for y in range(-22, 23, 4):
            lights.rectangle((point(x - 1.44, y + .5), point(x + 1.44, y - .5)), fill=(44, 58, 62))
    for sign in (-1, 1):
        for dy in (-1, 1):
            x, y = 10.4 * sign, 3.0 * dy
            lights.ellipse((point(x - 2.72, y + 2.7), point(x + 2.72, y - 2.7)), fill=(5, 65, 53))
    lights.line((point(9.25, -23.64), point(14.55, -23.64)), (154, 65, 14), width=48)
    return ImageChops.add(base, lightmap.filter(ImageFilter.GaussianBlur(25)))


def landmarks(draw, xy):
    for x in (-13.1, 13.1):
        for dx, dy in ((1.24, .38), (.38, 1.24)):
            draw.rectangle((xy(x - dx, 12.1 + dy), xy(x + dx, 12.1 - dy)), fill=GLOW)
    for x, y, forward, right in [(-22, 0, (1, 0), (0, 1)), (22, 0, (-1, 0), (0, 1)),
                                  (0, -21.2, (0, 1), (1, 0)), (0, 21.2, (0, -1), (1, 0))]:
        for position in (-2.15, 0, 2.15):
            points = [xy(x + u * forward[0] + (v + position) * right[0],
                         y + u * forward[1] + (v + position) * right[1])
                      for u, v in ((-.48, -.51), (.59, 0), (-.48, .51))]
            draw.polygon(points, fill=IVORY)
    draw.rectangle((xy(9.4, -18.3), xy(14.4, -23.1)), fill=INK, outline=ORANGE, width=3)
    for j in range(2):
        y = -19.34 - 1.54 * j
        draw.line([xy(10.32, y), xy(11.9, y - .92), xy(13.48, y)], fill=ORANGE, width=4)
