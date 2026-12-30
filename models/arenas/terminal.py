"""Original port arena, Breakwater Freight / quay 07."""
from forge import Part, camera, X, Y, S, W, UP, shade
from industrial import (NIGHT, STEEL, ZINC, CREAM, AMBER, GLASS, RED, TEAL,
                        sides, warehouse_panel, glazing, stack, hatch, floodlight)

PORT = '176c81'
RED_OXIDE = 'cf5c37'
CONCRETE = 'aaa69b'
SHELL = 'd3c8b3'
CRANE = 'ed8c31'


def terminal_walls(name, bounds):
    p = Part(name, "02  Dock perimeter")
    x, y, z, xx, yy, zz = bounds
    p.box((x, y, z), (xx, yy, zz), CONCRETE)
    index = {'Quay': 1, 'Transit': 0, 'BackWest': 2, 'BackEast': 3}[name]
    face = sides(bounds)[index]
    warehouse_panel(p, face, '718496' if name == 'Transit' else SHELL)
    if name.startswith('Back'):
        face.paint(p, 0, 1.53, face.w, .88, PORT if 'West' in name else RED_OXIDE, .022)
        for k, code in enumerate(['01', '02', '03']):
            hatch(p, face, 3.6 + k * 9.65, .35, 3.6, 3.46, '526674', code)
        for x in [9.6, 19.9]:
            face.slab(p, x, .2, .18, 4.12, NIGHT, .09)
            face.paint(p, x - .26, 3.5, .76, .23, AMBER, .105)
    else:
        face.paint(p, 0, 1.4, face.w, .55, PORT, .022)
        for k in range(13):
            a = .48 + 3.9 * k
            face.slab(p, a, .31, .19, face.h - .16, NIGHT, .086)
            face.paint(p, a + .2, 1.4, .195, .55, AMBER, .026)
        for a in [1.32, 17.1, 25.02, 40.3]:
            face.label(p, a, 2.71, "QUAY 07", .44, STEEL, .044)
        if name == 'Quay':
            for dx in [-22.3, -9.5, 0, 9.5, 22.3]:
                p.cube((dx, -15.08, 4.8), (.1, .085, 1.26), STEEL)
            for h in [4.67, 5.34]:
                p.cube((0, -15.08, h), (44.62, .096, .095), STEEL)
    p.finish()


def checkpoint(name, bounds):
    p = Part(name, "03  Dispatch bays")
    x, y, z, xx, yy, zz = bounds
    color = PORT if 'West' in name else RED_OXIDE
    p.box((x, y, z), (xx, yy, zz), STEEL)
    for i, face in enumerate(sides(bounds)):
        if face.w < 1:
            face.paint(p, .04, .1, face.w - .08, face.h - .24, color)
            face.paint(p, .04, .56, face.w - .08, .42, AMBER, .012)
            face.slab(p, .08, 2.68, face.w - .16, .3, NIGHT, .046)
            face.paint(p, .12, 2.77, face.w - .24, .12, 'fff3af', .06, True)
            continue
        warehouse_panel(p, face, color, 1.25)
        face.paint(p, .05, .57, face.w - .10, .205, CREAM, .019)
        for k in range(4):
            face.paint(p, face.w - 1.2, 1.1 + k * .125, .83, .064, shade(color, .46), .023)
        tag = 'W' if 'West' in name else 'E'
        tag += '1' if 'South' in name else '3' if 'North' in name else '2'
        if name.startswith('Gate'):
            face.label(p, .35, 1.06, tag, 1.28, CREAM, .032)
            face.label(p, .38, 2.48, "DISPATCH", .238, CREAM, .032)
        else:
            p.caution(face.pt(0, .28, .078), face.u, UP, face.w, .26)
    p.finish()


def walkway(name, bounds):
    p = Part(name, "04  Through containers")
    west = 'West' in name
    color = PORT if west else RED_OXIDE
    x, y, z, xx, yy, zz = bounds
    if name.startswith("PassRoof"):
        p.box((x, y, z), (xx, yy, zz), STEEL)
        for j in range(14):
            xx0 = x + .24 + (xx - x - .46) * j / 13
            p.cube((xx0, (y + yy) / 2, z - .05), (.095, yy - y, .1), NIGHT)
        for dx in [2, 6, 10]:
            p.cube((x + dx, 10.35, z - .105), (1.0, .27, .13), STEEL)
            p.face([(x + dx - .43, 10.44, z - .174), (x + dx + .43, 10.44, z - .174),
                    (x + dx + .43, 10.26, z - .174), (x + dx - .43, 10.26, z - .174)],
                   'fff4cc', True)
        for sign, origin in [(-1, x), (1, xx)]:
            p.cube((origin, 10.35, z + .14), (.22, 3.23, .36), color)
            p.cube((origin, 10.35, z + .68), (.22, 2.17, .75), NIGHT)
            u = Y if sign > 0 else S
            p.text((origin + .128 * sign, 10.35 - .454 * sign, z + .43), u, UP,
                   "01" if west else "02", .57, CREAM)
            p.caution((origin + .12 * sign, 10.35 - 1.53 * sign, z + .04), u, UP, 3.06, .235)
    else:
        p.box((x, y, z), (xx, yy, zz), color)
        for i, plane in enumerate(sides(bounds)[:2]):
            inside = ((i == 0) == name.startswith("PassOuter"))
            tint = '485965' if inside else color
            plane.paint(p, 0, 0, plane.w, plane.h, tint)
            for k in range(27):
                a = .13 + k * .45
                plane.paint(p, a, .04, .24, 2.6, shade(tint, .69), .013)
                plane.paint(p, a, .04, .035, 2.6, shade(tint, 1.19), .021)
            plane.paint(p, 0, .37, plane.w, .09, AMBER, .026)
            if inside:
                for k in [1.5, 5.5, 9.5]:
                    plane.label(p, k, 1.25, "01" if west else "02", .72, CREAM, .038)
                    for n in range(3):
                        h = 2.40 - n * .103
                        plane.paint(p, k, h, 1.13, .046, '81a5a9', .035)
            else:
                plane.label(p, 2.80, 1.03, "BREAKWATER", .78, CREAM, .041)
        for x2 in [x, xx]:
            p.cube((x2, (y + yy) / 2, zz / 2), (.20, .25, zz), NIGHT)
            for h in [.37, 1.87]:
                p.cube((x2, (y + yy) / 2, h), (.22, .26, .36), AMBER)
    p.finish()


def deck(name, b):
    p = Part(name, "05  Transfer platform")
    x, y, z, xx, yy, zz = b
    if name == 'Screen':
        p.box((x, y, z), (xx, yy, zz), STEEL)
        for f in sides(b)[:2]:
            warehouse_panel(p, f, PORT, .8)
            f.paint(p, 0, .44, 8, .30, AMBER, .074)
            f.slab(p, 2.48, .55, 3.04, 2.18, NIGHT, .096)
            f.label(p, 3.32, 1.00, "C", 1.48, CREAM, .112)
            f.label(p, 2.97, .68, "TRANSFER", .245, AMBER, .112)
            for j in range(2):
                ofs = .35 if j == 0 else 6.31
                for k in range(5):
                    f.paint(p, ofs, 1.1 + k * .175, 1.3, .105, NIGHT, .04)
            f.paint(p, 2.91, 2.76, 2.18, .082, "ffe9b0", .09, True)
        for k in range(3):
            p.pipe((-4, 2.85, 3.99 + k * .19), (4, 2.85, 3.99 + k * .19),
                   .072, AMBER if k == 1 else ZINC)
        for dx in [-3.88, 0, 3.88]:
            p.cube((dx, 2.84, 4.07), (.14, .21, .71), NIGHT)
    elif name == 'Transfer':
        p.box((x, y, z), (xx, yy, zz), STEEL)
        for face in sides(b):
            warehouse_panel(p, face, AMBER)
            face.label(p, .14, .77, "X", .94, NIGHT, .034)
    else:
        p.box((x, y, z), (xx, yy, zz), STEEL)
        if name == 'Platform':
            p.patch((x, y, zz + .012), X, Y, xx - x, yy - y, '738794')
            for k in range(-4, 5):
                p.patch((k * .96, y, zz + .021), X, Y, .040, 6, STEEL)
            for k in [-2.4, 0, 2.4]:
                p.patch((x, k, zz + .021), X, Y, 8, .040, STEEL)
            for k in [-3.56, 3.39]:
                p.patch((k, y + .24, zz + .026), X, Y, .17, 5.5, AMBER)
            p.text((-1, -.62, zz + .035), X, Y, "07", 1.40, CREAM)
            face = sides(b)[0]
            p.caution(face.pt(.4, .34, .018), X, UP, 7.2, .32)
        elif name == "Parapet":
            for face in sides(b)[:2]:
                p.caution(face.pt(0, .31, .01), face.u, UP, 5, .27)
            p.box((x, y, zz - .02), (xx, yy, zz + .01), ZINC)
        else:
            dir_x = xx - .12 if 'East' in name else x
            p.patch((dir_x, y, zz + .01), X, Y, .12, yy - y, AMBER)
            for k in range(10):
                for offset in [.22, .39]:
                    p.patch((x + offset, y + .1 + k * .51, zz + .008), X, Y,
                            .065, .42, '34404b')
    p.finish()


def cargo(name, b):
    p = Part(name, "06  Cargo")
    x, y, z, xx, yy, zz = b
    if name.startswith("Freight"):
        p.box((x, y, z), (xx, yy, zz), 'a77a4e')
        for side in sides(b):
            for i in range(7):
                side.paint(p, 0, i * .201, side.w, .032, '654c38')
            for s in [.15, side.w - .25]:
                side.slab(p, s, 0, .1, 1.48, '574332', .028)
            side.paint(p, .52, .91, .54, .38, 'ebdab4', .032)
            side.label(p, .59, 1., "02", .19, NIGHT, .046)
        for d in [.23, 1.96, 3.75]:
            p.cube((x + d, (yy + y) / 2, zz), (.088, yy - y + .05, .035), STEEL)
    elif name.startswith("Bollard"):
        p.box((x, y, z), (xx, yy, zz), TEAL)
        for vent in sides(b)[2:]:
            vent.slab(p, .16, .19, vent.w - .32, 1.94, STEEL, .025)
            for k in range(9):
                vent.paint(p, .32, .36 + .173 * k, vent.w - .64, .095, NIGHT, .046)
            vent.paint(p, .32, 1.95, .38, .08, AMBER, .046)
        f = sides(b)[1]
        warehouse_panel(p, f, STEEL)
        p.caution(f.pt(.03, 1.78, .025), W, UP, 3.14, .42)
        for i in range(7):
            f.paint(p, .4, .55 + i * .135, 2.4, .07, NIGHT, .025)
    elif name.startswith("Stack"):
        stack(p, (x, y, z, xx, yy, 2.82), '735f4a', details=False)
        stack(p, (x, y, 2.82, xx, yy, zz), 'c68334' if 'East' in name else '55787f', 'K-27')
    else:
        color = PORT if 'West' in name else RED_OXIDE
        if 'North' in name:
            color = '8d5446' if 'West' in name else '377778'
        stack(p, b, color, 'DR / 07')
    p.finish()


def gantry(name, cx, cy, scale, color):
    p = Part(name, "07  Working harbour")

    def v(x, y, z):
        return cx + scale * x, cy + scale * y, scale * z

    def bar(a, b, width, tint=color):
        p.beam(v(*a), v(*b), width * scale, tint)

    for sign in (-1, 1):
        for d in (-1, 1):
            bar((sign * 12.7, d * 1.9, 0), (sign * 10.8, d * 1.15, 15), .64)
            bar((sign * 12.7, d * 1.9, 4), (sign * 8.5, d * 1.15, 14), .33)
        bar((sign * 12, -1.65, 8.3), (sign * 12, 1.65, 8.3), .61)
        bar((sign * 11, -1.15, 17.4), (sign * 11, 1.15, 17.4), .52)
        bar((-17, sign * 1.15, 14.4), (17, sign * 1.15, 14.4), .54)
        bar((-17, sign * 1.15, 17.4), (17, sign * 1.15, 17.4), .44)
        for n in range(17):
            bar((-17 + n * 2, sign * 1.15, 14.4), (-16 + n * 2, sign * 1.15, 17.4), .16)
            bar((-16 + n * 2, sign * 1.15, 17.4), (-15 + n * 2, sign * 1.15, 14.4), .16)
    p.box(v(-17, -1.3, 14.32), v(17, 1.3, 14.64), NIGHT)
    p.box(v(-11.8, 1.18, 11.6), v(-8.2, 3.42, 14.5), color)
    glazing(p, sides((*v(-11.8, 1.18, 11.6), *v(-8.2, 3.42, 14.5)))[1],
            .2, .5, scale * 3.03, scale * 1.8, 1, 4)
    for x in (-1.6, 3.6):
        for y in (-.81, .81):
            bar((x, y, 14.36), (x, y, 10.4), .056, NIGHT)
    p.box(v(-2.2, -1.0, 10.00), v(4.2, 1.0, 10.42), AMBER)
    stack(p, (*v(-2.0, -.99, 7.28), *v(4.0, .99, 10.0)), PORT, 'DR')
    for n in range(11):
        color2 = ['4e6879', 'b0654a', 'ce9147', '77685b'][n % 4]
        p.box(v(-36 + n * 6, -8, 1), v(-30.1 + n * 6, -4, 3.7 + 2.7 * (n % 3)), color2)
    p.finish()


def silhouette():
    gantry("Bridge crane / 07", 1, -23.88, 1., CRANE)
    for sign in [-1, 1]:
        p = Part("Customs building " + str(sign), "07  Working harbour")
        x = sign * 28
        b = x - 3.5, -12, .0, x + 3.5, 12, 7.18
        p.box(b[:3], b[3:], '8f9b9e')
        f = sides(b)[2 if sign < 0 else 3]
        glazing(p, f, .22, 4.64, 23.56, 1.95, 2, 18, True)
        p.cube((x, 0, 7.35), (7.5, 24.7, .54), NIGHT)
        p.cube((x, -2.38 * sign, 8.04), (3.1, 6, 1.2), STEEL)
        for i in range(3):
            p.pipe((x + sign * i, 6 + i, 7.5), (x + sign * i, 6 + i, 9 + i * 1.42), .14, NIGHT)
        p.finish()
    p = Part("Breakwater and floodlights", "07  Working harbour")
    for x in [-20.4, -7.5, 7.1, 20.48]:
        floodlight(p, (x, 16, 0))
    for k in range(7):
        x = -24.9 + k * 7.2
        for z in range(2 + (k * 5 % 3)):
            c = ['557d82', '964b33', '8b8070', 'af7d47', '465e70'][(k * 3 + z) % 5]
            stack(p, (x, 18 + .21 * z, z * 2.65, x + 7.1, 21, (z + 1) * 2.65), c,
                  "S-0" + str(k + 1) if z > 1 else "", details=z > 1)
    for k in range(17):
        x = -56 + k * 7
        h = 3.5 + (k * 17) % 9
        p.box((x, 32, -1.0), (x + 7, 45, h), ['75818a', '899396', '747b82'][k % 3])
        p.cube((x + 3.5, 37, h + .24), (7.2, 13.4, .45), '637184')
    for x, height in [(-30, 21), (-24, 14), (22, 23), (29, 20)]:
        for i in range(6):
            p.pipe((x, 35, height * i / 6), (x, 35, height * (i + 1) / 6), .75,
                   'c5684a' if i % 2 else 'bfc3b8')
    p.finish()


def build(plan):
    for name, *bounds in plan["pieces"]:
        if name == "Pavement":
            continue
        if name in ['Transit', 'Quay'] or name.startswith("Back"):
            terminal_walls(name, bounds)
        elif name.startswith(('Gate', 'Divider')):
            checkpoint(name, bounds)
        elif name.startswith('Pass'):
            walkway(name, bounds)
        elif name.startswith(('Store', 'Freight', 'Stack', 'Bollard')):
            cargo(name, bounds)
        else:
            deck(name, bounds)
    silhouette()
    camera("01  South loading lane", (-16.9, -9.7, 1.6), (3.5, -10.7, 2.65))
    camera("02  Loading platform", (-8.1, -5.2, 1.6), (1.0, .5, 2.26), True)
    camera("03  Breakwater", (-12, 2.24, 1.75), (3.2, -10, 4.1))
    camera("04  Through container", (16, 10.15, 1.6), (-6, 10.1, 1.55))
