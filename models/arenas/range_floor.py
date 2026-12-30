"""Warm cork at the firing line and measured white inlays under each rail."""
from random import Random
from PIL import Image, ImageChops, ImageDraw, ImageFilter

INK = "#263335"
METAL = "#596a69"
LIGHT = "#eee4cb"
AMBER = "#ffb453"
TEAL = "#377878"


def draw(brush, rect, line, stripes):
    rng = Random(541)
    rect(brush, -8, -6, 16, 52, INK)
    for i in range(-10, 10):
        for j in range(23):
            tint = rng.randint(-7, 7)
            c = (95+tint, 110+tint, 109+tint)
            rect(brush, i*.8+.022, 2*j+.019, .755, 1.955, c)
    # Planks and rubber standing mats on the shooter side.
    for j in range(18):
        x = -8.0
        while x < 8:
            w = rng.uniform(1.44, 4.82)
            tint = rng.randint(-18, 18)
            rect(brush, x, -6 + j / 3, w-.04, .30, (171+tint, 123+tint, 82+tint))
            x += w
    for x in (-7.15, -3.08, 3.75):
        w = 6.16 if abs(x) < 3.1 else 3.40
        rect(brush, x, -2.46, w, 2.46, INK)
        rect(brush, x+.08, -2.38, w-.16, 2.36, METAL)
        for k in range(21):
            rect(brush, x+.125, -2.3 + .104*k, w-.25, .038, "#364445")
    for x in (-3.31, 3.31):
        rect(brush, x - .16, 0, .32, 44.65, INK)
        rect(brush, x - .066, 0, .132, 44.65, AMBER)
    rect(brush, -7.65, -.115, 15.3, .23, AMBER)
    for s in (-1, 1):
        for m in range(1, 45):
            w = .52 if m % 5 == 0 else .19
            line(brush, (3.53*s, m), ((3.53+w)*s, m), LIGHT, .085)
        x = 4.30 if s > 0 else -6.94
        for t in (0, 2.57):
            rect(brush, x+t, .52, .07, 44, LIGHT)
        for k in range(6):
            rect(brush, x+.3, .52+7.61*k, 2.05, 2.2, INK)
            stripes(brush, x+.39, 1.06+7.61*k, 5, METAL, .34, 1.12)
    for m in (1, 3, 5, 10, 20, 40):
        rect(brush, -3.16, m-.12, 6.32, .24, INK)
        rect(brush, -3.16, m-.051, 6.32, .102, LIGHT)
        for side in (-1, 1):
            x = 2.65*side
            rect(brush, x-.082, m-.39, .164, .78, AMBER)
    for y in range(1, 44):
        rect(brush, -.036, y+.22, .072, .53, LIGHT)
    for side in (-1, 1):
        rect(brush, side*.54 - .085, -.63, .17, .87, LIGHT)
        rect(brush, side*.54 - .045, -.52, .09, .66, TEAL)
    for i in range(2):
        stripes(brush, -7.05 + 11.5*i, -3.91, 8, LIGHT, .32, .56)


def light(base, point):
    cast = Image.new("RGB", base.size)
    p = ImageDraw.Draw(cast)
    for y in range(-4, 45, 4):
        for x in (-5.85, 5.85):
            p.rectangle((point(x-1.42, y+.35), point(x+1.42, y-.35)), fill=(78, 70, 56))
        p.rectangle((point(-2.51, y+.76), point(2.51, y-.76)), fill=(36, 44, 47))
    return ImageChops.add(base, cast.filter(ImageFilter.GaussianBlur(24)))


def bars(draw, xy):
    for y in (1, 3, 5, 10, 20, 40):
        draw.line([xy(-3.31, y), xy(3.31, y)], fill=LIGHT, width=2)
    draw.line([xy(-7.12, 0), xy(7.12, 0)], fill=AMBER, width=4)
