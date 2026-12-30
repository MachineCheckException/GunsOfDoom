"""Rooftop midnight relay, radio arrays, AC units and office towers."""
from random import Random
from math import cos, sin, tau
from forge import Part, camera, X, Y, S, W, UP, shade
from industrial import sides, warehouse_panel

RNG = Random(5340)
SILVER = '92adbf'
BLUE = '475c77'
COOL = '325672'
DARK = '222b45'
BLACK = '171e30'
AMBER = 'ffb967'
CORAL = 'ee614b'
LIME = '8de6da'
ICE = 'd4e5e9'
VIOLET = '63618d'


def window_row(p, side, height, count, h, tone):
    pitch = side.w / count
    for i in range(count):
        color = RNG.choice(['e49d6e', 'e4b991', 'ffe3ad', '85a4ba']) if RNG.random() < .16 else tone
        side.paint(p, .13 + pitch * i, height, pitch - .26, h, color, .034, True)


def city():
    # Build only the inward-facing façades of distant buildings.
    p = Part("Distant skyline", "02  Night district")
    for row in range(2):
        for i in range(30):
            angle = i * tau / 30 + .18 * row + RNG.uniform(-.041, .041)
            r = 51 + row * 28
            x, y = r * cos(angle) * 1.15, r * sin(angle)
            w, d = RNG.uniform(6, 12), RNG.uniform(7, 11)
            h = RNG.uniform(7, 25) + row * RNG.uniform(6, 22)
            color = RNG.choice(['334660', '4b5977', '554969', '30445f', '4a5374'])
            b = x - w / 2, y - d / 2, -15, x + w / 2, y + d / 2, h
            p.box(b[:3], b[3:], color)
            p.box((x - w * .27, y - d * .26, h), (x + w * .27, y + d * .26, h + 1.73), shade(color, .75))
            if i % 4 == 1:
                p.pipe((x, y, h), (x, y, h + 5.38), .12, BLUE, 6)
                p.cube((x, y, h + 5.42), (.28, .28, .55), CORAL)
            if row:
                continue
            for index in [0 if y >= 0 else 1, 2 if x < 0 else 3]:
                f = sides(b)[index]
                for floor in range(6, int((h + 14) / 2.8)):
                    if floor % 3 == 0:
                        f.paint(p, 0, floor * 2.8 + .08, f.w, .16, SILVER, .024)
                    window_row(p, f, floor * 2.8 + .42, 5, 1.42, shade(color, .73))
                f.paint(p, .03, h + 14.5, f.w - .06, .17, CORAL if i % 3 == 0 else LIME, .036, True)
    p.finish()


def antenna(x, y, scale):
    p = Part("Radio mast %d" % x, "02  Night district")
    for a in range(3):
        q = tau * a / 3
        r = tau * (a + 1) / 3
        for k in range(6):
            def corner(rad, j):
                width = (1.83 - .20 * j) * scale
                return x + cos(rad) * width, y + sin(rad) * width, j * 3.91 * scale
            color = 'd94c53' if k % 2 == 0 else 'dfd9cf'
            p.beam(corner(q, k), corner(q, k + 1), .14, color)
            p.beam(corner(q, k), corner(r, k + 1), .12, color)
            p.beam(corner(q, k), corner(r, k), .127, color)
        p.beam(corner(q, 6), corner(r, 6), .139, CORAL)
        p.beam(corner(q, 0), (x + cos(q) * 11, y + sin(q) * 11, 0), .055, DARK)
    z = 23.46 * scale
    p.pipe((x, y, z - 5), (x, y, z + 4), .135, SILVER)
    for k in [-1, 1]:
        p.cube((x + k * .37, y, z + .63), (.28, .48, 2.73), ICE)
        p.beam((x + k * .5, y, z + .5), (x + 10 * k, y + 9 * k, 0), .035, DARK)
    p.cube((x, y, z + 4.12), (.33, .33, .34), 'ff695b')
    p.finish()


def foundations(plan):
    p = Part("Drop shafts", "03  Courtyards")
    for name, *b in plan['pieces']:
        if not name.startswith("Pavement"):
            continue
        x, y, z, xx, yy, zz = b
        p.box((x, y, z), (xx, yy, zz - .013), DARK)
        if name == 'PavementBridge':
            for j in [-1, 1]:
                p.cube((0, 1.58 * j, -.21), (18, .16, .36), CORAL)
                p.cube((0, 1.63 * j, -.055), (18, .105, .11), 'ff9347')
            continue
        for f in sides(b):
            if f.w >= 18 and name in ['PavementWest', 'PavementEast']:
                if (f.n == W) != (name == 'PavementEast') or f.n in [S, Y]:
                    continue
            for level in range(5):
                h = .46 + level * 3
                window_row(p, f, h, int(f.w / 2), 1.79, '263957')
                f.paint(p, 0, h + 2.06, f.w, .26, '475876', .064)
            f.paint(p, 0, f.h - .36, f.w, .23, CORAL, .075, True)
    for sign in (-1, 1):
        p.cube((0, 4.72 * sign, -14.46), (18, 6.16, 1.0), BLACK)
        for k in [-1, 1]:
            p.cube((k * 7.4, sign * 4.37, -13.1), (2.31, 2.21, 1.8), BLUE)
        p.cube((0, sign * 7.52, -5.8), (17.91, .21, .22), VIOLET)
        p.cube((0, sign * 7.52, -8.97), (17.91, .27, .25), COOL)
    p.finish()


def border(name, b):
    p = Part(name, "04  Perimeter")
    x, y, z, xx, yy, zz = b
    p.box(b[:3], b[3:], BLUE)
    f = sides(b)[{'North': 0, 'South': 1, 'BackEast': 3, 'BackWest': 2}[name]]
    warehouse_panel(p, f, '445773', 3.2)
    for i in range(int(f.w / 2.26)):
        a = i * 2.26
        f.paint(p, a + .09, 2.09, 2.01, 2.68, '26304a', .023)
        f.paint(p, a + .09, 2.34, 2.01, 1.96, '35405e', .027)
        f.paint(p, a + .09, 3.56, 2.01, .79, '474e74', .038)
        f.paint(p, a + .09, 2.13, 2.01, .047, LIME if i % 6 == 1 else '94658a', .038, True)
        f.paint(p, a + .09, 4.54, 2.01, .13, '67769b', .04)
    f.slab(p, 0, 1.83, f.w, .19, DARK, .091)
    f.slab(p, 0, 4.8, f.w, .15, DARK, .091)
    f.paint(p, .11, 1.53, f.w - .22, .1, AMBER, .026)
    p.finish()


def access(name, b):
    p = Part(name, "05  Lift cores")
    x, y, z, xx, yy, zz = b
    p.box(b[:3], b[3:], COOL)
    tint = '305f80' if 'West' in name else '764d75'
    for f in sides(b):
        warehouse_panel(p, f, tint)
        if f.w > 3:
            f.paint(p, .41, 0, 2.3, 2.8, BLACK, .052)
            for i in range(2):
                f.paint(p, .46 + i * 1.11, 0, 1.04, 2.69, '5d7290', .059)
                f.paint(p, .56 + i * 1.11, 0, .068, 2.69, SILVER, .066)
            f.paint(p, .82, 2.9, 1.53, .15, LIME, .062, True)
            f.label(p, 3.02, 1.3, "24", .89, ICE, .055)
            f.label(p, 3.02, 1.0, "LIFT", .203, ICE, .055)
        else:
            f.paint(p, .1, .61, f.w - .2, .14, LIME, .025)
            if f.w > 1:
                for k in range(9):
                    f.paint(p, .31, 1.15 + k * .13, f.w - .62, .076, DARK, .029)
                f.paint(p, .24, 2.97, f.w - .48, .121, 'd4f5ff', .025, True)
    if not name.startswith("Fin"):
        p.cube(((x + xx) / 2, (y + yy) / 2, zz + .32), (1.69, 3.44, .64), BLUE)
    p.finish()


def conditioner(name, b):
    p = Part(name, "06  Cooling plant")
    x, y, z, xx, yy, zz = b
    p.box(b[:3], b[3:], '7d90ac')
    for f in sides(b):
        f.paint(p, .0, .0, f.w, .27, DARK)
        f.paint(p, .24, .52, f.w - .48, 1.29, BLACK, .024)
        for k in range(8):
            f.paint(p, .26, .63 + k * .149, f.w - .52, .058, SILVER, .034)
        f.paint(p, .25, 1.96, .51, .12, AMBER, .028, True)
        f.paint(p, .84, 1.96, .16, .12, LIME, .028, True)
        if f.w > 3:
            f.slab(p, f.w * .49, .49, .076, 1.31, BLUE, .044)
    for i in [-1, 1]:
        cx = (x + xx) * .5 + i * 1.14
        cy = (y + yy) / 2
        p.pipe((cx, cy, zz), (cx, cy, zz + .091), .94, BLACK, 16)
        for k in range(8):
            a = tau * k / 8
            p.beam((cx, cy, zz + .11), (cx + cos(a) * .87, cy + sin(a) * .87, zz + .11), .081, SILVER)
        p.pipe((cx, cy, zz + .1), (cx, cy, zz + .19), .28, BLUE)
    p.finish()


def service(name, b):
    p = Part(name, "07  Technical floor")
    x, y, z, xx, yy, zz = b
    p.box(b[:3], b[3:], DARK)
    if name == "ServiceRoof":
        for i in range(-16, 17, 4):
            p.cube((i, -11.54, 3.62), (.19, 6.7, .27), COOL)
            p.patch((i + .4, -10.6, 3.69), X, S, 2.9, .18, 'd7f4ff', True)
        for k in range(3):
            y1 = -8.87 - .28 * k
            p.pipe((x, y1, 3.26), (xx, y1, 3.26), .118, [SILVER, CORAL, COOL][k])
    else:
        for i, f in enumerate(sides(b)):
            warehouse_panel(p, f, BLUE, 1.5)
            if f.w < .6:
                continue
            f.paint(p, .04, 1.35, f.w - .08, .68, '2b4453', .021)
            f.paint(p, .04, 1.24, f.w - .08, .078, LIME, .027, True)
            if name == "Rack" and i == 1:
                # The south wall of the technical level is visible from inside.
                f.paint(p, 1.32, .47, 4.32, 2.82, BLACK, .035)
                f.label(p, 2.73, .78, "B", 2.21, LIME, .043)
            elif name == "ServiceWall" and i < 2:
                for k in range(4):
                    f.label(p, 2.05 + k * 8.53, 1.46, "24 / SERVICE", .44, ICE, .04)
            elif name != 'ServiceWall':
                f.paint(p, .19, .62, f.w - .38, .21, CORAL, .042)
                for k in range(5):
                    f.paint(p, .22, 1.49 + k * .26, f.w - .44, .087, BLACK, .048)
    p.finish()


def edge_details(name, b):
    p = Part(name, "08  Helipad")
    x, y, z, xx, yy, zz = b
    p.box(b[:3], b[3:], BLUE)
    if name.startswith('Step'):
        p.patch((x + .06, y, zz + .012), X, Y, .14, yy - y, AMBER, True)
        p.patch((xx - .20, y, zz + .012), X, Y, .14, yy - y, AMBER, True)
    else:
        for f in sides(b):
            f.paint(p, 0, .08, f.w, .24, DARK)
            f.paint(p, 0, f.h - .31, f.w, .21, CORAL, .022, True)
            if f.n == S and name.startswith("Beacon"):
                f.label(p, 1.53, .42, "A", 1.45, ICE, .036)
            elif f.n == S and name.startswith("Box"):
                f.label(p, .24, .33, "01" if 'West' in name else "02", .51, ICE, .036)
            elif f.w > 1:
                f.paint(p, .06, .43, f.w - .12, .09, DARK, .033)
                f.paint(p, .06, .63, f.w - .12, .09, DARK, .033)
    p.finish()


def build(plan):
    city()
    antenna(-19, 19.5, .76)
    antenna(22, -20.6, 1.03)
    foundations(plan)
    for name, *b in plan['pieces']:
        if name.startswith('Pavement'):
            continue
        if name.startswith(('North', 'South', 'Back')):
            border(name, b)
        elif name.startswith(('Lift', 'Fin', 'Hatch')):
            access(name, b)
        elif name.startswith('AC'):
            conditioner(name, b)
        elif name.startswith(('Service', 'Rack', 'Duct', 'Cabinet')):
            service(name, b)
        else:
            edge_details(name, b)
    camera("01  Rooftop", (-13.3, -1.7, 1.6), (0, 4.2, 1.4), True)
    camera("02  Courtyard", (-2.4, .41, 1.6), (3.2, 6.3, -2.2))
    camera("03  Helipad", (13.7, 10.1, 1.6), (0, 10.54, 2.6))
    camera("04  Service", (14.84, -12.64, 1.6), (1.9, -10.3, 1.31))
