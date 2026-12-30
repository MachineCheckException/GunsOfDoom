"""Sector H. Modular ceramic barriers, suspended microscope and test tanks."""
from math import sin, cos, tau
from forge import Part, X, Y, W, S, UP, shade, camera
from industrial import sides

INK = "152733"
CARBON = "253d48"
SLATE = "465e69"
STEEL = "829ba7"
BONE = "cfdddb"
WHITE = "edf3e6"
AQUA = "85ffee"
MINT = "c9fffa"
TEAL = "117c85"
JADE = "30988f"
ORANGE = "ff8837"
RED = "c44c30"
GOLD = "ffc961"
GLASS = "135364"


def label(p, face, text, h, size, color, depth=.08, centre=None):
    if centre is None:
        centre = face.w * .5
    start = centre - size * (6 * len(text) - 1) / 14
    p.text(face.pt(start, h, depth), face.u, UP, text, size, color, True)


def shell(p, b, color, accent, trim=.21):
    p.box(b[:3], b[3:], color)
    for face in sides(b):
        w, h = face.w, face.h
        face.paint(p, 0, 0, w, trim, CARBON)
        face.paint(p, 0, trim, w, .054, accent, .014, True)
        face.paint(p, 0, h - trim, w, trim, SLATE)
        for marker in (.048, w - .096):
            face.paint(p, marker, trim, .048, h - 2*trim, shade(color, .76), .018)


def grille(p, face, left, bottom, w, h, n, glow=False):
    face.paint(p, left, bottom, w, h, INK, .032)
    for i in range(n):
        face.paint(p, left + .06, bottom + (i + .29) * h / n, w - .12, h * .48 / n,
                   JADE if glow else SLATE, .041, glow)


def lightbox(p, wall, left, bottom, width, height, color):
    wall.slab(p, left, bottom, width, height, INK, .047)
    wall.paint(p, left + .044, bottom + .044, width - .088, height - .088, color, .058, True)


def gate(p, wall, centre, text, accent):
    w = 5.79
    x = centre - w / 2
    wall.slab(p, x - .24, 0, w + .48, 5.3, INK, .072)
    for k in range(2):
        a = x + w * k / 2 + .046
        wall.paint(p, a, .033, w / 2 - .09, 4.26, SLATE, .093)
        wall.paint(p, a + .15, .31, w / 2 - .39, 3.68, CARBON, .108)
        wall.paint(p, a + .15, 2.58, w / 2 - .39, .87, GLASS, .119)
        strip = a + .15 if k == 0 else a + w / 2 - .43
        wall.paint(p, strip, .31, .224, 3.68, accent, .134, True)
        g = x - .16 if k == 0 else x + w
        wall.paint(p, g, .03, .15, 4.27, accent, .142, True)
        wall.paint(p, g - .06, 1.03, .27, .61, SLATE, .153)
        wall.paint(p, g - .04, 1.25, .23, .30, INK, .167)
        wall.paint(p, g - .02, 1.38, .19, .092, GOLD, .181, True)
    wall.slab(p, x - .24, 4.31, w + .48, .99, CARBON, .29)
    wall.paint(p, x - .22, 4.32, w + .44, .083, accent, .304, True)
    label(p, wall, text, 4.535, .563, WHITE, .31, centre)


def perimeter(p, name, b):
    p.box(b[:3], b[3:], STEEL)
    idx = {"North": 0, "South": 1, "East": 3, "West": 2}[name]
    x, y, z, xx, yy, zz = b
    wall = sides((x, y, 0, xx, yy, zz))[idx]
    count = round(wall.w / 4)
    for j in range(count):
        pitch = wall.w / count
        a = j * pitch
        wall.paint(p, a + .053, 0, pitch - .106, 4.91, BONE)
        wall.paint(p, a + .083, .58, pitch - .166, .76, TEAL, .017)
        wall.paint(p, a + .083, 1.29, pitch - .166, .071, WHITE, .026)
        wall.paint(p, a + .15, 5.23, pitch - .3, 1.92, INK)
        wall.paint(p, a + .33, 5.36, pitch - .66, 1.66, CARBON, .019)
        for offset in (.35, pitch - .69):
            wall.paint(p, a + offset, 5.41, .34, 1.56, SLATE, .026)
        wall.paint(p, a + .48, 5.62, pitch - .96, .13, JADE, .035)
    wall.slab(p, 0, 0, wall.w, .27, CARBON, .046)
    wall.slab(p, 0, 4.57, wall.w, .45, CARBON, .066)
    if name == "North":
        gate(p, wall, wall.w * .5, "GATE 02", AQUA)
    if name == "South":
        gate(p, wall, wall.w * .5, "GATE 04", AQUA)
        gate(p, wall, wall.w * .5 - 11.9, "LIFT / OUT", ORANGE)
    if idx >= 2:
        for i in range(3):
            gate(p, wall, wall.w * .5 + (i - 1) * 15, "H-01" if x < 0 else "H-03", AQUA)


def roof(p):
    p.cube((0, 0, 7.72), (60, 48, .24), INK)
    for i in range(-7, 8):
        x = i * 4
        p.cube((x + 1.92, 0, 7.43), (.16, 48, .32), SLATE)
        for j in range(-6, 6):
            y = j * 4 + 2
            p.patch((x - 1.82, y + 1.88, 7.55), X, S, 3.64, 3.76, CARBON)
            if (8 < abs(x) < 18 and 8 < abs(y) < 17) or (abs(x) < 4 and abs(y) < 4):
                continue
            p.patch((x - 1.67, y + .47, 7.49), X, S, 3.34, .94, INK)
            for k in (-.18, .18):
                p.patch((x - 1.54, y + k + .129, 7.455), X, S, 3.08, .258, MINT, True)
    for j in range(-5, 6):
        p.cube((0, j * 4, 7.29), (60, .12, .29), CARBON)
    for x in (-19.4, -7.89, 7.89, 19.4):
        for d, r, color in [(0, .22, STEEL), (.46, .134, TEAL), (-.46, .128, GOLD)]:
            p.pipe((x + d, -24, 6.75), (x + d, 24, 6.75), r, color, 8)
        for j in range(-3, 4):
            p.cube((x, j * 7.2, 6.54), (1.41, .19, .13), SLATE)
            for k in (-.65, .65):
                p.cube((x + k, j * 7.2, 7.04), (.1, .13, .93), SLATE)


def scanner():
    p = Part("Confocal scanner", "02  Control")
    for z, h, r, c in [(6.85, .75, 1.86, SLATE), (6.46, .39, 1.13, STEEL),
                       (6.37, .1, 1.36, AQUA), (5.81, .56, 1.24, CARBON),
                       (5.64, .18, 1.61, BONE), (5.49, .15, 1.48, INK),
                       (5.42, .075, 1.28, AQUA), (5.22, .21, 1.12, GLASS),
                       (5.15, .08, .83, MINT)]:
        p.pipe((0, 0, z), (0, 0, z + h), r, c, 16)
    for n in range(8):
        t = tau * n / 8
        u, v = cos(t), sin(t)
        p.beam((.96*u, .96*v, 6.31), (3.45*u, 3.45*v, 6.31), .28, BONE)
        p.pipe((3.42*u, 3.42*v, 6.31), (3.42*u, 3.42*v, 7.6), .076, STEEL)
        for dx, z, h, r, color in [(3.14, 5.86, .5, .27, SLATE), (3.14, 5.66, .21, .22, GOLD),
                                     (3.14, 5.56, .11, .26, INK), (3.14, 5.51, .06, .18, AQUA)]:
            p.pipe((dx*u, dx*v, z), (dx*u, dx*v, z+h), r, color, 6)
    p.finish()


def specimen(p, b):
    x, y, z, xx, yy, zz = b
    c = ((x + xx) * .5, (y + yy) * .5)
    # The opaque backlit culture cell fills the solid gameplay silhouette.
    shell(p, b, TEAL, AQUA)
    for wall in sides(b):
        w = wall.w
        wall.paint(p, .074, .32, w - .148, 2.93, INK, .026)
        wall.paint(p, .114, .47, w - .228, 2.60, GLASS, .042)
        wall.paint(p, .114, .47, w - .228, .24, "167782", .048)
        wall.paint(p, .114, 2.82, w - .228, .25, "196f7c", .048)
        for v in (.146, w - .218):
            wall.paint(p, v, .54, .072, 2.45, AQUA, .065, True)
        for i in range(14):
            z = .72 + i * .148
            t = i * tau / 11.
            dx = .37 * sin(t)
            if i % 2:
                wall.paint(p, w * .5 - abs(dx), z + .052, abs(dx)*2, .029, JADE, .07, True)
            for d, c2 in [(1, AQUA), (-1, GOLD)]:
                wall.paint(p, w * .5 + dx*d - .048, z, .096, .126, c2, .076, True)
        wall.paint(p, .086, 3.06, w - .172, .075, AQUA, .084, True)
    for dx in [-.73, .73]:
        p.pipe((c[0]+dx, c[1], 3.6), (c[0]+dx, c[1], 7.6), .12, CARBON, 8)
        for h in (3.61, 6.82):
            p.pipe((c[0]+dx, c[1], h), (c[0]+dx, c[1], h + .21), .19, STEEL, 8)


def monitor(p, face, left, bottom, w, h):
    face.paint(p, left, bottom, w, h, INK, .034)
    face.paint(p, left + .052, bottom + .062, w - .104, h - .124, GLASS, .041)
    for k in range(10):
        bar = h * (.09 + .043 * ((k * 7 + 4) % 11))
        face.paint(p, left + w * (.12 + k * .08), bottom + h * .18, w * .049, bar,
                   AQUA if k < 7 else GOLD, .051, True)
    face.paint(p, left + w * .1, bottom + h * .79, w * .66, h * .049, MINT, .054, True)


def console(p, b):
    shell(p, b, SLATE, AQUA)
    for w in sides(b)[:2]:
        for i in range(2):
            monitor(p, w, .144 + i * 1.59, .87, 1.54, .96)
        grille(p, w, .26, .32, 2.92, .4, 4)
    for w in sides(b)[2:]:
        w.paint(p, .1, .38, 1.18, 1.28, CARBON, .028)
        label(p, w, "C", .69, .74, AQUA)


def cabinet(p, b):
    shell(p, b, STEEL, GOLD, .13)
    for w in sides(b):
        w.paint(p, .21, .22, .92, .73, SLATE, .026)
        w.paint(p, .254, .26, .83, .64, BONE, .043)
        w.paint(p, .42, .64, .50, .11, CARBON, .058)
        for x in (.12, 1.15):
            w.paint(p, x, .22, .07, .73, CARBON, .039)
    x, y, z, xx, yy, zz = b
    p.patch((x + .09, y + .09, zz + .009), X, Y, 1.16, 1.16, CARBON)
    for a in range(5):
        p.patch((x + .16, y + .159 + a * .214, zz + .018), X, Y, 1.02, .135, SLATE)


def pump(p, b, name):
    shell(p, b, BONE, GOLD)
    faces = sides(b)
    if name == "PumpNorth":
        inner, outer, code, sign = 0, 1, "02", "A"
    elif name == "PumpSouth":
        inner, outer, code, sign = 1, 0, "04", "B"
    elif name == "PumpWest":
        inner, outer, code, sign = 2, 3, "01", "W"
    else:
        inner, outer, code, sign = 3, 2, "03", "E"
    for idx, wall in enumerate(faces):
        if idx not in (inner, outer):
            grille(p, wall, .16, 1.18, wall.w - .32, 2.71, 11)
            lightbox(p, wall, .21, .53, wall.w - .42, .37, GOLD)
            continue
        wall.paint(p, .16, .55, 7.76, 3.66, CARBON, .023)
        wall.paint(p, 2.38, .68, 3.32, 3.34, TEAL, .039)
        wall.paint(p, 2.38, .68, 3.32, .19, AQUA, .052, True)
        label(p, wall, sign if idx == inner else code, 1.23, 2.12 if idx == inner else 1.63,
              WHITE, .069)
        for dx in (.29, 5.86):
            grille(p, wall, dx, .68, 1.95, 1.74, 7)
            monitor(p, wall, dx, 2.5, 1.95, 1.39)
        for dx in (.162, 7.74):
            lightbox(p, wall, dx, .66, .18, 3.26, AQUA)
    cx, cy = (b[0]+b[3]) / 2, (b[1]+b[4]) / 2
    for i in (-1, 1):
        a = (2.65 * i, 0) if inner < 2 else (0, 2.65 * i)
        x, y = cx + a[0], cy + a[1]
        p.pipe((x, y, 4.6), (x, y, 7.6), .39, CARBON, 8)
        for h in (4.72, 5.06, 6.56):
            p.pipe((x, y, h), (x, y, h+.16), .46, STEEL, 8)


def airlock(p, b, name):
    shell(p, b, BONE, AQUA)
    for idx, wall in enumerate(sides(b)):
        if idx < 2:
            grille(p, wall, .13, 1.02, .94, 2.92, 12)
            continue
        wall.paint(p, .18, .39, 5.74, 3.91, CARBON, .024)
        wall.paint(p, .25, 1.7, 5.6, 2.29, TEAL, .032)
        label(p, wall, "01" if "West" in name else "03", 2.11, 1.59, WHITE)
        for i in range(3):
            grille(p, wall, .35 + 1.82 * i, .6, 1.71, .86, 4)
        lightbox(p, wall, .33, 4.12, 5.44, .23, AQUA)


def rack(p, b, medicine):
    accent = AQUA if medicine else ORANGE
    shell(p, b, CARBON, accent)
    face = sides(b)[0 if medicine else 1]
    for i in range(5):
        a = .16 + 1.06 * i
        face.paint(p, a, .32, .99, 1.75, INK, .032)
        face.paint(p, a+.051, .41, .89, 1.55, TEAL if medicine else SLATE, .043)
        face.paint(p, a+.14, .54, .71, .128, GOLD, .053, True)
        if medicine:
            face.paint(p, a+.36, 1.02, .27, .73, WHITE, .058)
            face.paint(p, a+.13, 1.25, .73, .27, WHITE, .058)
        else:
            for j in range(3):
                left = a + .134 + j * .263
                face.paint(p, left, .99, .195, .81, ORANGE, .056)
                face.paint(p, left, 1.05, .195, .43, GOLD, .068, True)


def chamber(p, name, b):
    supply = "North" in name
    color = AQUA if supply else ORANGE
    theme = TEAL if supply else RED
    if name.startswith("Rack"):
        rack(p, b, supply)
        return
    if name.startswith("Canopy"):
        p.box(b[:3], b[3:], SLATE)
        for i in range(2):
            for j in range(3):
                x = b[0] + .98 + i * 4.4
                y = b[1] + 1.62 + j * 2.69
                p.patch((x, y, b[2]-.01), X, S, 3.17, .51, MINT, True)
        for wall in sides(b):
            wall.paint(p, .09, .09, wall.w-.18, .12, color, .016, True)
        return
    shell(p, b, BONE, color)
    faces = sides(b)
    if name.startswith("Isolation"):
        face = faces[0 if supply else 1]
        face.paint(p, .58, 2.74, face.w - 1.16, 2.05, theme, .03)
        label(p, face, "SUPPLY" if supply else "CULTURE", 3.08, 1.22, WHITE)
        back = faces[1 if supply else 0]
        for j in range(3):
            grille(p, back, .48 + j * 2.84, 1.01, 2.64, 3.8, 15)
    elif name.startswith("Door"):
        face = faces[0 if supply else 1]
        face.paint(p, .112, 2.04, face.w - .224, 2.02, theme, .026)
        if supply:
            face.paint(p, face.w * .5 - .21, 2.35, .42, 1.36, WHITE, .035)
            face.paint(p, face.w * .5 - .68, 2.82, 1.36, .42, WHITE, .035)
        else:
            label(p, face, "H", 2.44, 1.23, WHITE)
        grille(p, face, .16, .64, face.w - .32, 1.09, 6)
        for j in (2, 3):
            lightbox(p, faces[j], .24, .38, .32, 4.94, color)
    else:
        for j in (2, 3):
            face = faces[j]
            face.paint(p, .08, .68, face.w - .16, 3.94, theme, .026)
            grille(p, face, .24, 1.12, face.w - .48, 2.81, 10)
            lightbox(p, face, .24, 4.26, face.w - .48, .24, color)


def build(plan):
    scanner()
    for name, *b in plan["pieces"]:
        if name == "Pavement":
            continue
        if name in ("North", "South", "West", "East", "Roof"):
            group = "05  Shell"
        elif name.startswith(("Boiler", "Cabinet", "Console")):
            group = "02  Control"
        elif name.startswith(("Pump", "Airlock", "Baffle")):
            group = "03  Gates"
        else:
            group = "04  Chambers"
        p = Part(name, group)
        if name == "Roof":
            roof(p)
        elif name in ("North", "South", "West", "East"):
            perimeter(p, name, b)
        elif name.startswith("Boiler"):
            specimen(p, b)
        elif name.startswith("Console"):
            console(p, b)
        elif name.startswith("Cabinet"):
            cabinet(p, b)
        elif name.startswith("Pump"):
            pump(p, b, name)
        elif name.startswith("Airlock"):
            airlock(p, b, name)
        elif name.startswith("Baffle"):
            shell(p, b, SLATE, AQUA)
        elif name.startswith(("Isolation", "Rack", "Canopy", "Door", "Frame")):
            chamber(p, name, b)
        else:
            raise ValueError("unmodelled collider " + name)
        p.finish()
    camera("01  Sector H", (-6.42, -5.94, 1.6), (3.43, 2.02, 2.98), True)
    camera("02  First Aid", (-12.78, 6.31, 1.6), (-13.1, 14.78, 2.11))
    camera("03  Evacuation", (6.35, -18.83, 1.62), (12.1, -22.42, 2.01))
