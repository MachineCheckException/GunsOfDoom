"""Abandoned turbine shop, modelled entirely for Shift Change."""
from math import cos, sin, tau
from random import Random
from forge import Part, camera, X, Y, S, W, UP, shade
from industrial import sides, warehouse_panel, hatch

COKE = '202e37'
IRON = '3b4b55'
SILVER = '92a2a3'
QUARTZ = 'dacfb9'
RUST = '99472e'
OCHRE = 'ce762f'
YELLOW = 'efbe55'
MOSS = '477574'
SEA = '3f9393'
INK = '233b45'
WHITE = 'f7efe0'
RNG = Random(2548)


def pipe_run(p, a, b, color, radius=.14):
    p.pipe(a, b, radius, color, 8)
    for t in [.04, .52, .94]:
        c = [x + (y - x) * t for x, y in zip(a, b)]
        d = [x + (y - x) * (t + .009) for x, y in zip(a, b)]
        p.pipe(c, d, radius * 1.24, IRON, 8)


def fan(p, side, s, h, r):
    # Circular turbine grille fitted over an opaque rectangular housing.
    pt = side.pt
    p.pipe(pt(s, h, .039), pt(s, h, .067), r, SILVER, 14)
    p.pipe(pt(s, h, .067), pt(s, h, .078), r * .88, COKE, 14)
    for k in range(8):
        a = tau * k / 8
        shape = [pt(s + cos(a + da) * distance * r, h + sin(a + da) * distance * r, .083)
                 for da, distance in [(0, .14), (.10, .78), (.47, .77), (.36, .14)]]
        p.face(shape, IRON)
    p.pipe(pt(s, h, .081), pt(s, h, .093), r * .215, OCHRE, 10)
    p.pipe(pt(s, h, .093), pt(s, h, .10), r * .105, COKE, 8)


def glass_wall(p, side, start, z, width, height):
    side.paint(p, start, z, width, height, COKE, .055)
    palette = ['8db9c6', '789ead', 'a2c6c8', 'aacfd1', 'bedad8', '8aafbf']
    for col in range(6):
        for row in range(3):
            s = start + col * width / 6 + .055
            h = z + row * height / 3 + .05
            w, hh = width / 6 - .11, height / 3 - .1
            color = RNG.choice(palette)
            if RNG.random() > .1:
                side.paint(p, s, h, w, hh, color, .073, True)
                side.paint(p, s, h, w, hh * .16, shade(color, .88), .08, True)
            else:
                p.face([side.pt(s, h, .079), side.pt(s + w, h, .079),
                        side.pt(s + w, h + hh, .079), side.pt(s + w * .63, h + .42, .079)], color)
    side.slab(p, start - .07, z - .12, width + .14, .12, SILVER, .16)


def envelope(name, b):
    p = Part(name, "02  Turbine hall")
    p.box(b[:3], b[3:], 'af9b84')
    side = sides(b)[{'North': 0, 'South': 1, 'BackEast': 3, 'BackWest': 2}[name]]
    w = side.w
    side.paint(p, 0, 0, w, 3.66, MOSS)
    side.paint(p, 0, .5, w, .46, IRON, .02)
    side.paint(p, 0, 3.2, w, .21, QUARTZ, .02)
    count = 8 if w > 50 else 5
    bay = w / count
    for i in range(count):
        s = i * bay
        face_w = bay - .68
        side.slab(p, s + .06, 0, .25, 12.5, IRON, .092)
        side.slab(p, s + .1, 0, .06, 12.5, '67777c', .142)
        # Exposed, staggered bricks in the surviving plaster.
        centre = s + RNG.uniform(1, bay - 2)
        for j in range(8):
            n = RNG.randint(1, 6)
            a = max(s + .43, centre - n * .26 + (j % 2) * .32)
            for k in range(n):
                if a + k * .57 < s + bay - .7:
                    side.paint(p, a + k * .57, 3.64 + .221 * j, .54, .203,
                               RNG.choice(['9e6250', '704a3e', '855140', '8d5a48']), .016)
        glass_wall(p, side, s + .49, 5.78, face_w, 4.6)
        for j in range(6):
            a = s + .5 + RNG.random() * (bay - .71)
            side.paint(p, a, 5.6 - RNG.uniform(.25, 1.8), .04 + RNG.random() * .1,
                       RNG.uniform(.14, .83), '7b7367', .03)
        if name.startswith('Back'):
            hatch(p, side, s + 1.48, .5, 3.95, 4.08, '5d696c', '0' + str(i + 1))
        elif i % 3 == 1:
            side.label(p, s + .73, 1.95, "UNIT 0" + str(i + 1), .71, QUARTZ, .042)
    side.slab(p, 0, 10.77, w, .65, IRON, .18)
    p.finish()


def roof():
    p = Part("Roof and clerestory", "03  Structural steel")
    p.patch((-32, 18, 12), X, S, 64, 36, '46525a')
    for bay in range(8):
        x = -31.94 + bay * 8
        for y in [-7, -2, 3]:
            p.patch((x + .63, y + 3.86, 11.94), X, S, 5.62, 3.79, 'd5e4d8', True)
            for j in range(5):
                p.patch((x + .61 + j * 1.4, y + 3.93, 11.88), X, S,
                        .068, 3.96, '354755')
    p.finish()
    for x in range(-24, 25, 8):
        p = Part("Truss %+03d" % x, "03  Structural steel")
        for z, size in [(9.24, .33), (11.54, .275)]:
            p.cube((x, 0, z), (.31, 36, size), IRON)
            p.cube((x, 0, z - size / 2), (.48, 36, .077), '765041')
        for idx in range(18):
            y = -18 + idx * 2
            p.beam((x, y, 9.24 if idx % 2 else 11.54),
                   (x, y + 2, 11.54 if idx % 2 else 9.24), .18, '87624f')
        for y in [-8.52, 8.52]:
            p.cube((x, y, 8.86), (.56, .54, .84), COKE)
        for y in [-14, 0, 14]:
            p.pipe((x, y, 9.2), (x, y, 7.72), .03, COKE, 5)
            p.cube((x, y, 7.66), (1.36, .68, .18), '25353f')
            p.patch((x - .6, y + .24, 7.55), X, S, 1.20, .48, 'ffe9b3', True)
        p.finish()
    p = Part("Feed pipes", "03  Structural steel")
    for y in [-8.52, 8.52]:
        p.cube((0, y, 8.34), (64, .48, .63), RUST)
        p.cube((0, y, 8.52), (64, .61, .095), 'd48855')
        for i in range(3):
            py = y + (i - 1) * .44
            for x in range(-32, 32, 8):
                p.pipe((x, py, 7.63), (x + 8, py, 7.63), .18, [IRON, RUST, SILVER][i], 8)
        for x in range(-30, 31, 5):
            p.cube((x, y, 7.47), (.13, 1.44, .16), COKE)
            for side in (-1, 1):
                p.cube((x, y + side * .56, 7.88), (.075, .074, .94), COKE)
    p.finish()


def bridge():
    p = Part("Bridge hoist 04", "03  Structural steel")
    for x in [-9.39, -7.08]:
        p.cube((x, 0, 7.24), (.55, 17.68, 1.18), OCHRE)
        for z in [6.63, 7.83]:
            p.cube((x, 0, z), (.74, 17.75, .125), YELLOW)
        for n in range(11):
            p.cube((x, -8.13 + n * 1.62, 7.19), (.66, .072, 1.21), RUST)
        for n in range(6):
            p.cube((x, -7.98 + n * 3.20, 8.44), (.05, .06, 1.08), YELLOW)
        p.cube((x, 0, 8.88), (.074, 16, .08), YELLOW)
    for y in [-7.8, 7.8, 1.4]:
        p.cube((-8.23, y, 7.22), (2.81, .39, .87), '7b4633')
    for x in [-9.711, -6.75]:
        u = S if x < -8 else Y
        a = 1 if x < -8 else -1
        p.patch((x, a * 2.64, 6.78), u, UP, 5.28, .96, '4b3b32')
        p.text((x - a * .026, a * 2.2, 6.94), u, UP, "16 T / 04", .61, QUARTZ)
    for y in [.97, 1.79]:
        p.pipe((-8.22, y, 7.28), (-8.22, y, 5.18), .053, COKE)
    p.cube((-8.22, 1.38, 5.06), (.68, 1.35, .63), OCHRE)
    for x, u, y in [(-8.57, S, 2.04), (-7.87, Y, .72)]:
        p.caution((x, y, 4.88), u, UP, 1.3, .36)
    chain = [(1.38, 4.9), (1.38, 4.58), (1.13, 4.31), (1.21, 4.06),
             (1.43, 3.97), (1.63, 4.06), (1.69, 4.29)]
    for a, b in zip(chain, chain[1:]):
        p.beam((-8.22, *a), (-8.22, *b), .139, COKE)
    p.finish()


def belt(name, b):
    p = Part(name, "04  Plant")
    x, y, z, xx, yy, zz = b
    tint = '3d7c78' if "North" in name else '617a6d'
    p.box((x, y, z), (xx, yy, zz), IRON)
    for i, side in enumerate(sides(b)):
        side.paint(p, 0, .33, side.w, side.h - .51, tint)
        side.slab(p, 0, .1, side.w, .26, COKE, .068)
        if i >= 2:
            fan(p, side, side.w / 2, 1.43, 1.02)
            for a in [.15, side.w - .22]:
                side.paint(p, a, .31, .07, 1.99, YELLOW, .03)
        else:
            side.slab(p, .13, .52, 3.18, 1.74, COKE, .026)
            for k in range(15):
                side.slab(p, .24 + k * .20, .58, .094, 1.62, MOSS, .083)
            side.paint(p, 3.56, .62, 1.63, 1.58, '58777b', .019)
            side.label(p, 3.71, 1.28, "M4", .66, QUARTZ, .03)
            side.paint(p, 3.77, .87, .46, .18, OCHRE, .04)
            for u in [3.62, 5.05]:
                for v in [.69, 2.06]:
                    side.paint(p, u, v, .082, .082, COKE, .04)
    for j in [0, 1]:
        py = y + .66 + j * 1.25
        pipe_run(p, (x + .17, py, zz), (xx - .15, py, zz), RUST, .102)
    p.finish()


def vessel(name, b):
    p = Part(name, "04  Plant")
    x, y, z, xx, yy, zz = b
    cx, cy = (x + xx) / 2, (y + yy) / 2
    p.box((x, y, 0), (xx, yy, .46), COKE)
    p.pipe((cx, cy, .38), (cx, cy, 4.04), 1.16, 'b76442', 18)
    for h in [.49, 1.22, 2.98, 3.94]:
        p.pipe((cx, cy, h), (cx, cy, h + .14), 1.198, '694032', 18)
    p.pipe((cx, cy, 1.69), (cx, cy, 2.23), 1.17, 'f2b95c', 18)
    p.box((x, y, 4.02), (xx, yy, zz), IRON)
    for sx in [x, xx - .12]:
        for sy in [y, yy - .12]:
            p.box((sx, sy, .24), (sx + .12, sy + .12, zz), '374650')
    p.pipe((cx, cy, zz), (cx, cy, 7.63), .216, IRON)
    p.pipe((cx, cy, 7.63), (cx, 8.5 if y > 0 else -8.5, 7.63), .217, RUST)
    p.finish()


def electrical(name, b):
    p = Part(name, "05  Equipment")
    x, y, z, xx, yy, zz = b
    color = '386d79' if 'West' in name else '9b5b39'
    p.box(b[:3], b[3:], IRON)
    for side in sides(b):
        warehouse_panel(p, side, color, 1.8)
        if side.w > 2.0:
            no = name[7]
            side.label(p, .26, .95, "0" + no, 1.24, QUARTZ, .038)
            side.paint(p, .23, 2.50, 1.93, .12, YELLOW, .042)
            side.slab(p, 2.68, 1.26, 1.42, 1.38, COKE, .066)
            for j in range(6):
                side.paint(p, 2.8, 1.44 + .184 * j, 1.19, .08, SILVER, .08)
            for j in range(4):
                side.paint(p, 2.76 + .31 * j, 1.01, .156, .11,
                           ['f09947', 'd64632', 'ffb53b', '6fa697'][j], .049, True)
        else:
            side.slab(p, .1, 1.12, .91, 1.42, INK, .032)
            side.paint(p, .23, 1.38, .66, .86, QUARTZ, .046)
            for j in range(3):
                side.paint(p, .32, 1.50 + j * .13, .5, .054, INK, .053)
            side.paint(p, .35, 2.02, .44, .11, RUST, .057)
            side.paint(p, 0, .55, side.w, .17, YELLOW, .021)
    p.finish()


def utility(name, b):
    p = Part(name, "05  Equipment")
    x, y, z, xx, yy, zz = b
    p.box(b[:3], b[3:], '897357')
    for f in sides(b):
        if name.startswith("Fan") or name.startswith("Press"):
            warehouse_panel(p, f, '476e71')
            fan(p, f, f.w * .5, 1.65, min(f.w * .44, 1.21))
            f.paint(p, .16, 3.03, f.w - .32, .20, YELLOW, .08)
        elif name.startswith("Masonry"):
            warehouse_panel(p, f, '85624f')
            if f.w >= 1:
                for i in [1.32, 1.85, 2.44, 2.91]:
                    f.paint(p, .24, i, 1.55, .052, '815845', .04)
            else:
                f.paint(p, .12, 0, .22, f.h - .24, COKE, .04)
                f.paint(p, .12, .89, .22, .45, YELLOW, .055)
        else:
            warehouse_panel(p, f, '725f52' if name.startswith("Furnace") else '426b69')
            if f.w >= 1.2:
                for i in range(6):
                    f.paint(p, .16, .84 + i * .16, f.w - .32, .07, COKE, .027)
                f.paint(p, .21, 1.97, .68, .25, OCHRE, .056)
                f.paint(p, .29, 2.03, .44, .092, COKE, .062)
    if name.startswith(("Furnace", "Insulator")):
        for i in [.29, .7]:
            px, py = x + (xx - x) * i, (y + yy) / 2
            pipe_run(p, (px, py, zz), (px, py, 7.61), 'ac6743', .188)
    p.finish()


def room(name, b):
    p = Part(name, "06  Service")
    x, y, z, xx, yy, zz = b
    p.box(b[:3], b[3:], '547a78')
    for f in sides(b)[:2]:
        warehouse_panel(p, f, '567877')
        f.paint(p, .02, 2.31, f.w - .04, 1.07, '254953', .022)
        f.paint(p, .02, 2.18, f.w - .04, .094, '93bbaf', .022)
        if name == 'Pump':
            f.label(p, 1.16, 2.45, "PUMP / A", .77, WHITE, .035)
            for s in [.32, f.w - 2.12]:
                f.paint(p, s, .92, 1.8, .83, INK, .032)
                for k in range(4):
                    f.paint(p, s + .14, 1.01 + k * .19, 1.53, .093, MOSS, .052)
            f.paint(p, 2.9, 3.81, 2.2, .14, 'b1f4dd', .067, True)
        else:
            for a in range(3):
                f.label(p, 1.22 + 4.87 * a, 2.50, "A-" + str(3 - a), .62, QUARTZ, .04)
                f.slab(p, 2.21 + 4.4 * a, .65, .176, 1.4, RUST, .08)
            for a in range(10):
                f.paint(p, .32 + 1.38 * a, .53, .52, .073, YELLOW, .032)
        for i in range(10):
            a = RNG.uniform(.12, f.w - .42)
            f.paint(p, a, 2.12 - RNG.random(), .085, .54, '496462', .024)
    for f in sides(b)[2:]:
        p.caution(f.pt(.02, .29, .025), f.u, UP, .51, .38, .20)
        f.paint(p, 0, 3.42, .53, .23, 'b2f6ec', .021, True)
    p.finish()


def beacon(name, b):
    p = Part(name, "07  Bay signs")
    a = name == "BeaconA"
    f = sides(b)[0 if a else 1]
    p.box(b[:3], b[3:], COKE)
    tint = '287e86' if a else 'bd602f'
    f.slab(p, .15, .16, 3.38, 4.11, tint, .027)
    f.label(p, .9, 1.08, name[-1], 2.55, WHITE, .052)
    f.paint(p, .23, .62, 3.2, .18, COKE, .041)
    f.paint(p, .55, 3.87, 2.6, .14, 'c9fcf4' if a else 'fff0b0', .045, True)
    for d in [.24, f.w - .42]:
        f.slab(p, d, .22, .18, 3.77, INK, .085)
    for sign in (-1, 1):
        for i in range(2):
            x = sign * (1.26 - i * .58)
            pipe_run(p, (x, (b[1] + b[4]) / 2, b[5]), (x, (b[1] + b[4]) / 2, 9.4),
                     RUST if i == 0 else SILVER, .23)
    p.finish()


def gallery(name, b):
    p = Part(name, "08  Inspection gallery")
    x, y, z, xx, yy, zz = b
    p.box(b[:3], b[3:], IRON)
    if name == "Gallery":
        p.patch((x, y, zz + .007), X, Y, xx - x, yy - y, '657378')
        for k in range(-13, 14):
            p.patch((k, y, zz + .015), X, Y, .056, yy - y, '4c565f')
        for k in range(-17, -8):
            p.patch((x, k, zz + .015), X, Y, xx - x, .038, '4d5960')
        for k in [-14.04, -10.58]:
            p.patch((x, k, zz + .022), X, Y, xx - x, .12, YELLOW)
        for k in [-2.6, 2.44]:
            p.patch((k, -14.91, zz + .028), X, Y, .16, 4.98, OCHRE)
        for k in [-14.91, -10.10]:
            p.patch((-2.6, k, zz + .028), X, Y, 5.2, .16, OCHRE)
        p.text((-.83, -13.49, zz + .036), X, Y, "B", 2.21, WHITE)
        f = sides(b)[1]
        for k in [.25, 9.31, 18.46]:
            p.caution(f.pt(k, .32, .034), W, UP, 8.53, .41)
    elif name == "Rail":
        for f in sides(b)[:2]:
            f.paint(p, 0, .72, f.w, .30, OCHRE)
            p.caution(f.pt(.04, .03, .035), f.u, UP, 11.32, .32)
            f.label(p, 4.17, .41, "GALLERY B", .40, WHITE, .044)
        p.box((x, y, zz - .04), (xx, yy, zz + .014), YELLOW)
    elif name.startswith("Cross"):
        p.patch((x, yy - .14, zz + .008), X, Y, xx - x, .14, 'e8bd63')
        for k in range(6):
            p.patch((x + .16 + .6 * k, y + .17, zz + .009), X, Y, .47, .067, COKE)
    else:
        p.patch((x if "West" in name else xx - .14, y, zz + .008), X, Y, .14, yy - y, 'e8bd63')
        for k in range(6):
            p.patch((x + .21, y + .16 + .6 * k, zz + .009), X, Y, .067, .47, COKE)
    p.finish()


def build(plan):
    for name, *bounds in plan["pieces"]:
        if name == "Pavement":
            continue
        if name in ["North", "South"] or name.startswith("Back"):
            envelope(name, bounds)
        elif name == "Roof":
            roof()
            bridge()
        elif name.startswith('Motor'):
            belt(name, bounds)
        elif name.startswith('Tank'):
            vessel(name, bounds)
        elif name.startswith(('Pump', 'Service')):
            room(name, bounds)
        elif name.startswith("Breaker"):
            electrical(name, bounds)
        elif name.startswith("Beacon"):
            beacon(name, bounds)
        elif name.startswith(('Stair', 'Cross', 'Gallery', 'Rail')):
            gallery(name, bounds)
        else:
            utility(name, bounds)
    camera("01  Machine hall", (-20.7, -1.11, 1.62), (4.8, 1.3, 3.36), True)
    camera("02  Valve A", (-10.4, 10.08, 1.62), (.36, 14.15, 2.22))
    camera("03  Gallery B", (11.4, -10.25, 2.80), (.15, -13.71, 3.28))
    camera("04  Bridge crane", (8.47, -10.3, 2.81), (-5.1, 1.3, 4.02))
