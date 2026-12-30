"""After Hours. A neon arcade, split-level cinema and indoor palm garden."""
from math import cos, sin, tau, sqrt
from random import Random
from forge import Part, X, Y, W, S, UP, add, mul, shade, camera
from industrial import sides

INK = "18233c"
SHADOW = "253854"
SLATE = "465477"
STEEL = "8294b7"
MARBLE = "dad9e0"
TEAL = "18849c"
AQUA = "64f8e6"
MINT = "c1fffb"
PLUM = "543b78"
PINK = "ff6b9b"
AMBER = "ffb269"
BUTTER = "fff4c8"
GOLD = "ce9361"
ROSE = "a84968"


def letter(p, side, mid, bottom, text, size, color, out=.054):
    w = size * (6 * len(text) - 1) / 7
    p.text(side.pt(mid - w / 2, bottom, out), side.u, UP, text, size, color, True)


def ring(p, radius, z, width, height, color, bright=False, count=32):
    def point(r, n, h):
        return r * cos(n * tau / count), r * sin(n * tau / count), h

    for j in range(count):
        for r, k, a, b in [(radius, radius, z, z + height),
                           (radius, radius - width, z + height, z + height),
                           (radius - width, radius - width, z + height, z),
                           (radius - width, radius, z, z)]:
            p.face([point(r, j, a), point(r, j + 1, a),
                    point(k, j + 1, b), point(k, j, b)], color, bright)


def centre():
    p = Part("Atoll pool", "02  Atrium")
    p.cube((0, 0, .35), (4.44, 4.44, .7), SHADOW)
    p.cube((0, 0, .71), (4.28, 4.28, .065), "2493b8")
    for wall in sides((-2.22, -2.22, 0, 2.22, 2.22, .82)):
        wall.slab(p, 0, .67, 4.44, .15, MARBLE, .24, -.24)
        wall.paint(p, .01, .54, 4.42, .088, AQUA, .012, True)
        wall.paint(p, .01, .11, 4.42, .036, GOLD, .016)
        for i in range(7):
            wall.paint(p, .115 + .614 * i, .2, .53, .24, TEAL)
    rng = Random(53)
    for i in range(80):
        a = i * tau / 13
        d = rng.uniform(.72, 1.94)
        p.patch((d * cos(a), d * sin(a), .746), X, Y,
                rng.uniform(.04, .26), .025, MINT if i % 2 else AQUA, True)
    p.pipe((0, 0, .72), (0, 0, 1.03), .59, MARBLE, 12)
    p.pipe((0, 0, 1.03), (0, 0, 5.94), .36, "8c5c53", 9)
    for j in range(14):
        z = 1.07 + j * .34
        p.pipe((0, 0, z), (0, 0, z + .064), .37, "c89376", 9)
    p.finish()
    p = Part("Date palm", "02  Atrium")
    for layer in (0, 1):
        for k in range(11):
            angle = tau * (k + layer * .42) / 11.
            fwd = (cos(angle), sin(angle), 0)
            side = (-sin(angle), cos(angle), 0)
            reach = rng.uniform(2.42, 3.64) * (1 if layer == 0 else .7)
            origin = (0, 0, 5.62 + .18 * layer)
            green = rng.choice(["288984", "269079", "397977", "3ca47e"])
            for i in range(6):
                def rib(t, offset):
                    height = (1.2 + layer * .64) * sin(t * 2.84) - (1.28 - layer) * t
                    return add(add(origin, mul(fwd, reach * t)),
                               add(mul(side, offset), (0, 0, height - abs(offset) * .68)))

                a, b = i / 6, (i + 1) / 6
                for direction in (-1, 1):
                    width = (.11 + sin(a * 2.9) * .38) * direction
                    tip = .19 * direction if i < 5 else .03 * direction
                    leaf = [rib(a, 0), rib(b, 0), rib(b + .06, tip), rib(a + .1, width)]
                    p.face(leaf, green)
                    p.face(leaf[::-1], shade(green, .91))
                if i < 3:
                    p.beam(rib(a, 0), rib(b, 0), .052, "a7ac6e")
    p.finish()
    p = Part("Suspended sun rings", "02  Atrium")
    for r, height, color in [(6.68, 8.44, AQUA), (5.99, 8.97, PINK), (5.3, 9.5, BUTTER)]:
        ring(p, r, height, .29, .21, SHADOW)
        ring(p, r + .02, height - .056, .28, .092, color, True)
        for n in range(8):
            x = (r - .1) * cos(tau * n / 8)
            y = (r - .1) * sin(tau * n / 8)
            p.pipe((x, y, height), (x, y, 11), .028, INK, 4)
    p.finish()


def terrazzo(p, b, color, highlight, base=0.):
    x, y, z, xx, yy, zz = b
    p.box((x, y, z), (xx, yy, zz), color)
    for wall in sides(b):
        w, h = wall.w, wall.h
        wall.paint(p, 0, base + .01, w, .15, INK)
        wall.paint(p, 0, h - .21, w, .12, highlight, .012, True)
        wall.paint(p, 0, h - .09, w, .09, SLATE, .01)


def shopfront(p, wall, brand, theme, color):
    w, h = wall.w, wall.h
    wall.paint(p, 0, 0, w, h, SHADOW)
    wall.paint(p, .09, .12, w - .18, h - 1.06, INK, .016)
    cols = max(1, round(w / 1.52))
    pitch = (w - .22) / cols
    for j in range(cols):
        left = .11 + j * pitch
        wall.paint(p, left + .052, .26, pitch - .104, h - 1.26,
                   ["345075", "3a466c", "4c5983"][j % 3], .024)
        wall.paint(p, left + .052, h - 1.52, pitch - .104, .52, "4c6484", .032)
        if j != cols // 2 or cols == 1:
            for n in range(3):
                top = .45 + n * .64
                if top + .34 > h - 1.0:
                    continue
                wall.paint(p, left + .074, top, pitch - .148, .06, INK, .036)
                for k in range(3):
                    g = (pitch - .22) / 3.
                    item = [GOLD, ROSE, "53a2a3", STEEL, "8b6a9c"][(7*j+5*n+3*k) % 5]
                    wall.paint(p, left + .11 + k * g, top + .064, g * .82,
                               .25 + ((7*j+4*n+k) % 3) * .055, item, .036)
        else:
            wall.paint(p, left + .16, 1.08, .045, .36, STEEL, .047)
    wall.slab(p, -.008, h - .92, w + .016, .9, theme, .12)
    wall.paint(p, .04, h - .89, w - .08, .067, color, .131, True)
    if brand:
        letter(p, wall, w / 2, h - .69, brand, min(.49, (w - .34) / len(brand)), BUTTER, .14)


def sign(p, wall, x, z, w, h, color, legend=""):
    wall.slab(p, x, z, w, h, INK, .055)
    wall.paint(p, x + .055, z + .051, w - .11, h - .102, PLUM, .07)
    r = min(w * .36, h * .284)
    for i in range(12):
        y = (i - 5.5) / 6.0
        dx = r * sqrt(1 - y * y)
        wall.paint(p, x + w * .5 - dx, z + h * .64 + r * y, 2 * dx, r * .146,
                   [PINK, color, AMBER, BUTTER][i // 3], .082, True)
    for t in range(4):
        dx = w * (.12 + t * .18)
        wall.paint(p, x + dx, z + h * .32, w * .19, h * (.12 + .04 * ((t + 3) % 4)),
                   SHADOW, .097)
    if legend:
        letter(p, wall, x + w * .5, z + h * .13, legend,
               min(h * .14, w * .92 / len(legend)), BUTTER, .105)


def ticket(p, wall, brand):
    w = wall.w
    wall.paint(p, .16, .15, w - .32, .94, PLUM, .026)
    wall.paint(p, .16, 1.12, w - .32, .076, GOLD, .031)
    wall.paint(p, .16, 1.2, w - .32, .75, INK, .022)
    cols = max(2, round(w / 1.62))
    for j in range(cols):
        left = .14 + j * (w - .28) / cols
        wall.paint(p, left + .045, 1.4, .67, .39, SLATE, .028)
        wall.paint(p, left + .09, 1.50, .46, .06, AQUA, .035, True)
        wall.paint(p, left + .09, 1.61, .26, .07, STEEL, .035)
    letter(p, wall, w * .5, 2.015, brand, .38, BUTTER)


def stairs(p, name, b):
    x, y, z, xx, yy, zz = b
    p.box((x, y, z), (xx, yy, zz), SLATE)
    p.patch((x, y, zz + .004), X, Y, xx - x, yy - y, STEEL)
    idx = 0 if name.startswith("Atrium") else 3 if x < 0 else 2
    wall = sides(b)[idx]
    wall.paint(p, .057, zz - .29, wall.w - .114, .26, INK)
    wall.paint(p, .052, zz - .12, wall.w - .104, .086, AQUA, .017, True)
    for side in [.24, wall.w - .31]:
        p.patch(wall.pt(side, zz + .014), wall.u, mul(wall.n, -1), .07, .47, BUTTER, True)


def gallery(p, b):
    x, y, z, xx, yy, zz = b
    p.box((x, y, z), (xx, yy, zz), SHADOW)
    p.patch((x, y, zz + .004), X, Y, xx - x, yy - y, "9298af")
    for i in range(1, 12):
        p.patch((x + i * (xx - x) / 12, y, zz + .012), X, Y, .026, yy - y, SLATE)
    for j in range(1, 10):
        p.patch((x, y + j * (yy - y) / 10, zz + .014), X, Y, xx - x, .026, SLATE)
    for row in [10.8, 15.92]:
        p.patch((x, row, zz + .02), X, Y, xx - x, .14, PLUM)
        p.patch((x, row + .04, zz + .032), X, Y, xx - x, .074, BUTTER, True)
    for side in sides(b):
        side.paint(p, 0, .09, side.w, .1, MINT, .01, True)
    for i in range(-2, 3):
        for j in range(4):
            p.patch((i * 3.48 - 1.28, 8.91 + 3.5 * j, z - .012), X, S, 2.56, .36, BUTTER, True)


def ceiling(p):
    p.cube((0, 0, 11.12), (54, 42, .24), INK)
    for i in range(-4, 5):
        cx = i * 6.
        for j in range(-3, 4):
            cy = j * 6.
            if abs(cx) < 8 and abs(cy) < 8:
                p.patch((cx - 2.98, cy + 2.98, 10.968), X, S, 5.96, 5.96, "445883", True)
                for k in range(3):
                    a = cx - 2.84 + 1.94 * k
                    p.patch((a, cy + 2.82, 10.922), X, S, 1.81, 5.64, "5572a1", True)
                    p.patch((a, cy + 2.82, 10.908), X, S, .1, 5.64, "99adce", True)
            else:
                p.patch((cx - 2.89, cy + 2.89, 10.947), X, S, 5.78, 5.78, SLATE)
                p.patch((cx - 2.39, cy + 2.39, 10.935), X, S, 4.78, 4.78, SHADOW)
                p.cube((cx, cy, 10.83), (3.64, 1.02, .25), INK)
                p.patch((cx - 1.73, cy + .4, 10.68), X, S, 3.46, .8,
                        BUTTER if cy < 0 else MINT, True)
    for k in range(-2, 2):
        for direction in (X, Y):
            size = (.14, 18, .27) if direction == X else (18, .14, .27)
            p.cube(add(mul(direction, k * 6 + 3), (0, 0, 10.75)), size, SHADOW)
    for side in (-1, 1):
        for x in (11.8, 18.8, 25.1):
            p.cube((side * x, 0, 10.57), (.15, 42, .093), GOLD)
        for y in (-10.9, 10.9):
            p.cube((13.5 * side, y, 10.57), (27, .15, .12), TEAL)


def walls(p, name, b):
    x, y, z, xx, yy, zz = b
    p.box((x, y, z), (xx, yy, zz), SHADOW)
    index = 0 if name == "North" else 1 if name == "South" else 2 if x < 0 else 3
    wall = sides((x, y, 0, xx, yy, zz))[index]
    w = wall.w
    warm = name == "South" or name == "BackWest"
    theme, accent = (PLUM, PINK) if warm else (TEAL, AQUA)
    for i in range(int(w / 3)):
        l = i * 3
        wall.paint(p, l + .04, 4.72, 2.92, 5.61, SLATE)
        wall.paint(p, l + .18, 5.75, 2.64, 3.84, INK, .016)
        wall.paint(p, l + .27, 5.84, 2.46, 3.64, ["415789", "496596", "364a7e"][i % 3], .024)
        wall.paint(p, l + .27, 8.44, 2.46, 1.04, "5875a5", .031)
        wall.paint(p, l + 1.43, 5.82, .084, 3.68, SHADOW, .039)
    for t in (4.38, 9.89):
        wall.slab(p, 0, t, w, .46, theme, .24)
        wall.paint(p, 0, t + .095, w, .098, accent, .252, True)
    if name.startswith("Back"):
        for i in range(5):
            sign(p, wall, 2.87 + i * 8., .42, 3.12, 3.5, accent,
                 ["DAWN", "COAST", "WAVE", "PALM", "LUNA"][i])
        return
    for i in range(9):
        left = i * 6.
        wall.paint(p, left + .04, .08, 5.92, 4.28, INK, .016)
        wall.paint(p, left + .38, .11, 5.24, 3.32, SLATE, .024)
        for j in range(12):
            wall.paint(p, left + .38, .11 + j * .28, 5.24, .056, "394365", .035)
        wall.paint(p, left + .13, 3.5, 5.74, .73, theme, .024)
        wall.paint(p, left + 1.3, 3.57, 3.4, .078, accent, .041, True)
        if i % 2:
            plate = str(i+1).zfill(2)
            letter(p, wall, left + 3., 1.26, plate, .75, STEEL, .064)


def cinema(p, b):
    terrazzo(p, b, PLUM, PINK)
    wall = sides(b)[0]
    for i in range(3):
        left = .35 + 2.25 * i
        wall.paint(p, left, .03, 1.83, 2.37, INK, .021)
        for j in range(2):
            x = left + .04 + .89 * j
            wall.paint(p, x, .09, .83, 2.21, SLATE, .028)
            wall.paint(p, x + .054, .82, .71, 1.37, SHADOW, .036)
            wall.paint(p, x + .354, .91, .095, .46, GOLD, .043)
    wall.slab(p, -.11, 2.44, 7.26, 1.51, INK, .45)
    for t in [2.50, 3.79]:
        wall.paint(p, -.08, t, 7.2, .084, PINK, .467, True)
    for j in range(26):
        wall.paint(p, .04 + j * .272, 2.646, .12, .12, BUTTER, .467, True)
    letter(p, wall, 3.52, 2.889, "A / CINEMA", .681, BUTTER, .47)
    for side in sides(b)[2:]:
        sign(p, side, .27, .43, side.w - .54, 3.85, PINK, "DUSK")


def build(plan):
    centre()
    for name, *b in plan["pieces"]:
        x, y, z, xx, yy, zz = b
        if name in ("Pavement", "Fountain", "Palm"):
            continue
        category = "03  Gallery" if y > 0 else "04  Shops"
        if name in ("North", "South", "Roof") or name.startswith("Back"):
            category = "05  Shell"
        if name.startswith(("Booth", "ShopFin")):
            category = "06  Entrances"
        p = Part(name, category)
        faces = sides(b)
        if name == "Roof":
            ceiling(p)
        elif name in ("North", "South") or name.startswith("Back"):
            walls(p, name, b)
        elif name == "Gallery":
            gallery(p, b)
        elif name.startswith(("Atrium", "Balcony")):
            stairs(p, name, b)
        elif name.startswith("Glass"):
            terrazzo(p, b, "386888", AQUA)
            wall = faces[0] if name == "GlassFront" else faces[2 if x > 0 else 3]
            for i in range(round(wall.w)):
                wall.paint(p, i * wall.w / round(wall.w), .15, .052, .79, STEEL)
            if name == "GlassFront":
                for wall in faces[:2]:
                    wall.paint(p, 1.66, .18, 3.52, .69, INK, .017)
                    letter(p, wall, 3.42, .328, "A / 02", .41, BUTTER)
        elif name == "Cinema":
            cinema(p, b)
        elif name == "Cafe":
            terrazzo(p, b, TEAL, AQUA)
            ticket(p, faces[0], "COFFEE")
        elif name == "Counter":
            terrazzo(p, b, ROSE, PINK)
            ticket(p, faces[1], "TICKETS")
        elif name == "Arcade":
            terrazzo(p, b, PLUM, PINK)
            shopfront(p, faces[0], "NIGHT", PLUM, PINK)
            for i in range(2):
                sign(p, faces[1], .23 + 3 * i, .19, 2.49, 2.02, PINK, ("DUSK", "RELAY")[i])
            wall = faces[1]
            wall.slab(p, 0, 2.28, wall.w, 1.12, INK, .08)
            wall.paint(p, 0, 2.4, wall.w, .087, PINK, .095, True)
            letter(p, wall, wall.w / 2, 2.593, "B / SHOPS", .654, BUTTER, .108)
        elif name.startswith("ShopTop"):
            terrazzo(p, b, PLUM, PINK)
            for i in range(5):
                p.patch((x + .42 + i * 2.9, y + 4.88, z - .05), X, S, 2.16, .43, BUTTER, True)
        elif name.startswith(("Books", "Stock", "Toys", "Front")):
            terrazzo(p, b, SLATE, BUTTER)
            names = (("GROOVE", "HI-FI") if name.startswith("Books") else ("WAVE", "SURF"))
            if name.startswith(("Toys", "Front")):
                names = ("02", "01")
            for i in (0, 1):
                shopfront(p, faces[i], names[int(x < 0)], PLUM if x < 0 else ROSE, PINK)
        elif name.startswith("Kitchen"):
            terrazzo(p, b, TEAL, AQUA)
            shopfront(p, faces[0], "NOODLES" if x < 0 else "GELATO", TEAL, AQUA)
            sign(p, faces[2 if x < 0 else 3], .32, .55, 2.98, 3.2, AQUA, "OPEN")
        elif name.startswith("Booth"):
            terrazzo(p, b, PLUM if x < 0 else TEAL, PINK if x < 0 else AQUA)
            outer = faces[2 if x > 0 else 3]
            letter(p, outer, 2.5, 1.25, ("1" if x < 0 else "2") + "-" + name[5], .91, BUTTER)
            wall = faces[3 if x > 0 else 2]
            wall.paint(p, .15, .26, 4.7, 2.88, SHADOW)
            for i in range(3):
                wall.paint(p, .26 + 1.53 * i, .35, 1.42, 2.68, "3d5180", .025)
                wall.paint(p, .26 + 1.53 * i, 2.42, 1.42, .61, "49699b", .039)
                wall.paint(p, .26 + 1.53 * i, .88, 1.42, .096, STEEL, .042)
        elif name.startswith("ShopFin"):
            terrazzo(p, b, SLATE, BUTTER)
        elif name.startswith("Info"):
            terrazzo(p, b, TEAL, AQUA)
            for face in faces[:2]:
                ticket(p, face, "C / INFO")
            for face in faces[2:]:
                sign(p, face, 1.08, .27, 1.72, 2.04, AQUA, "MAP")
        elif name.startswith("Pillar"):
            terrazzo(p, b, STEEL, AQUA)
            for wall in faces:
                wall.paint(p, .13, 3.06, .46, 5.49, SHADOW)
                wall.paint(p, .2, 3.1, .07, 5.38, AQUA, .014, True)
        elif name.startswith(("Table", "Bench", "Lounge")):
            terrazzo(p, b, SHADOW, AMBER)
            tint = GOLD if name.startswith("Table") else "b76b70"
            p.patch((x, y, zz + .012), X, Y, xx - x, yy - y, tint)
            for v in range(1, 9):
                p.patch((x, y + (yy - y) * v / 9, zz + .022), X, Y, xx - x, .042, INK)
        else:
            raise ValueError("unmodelled collider " + name)
        p.finish()
    camera("01  Palm atrium", (-11.34, -2.64, 1.63), (1.37, 2.52, 3.64), True)
    camera("02  Cinema", (-3.78, 8.19, 4.61), (.66, 18.44, 5.58))
    camera("03  Balcony", (5.56, 9.93, 4.64), (-1.6, -3.60, 3.71))
