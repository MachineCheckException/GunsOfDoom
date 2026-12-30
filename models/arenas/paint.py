"""Draw the arena's floor, metal grain and HUD plan from its collision blueprint.

No photos, fonts, image downloads or textures from the supplied map. All
coordinates stay in metres. Only the tiny HUD map uses a fixed pixel scale.
"""
import json
import random
import sys
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(sys.argv[1])
PLAN = json.loads((ROOT / "plan.json").read_text())
X0, Y0, X1, Y1 = PLAN["bounds"]
DIMS = X1 - X0, Y1 - Y0
PIECES = PLAN["pieces"]
RNG = random.Random(6811)
RATE = 32


def noise(size, frequency, high, low):
    w, h = [max(2, n // frequency) for n in size]
    image = Image.frombytes("L", (w, h), bytes(RNG.randint(low, high) for _ in range(w * h)))
    return image.resize(size, Image.Resampling.BICUBIC)


def multiply(src, mask):
    return ImageChops.multiply(src, mask.convert("RGB"))


def point(x, y):
    return round(RATE * (x - X0)), round(RATE * (Y1 - y))


def rect(brush, x, y, w, h, color):
    brush.rectangle((point(x, y + h), point(x + w, y)), fill=color)


def line(brush, a, b, color, width=0.075):
    brush.line([point(*a), point(*b)], color, max(1, round(width * RATE)))


def stripes(brush, x, y, n, color, pitch=0.44, height=0.6):
    for i in range(n):
        xx = x + i * pitch
        brush.polygon([point(xx + a * pitch, y + b * height) for a, b in
                       [(0, 0), (0.53, 0), (1.06, 1), (0.53, 1)]], fill=color)


def shadow_hull(x0, y0, x1, y1, dx, dy):
    return [point(x, y) for x, y in [(x0, y0), (x1, y0), (x1 + dx, y0 + dy),
            (x1 + dx, y1 + dy), (x0 + dx, y1 + dy), (x0, y1)]]


def base_floor():
    asphalt = Image.new("RGB", tuple(round(n * RATE) for n in DIMS), "#868383")
    paint = ImageDraw.Draw(asphalt)
    for x in range(int(X0), int(X1), 4):
        for y in range(int(Y0), int(Y1), 5):
            n = RNG.randint(132, 145)
            rect(paint, x, y, 4, 5, (n + 3, n + 2, n + 1))
            rect(paint, x, y, 4, .045, "#4e5153")
            rect(paint, x, y, .045, 5, "#4e5153")
            rect(paint, x, y + .055, 4, .02, "#97989a")
            rect(paint, x + .055, y, .02, 5, "#a2a19d")
            for _ in range(2):
                px, py = x + RNG.random() * 4, y + RNG.random() * 5
                for _ in range(RNG.randint(3, 10)):
                    dx, dy = RNG.random() * .24, RNG.uniform(-.24, .24)
                    line(paint, (px, py), (px + dx, py + dy), "#666766", .025)
                    px, py = px + dx, py + dy
    return asphalt


def terminal_floor(brush):
    ivory, yellow, dark = "#eee6ce", "#f7b34b", "#393e44"
    # Through traffic, dashed centre and painted turn pockets.
    rect(brush, -24, -12.02, 48, 3.32, "#777779")
    for y in [-12.02, -8.78]:
        rect(brush, -24, y, 48, .105, ivory)
    for x in range(-23, 24, 3):
        rect(brush, x, -10.41, 1.65, .12, yellow)
    for y in [-12.8, -8.2, 8.44, 12.21]:
        rect(brush, -15.54, y, 31.08, .095, yellow)
    for x in [-17.95, -16.06, 15.96, 17.85]:
        rect(brush, x, -15, .12, 30, yellow)
    for side in [-1, 1]:
        x = 16 if side > 0 else -18
        for y in [-11.78, -2.0, 8.90]:
            for n in range(7):
                rect(brush, x, y + n * .41, 2, .205, ivory)
        for y in [-6.25, 2.98]:
            rect(brush, 7.72 if side > 0 else -15.27, y, 7.55, 3.28, dark)
        for y in [8.78, 11.63]:
            rect(brush, 2.04 if side > 0 else -14.7, y, 12.66, .22, dark)
        for y in [-7.64, 6.66]:
            stripes(brush, 8.36 if side > 0 else -14.75, y, 14, yellow)
        # Inset drainage run and drain slots.
        for y in [-6.5, 6.1]:
            x = 6.8 if side > 0 else -7.08
            rect(brush, x, y - 1.6, .28, 4.1, "#77777a")
            for j in range(36):
                rect(brush, x + .037, y - 1.56 + j * .112, .20, .04, "#303335")
        # Shipping office toe lines.
        for y in [-14, -4.5, 4.5, 14]:
            x = 20.25 if side > 0 else -23.78
            rect(brush, x, y, 3.53, .1, ivory)
        for y in [-5.1, 4.8]:
            rect(brush, 21 if side > 0 else -24, y, 3.0, .30, yellow)
    for y in [-3.88, 3.3]:
        stripes(brush, -4.48, y, 20, yellow, .44, .48)
    # Central platform access.
    for sign in [-1, 1]:
        x = 5.94 * sign
        for r in [-.8, 0, .8]:
            for k in [-1, 1]:
                line(brush, (x, r), (x + .48 * sign, r + .31 * k), ivory, .13)
        for y in [-1.69, 1.69]:
            rect(brush, 5.8 if sign > 0 else -15.8, y, 10, .09, ivory)
    for y in [-12.2, -8.36, 7.92, 12.36]:
        for x in range(-14, 14, 2):
            for direction in [-1, 1]:
                line(brush, (x, y), (x + .21, y + .12 * direction), ivory, .054)


def bake_floor():
    base = base_floor()
    markings = base.copy()
    if PLAN["name"] == "terminal":
        terminal_floor(ImageDraw.Draw(markings))
    else:
        import importlib
        module = importlib.import_module(PLAN["name"] + "_floor")
        module.draw(ImageDraw.Draw(markings), rect, line, stripes)
    # Erase little chips along the markings and add wheel scuffs.
    alpha = noise(base.size, 2, 255, 116)
    alpha = ImageChops.add(alpha, noise(base.size, 53, 255, 75), 1.8)
    base = Image.composite(markings, base, alpha)
    dirty = ImageDraw.Draw(base, "RGBA")
    for _ in range(130):
        x, y = RNG.uniform(X0 + 2, X1 - 2), RNG.uniform(Y0 + 1, Y1 - 1)
        for i in range(RNG.randrange(2, 18)):
            px, py = x + RNG.gauss(0, .38), y + RNG.gauss(0, .23)
            rect(dirty, px, py, RNG.uniform(.02, .25), RNG.uniform(.01, .11), (46, 42, 43, 36))
    for _ in range(54):
        x, y = RNG.uniform(X0, X1), RNG.uniform(Y0, Y1)
        end = x + RNG.uniform(1, 8), y + RNG.uniform(-.55, .55)
        for k in [-.68, .68]:
            line(dirty, (x, y + k), (end[0], end[1] + k), (34, 33, 37, 26), .10)
    cast = Image.new("L", base.size, 0)
    ao = Image.new("L", base.size, 255)
    shadow = ImageDraw.Draw(cast)
    contact = ImageDraw.Draw(ao)
    for name, x0, y0, bottom, x1, y1, top in PIECES:
        if top <= 0 or name.startswith("Pavement"):
            continue
        if bottom < .2:
            rect(contact, x0 - .055, y0 - .055, x1 - x0 + .11, y1 - y0 + .11, 42)
        if PLAN["name"] == "terminal" or (bottom < .2 and top < 6):
            shadow.polygon(shadow_hull(x0, y0, x1, y1, top * .56, top * .83), fill=255)
    if PLAN["name"] == "terminal":
        # Cast the bridge and cable shadows across the loading lane.
        for x in [-12.8, 11.9]:
            for d in [0, .43]:
                line(shadow, (x + d, -16), (x + d + 6, -7.1), 255, .18)
            for k in range(12):
                line(shadow, (x + k * .5, -16 + k * .74),
                     (x + .43 + k * .5, -16 + k * .74), 255, .11)
        line(shadow, (-24, -8.73), (24, -8.73), 255, .155)
        line(shadow, (-24, -8.27), (24, -8.27), 255, .08)
    base = multiply(base, noise(base.size, 1, 255, 225))
    base = multiply(base, noise(base.size, 14, 255, 232))
    base = multiply(base, noise(base.size, 71, 255, 226))
    shadowed = ImageChops.multiply(base, Image.new("RGB", base.size, (157, 179, 209)))
    base = Image.composite(shadowed, base, cast.filter(ImageFilter.GaussianBlur(1.7)))
    base = multiply(base, ao.filter(ImageFilter.GaussianBlur(9)))
    if PLAN["name"] == "factory":
        from factory_floor import daylight
        base = daylight(base, point)
    if PLAN["name"] == "roofs":
        from roofs_floor import evening
        base = evening(base, point)
    if PLAN["name"] == "mall":
        from mall_floor import reflections
        base = reflections(base, point)
    if PLAN["name"] == "lab":
        from lab_floor import lighting
        base = lighting(base, point)
    if PLAN["name"] == "range":
        from range_floor import light
        base = light(base, point)
    base.save(ROOT / "deck.png")


def overview():
    w, h = 672, 660
    scale = min((w - 48) / DIMS[0], (h - 48) / DIMS[1])
    im = Image.new("RGBA", (w, h))
    draw = ImageDraw.Draw(im)

    def xy(x, y):
        return round(w / 2 + scale * x), round(h / 2 - scale * y)

    def bounds(a, b, c, d):
        return xy(a, d), xy(c, b)

    draw.rectangle(bounds(X0, Y0, X1, Y1), "#526975", outline="#cbdedb", width=4)
    if PLAN["name"] == "roofs":
        for ya, yb in [(-7.8, -1.65), (1.65, 7.8)]:
            draw.rectangle(bounds(-9, ya, 9, yb), "#111c2a", outline="#e18b63", width=4)
    for name, x, y, z, xx, yy, zz in PIECES:
        if zz <= 0 or x >= X1 or y >= Y1 or xx <= X0 or yy <= Y0:
            continue
        if z >= 2.2:
            if "PassRoof" in name:
                for i in range(13):
                    p = x + .08 + (xx - x) * i / 13
                    draw.line([xy(p, (y + yy) / 2), xy(p + .44, (y + yy) / 2)], "#a9e3da", 3)
            continue
        color = "#7b959a" if zz <= 1.24 else "#304451" if zz < 2 else "#182731"
        stroke = "#9bb6b8" if zz > 1.0 else "#849fa1"
        draw.rectangle(bounds(x, y, xx, yy), color, outline=stroke, width=2)
    if PLAN["name"] == "mall":
        from mall_floor import levels
        levels(draw, xy)
    if PLAN["name"] == "lab":
        from lab_floor import landmarks
        landmarks(draw, xy)
    if PLAN["name"] == "range":
        from range_floor import bars
        bars(draw, xy)
    im.save(ROOT / "overview.png")


if __name__ == "__main__":
    bake_floor()
    grain = noise((192, 192), 1, 255, 239)
    grain = ImageChops.multiply(grain, noise((192, 192), 8, 255, 245))
    grain = ImageChops.multiply(grain, noise((48, 192), 3, 255, 249).resize(grain.size))
    grain.convert("RGB").save(ROOT / "wear.png")
    overview()
