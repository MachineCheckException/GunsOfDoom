"""Line 01. Oak acoustic baffles, measured lanes and a rubber backstop."""
from random import Random
from forge import Part, X, Y, W, S, UP, camera, shade
from industrial import sides

INK = "152324"
SLATE = "314345"
CARBON = "2e393b"
DAMP = "23363b"
METAL = "667877"
IVORY = "f1ead7"
FLUOR = "fff4c9"
BONE = "c1bba6"
COPPER = "bb764a"
WOOD = "96613f"
AMBER = "ffa734"
ORANGE = "e16a2a"
TEAL = "236965"
GLASS = "194951"
MINT = "a2f5df"


def label(p, f, title, bottom, size, color, depth=.064, centre=None):
    if centre is None:
        centre = f.w * .5
    x = centre - size * (6*len(title) - 1) / 14
    p.text(f.pt(x, bottom, depth), f.u, UP, title, size, color, True)


def shell(p, b, color, trim):
    p.box(b[:3], b[3:], color)
    for f in sides(b):
        f.paint(p, 0, 0, f.w, .13, INK)
        f.paint(p, 0, f.h-.085, f.w, .085, trim, .008, True)


def slats(p, f, left, bottom, w, h, count, seed):
    rng = Random(seed)
    pitch = w / count
    f.paint(p, left, bottom, w, h, INK, .01)
    for i in range(count):
        x = left + i * pitch
        tone = shade(COPPER, rng.uniform(.72, 1.22))
        f.paint(p, x + .016, bottom, pitch-.032, h, tone, .021)
        f.paint(p, x + .016, bottom, .018, h, shade(tone, .61), .026)


def line_wall(p, b):
    shell(p, b, SLATE, WOOD)
    wall = sides(b)[3 if b[0] > 0 else 2]
    w = wall.w
    slats(p, wall, 0, 3.82, w, 1.48, 213, 431)
    for i in range(22):
        dx = w / 22
        x = dx * i
        wall.paint(p, x+.032, .23, dx-.064, 3.4, DAMP, .016)
        wall.paint(p, x+.049, .28, dx-.098, .29, METAL, .024)
        for k in range(6):
            a = x + .104 + (dx-.21) * k / 6
            wall.paint(p, a, .79, (dx-.21)/12, 2.67, INK, .025)
    for h in (.13, 3.62):
        wall.slab(p, 0, h, w, .19, INK, .096)
        wall.paint(p, 0, h+.085, w, .049, AMBER, .112, True)
    for metres in (3, 5, 10, 20, 30, 40):
        sign = 1 if b[0] > 0 else -1
        left = w + b[1] - metres if sign > 0 else metres - b[1]
        front = left + .91 * sign
        wall.paint(p, front-.51, 1.51, 1.02, 1.21, TEAL, .053)
        label(p, wall, str(metres).zfill(2), 1.89, .52, IVORY, .069, front)
        wall.paint(p, front-.34, 1.67, .68, .067, AMBER, .072, True)


def column(p, name, b):
    x, y, z, xx, yy, zz = b
    shell(p, b, INK, AMBER)
    n = int(.5*(y+yy)+.01)
    faces = sides(b)
    wall = faces[0]
    tint = TEAL if n in (3, 10, 30) else ORANGE
    wall.paint(p, .036, .58, .408, 4.93, tint, .024)
    wall.paint(p, .146, .58, .188, 2.03, FLUOR, .035, True)
    wall.paint(p, .146, 4.24, .188, 1.27, FLUOR, .035, True)
    label(p, wall, str(n // 10), 3.46, .426, IVORY)
    label(p, wall, str(n % 10), 2.84, .426, IVORY)
    face = faces[3 if x > 0 else 2]
    face.paint(p, .054, .51, .37, 5.18, tint)
    face.paint(p, .19, .73, .10, 4.67, IVORY, .018)
    # Suspended markers read from the firing line and leave the sight
    # picture clear at every range. Close markers remain on their pillars.
    if n not in (3, 5, 30):
        sign = -1 if xx < 0 else 1
        cx = sign * 5.85
        p.cube((cx, y+.14, 4.49), (2.76, .28, 1.72), INK)
        signface = sides((cx-1.38, y, 3.63, cx+1.38, y+.28, 5.35))[0]
        signface.paint(p, .066, .064, 2.63, 1.59, tint, .016)
        label(p, signface, str(n), .34, 1.04, IVORY)


def end_wall(p, name, b):
    shell(p, b, SLATE, BONE)
    wall = sides(b)[1 if name == "South" else 0]
    slats(p, wall, 0, .34, wall.w, 6.32, 82, 2404)
    if name == "South":
        wall.slab(p, 3.67, 3.51, 8.66, 1.22, INK, .21)
        label(p, wall, "LINE / 01", 3.71, .8, AMBER, .224)
        wall.paint(p, 3.7, 4.57, 8.6, .08, FLUOR, .232, True)
        for left in (3.41, 11.23):
            wall.slab(p, left, 0, 1.36, 2.54, INK, .04)
            wall.paint(p, left+.082, .041, 1.196, 2.39, TEAL, .055)
            wall.paint(p, left+.74, .83, .4, .087, IVORY, .07)
            wall.paint(p, left+.17, 1.28, 1.02, .94, DAMP, .076)


def backstop(p, b):
    shell(p, b, INK, METAL)
    face = sides(b)[0]
    w = face.w
    for i in range(18):
        x = .13 + i * (w-.26) / 18
        face.paint(p, x+.02, .14, (w-.26)/18-.04, 4.41, SLATE, .026)
        for j in range(7):
            face.paint(p, x+.052, .27 + j*.61, (w-.26)/18-.104,
                       .44, DAMP if (i+j)%3 else "2c3e40", .034)
    for pos in (.14, w-.41):
        face.paint(p, pos, .24, .27, 4.16, AMBER, .047, True)
    for x in (1.13, w-3.63):
        face.paint(p, x, 4.88, 2.5, .15, FLUOR, .049, True)
    label(p, face, "40 M", 4.72, .48, BONE)


def ceiling(p):
    p.cube((0, 20, 8.16), (16, 52, .32), SLATE)
    for j in range(-1, 12):
        y = 4*j
        p.cube((0, y, 7.72), (16, .28, .56), INK)
        for i in (-1, 1):
            x = i * 5.81
            p.cube((x, y + .33, 7.65), (3.48, .42, .24), DAMP)
            p.patch((x-1.59, y+.51, 7.516), X, S, 3.18, .32, FLUOR, True)
        if j > 0:
            # Alternating pitched absorbers under the main girders.
            for k in range(3):
                dy = y - 2.84 + .64*k
                p.beam((-7.45, dy, 6.43), (7.45, dy, 6.43), .46, WOOD, .18)
                p.patch((-7.42, dy-.21, 6.327), X, S, 14.84, .16, COPPER)
            for x in (-5.89, 5.89):
                p.cube((x, y-2.25, 7.2), (.15, 1.96, 1.14), INK)
    for x in (-3.31, 3.31):
        p.cube((x, 22.25, 5.88), (.27, 45.5, .38), INK)
        p.patch((x-.079, 44.91, 5.67), X, S, .158, 45.3, FLUOR, True)
    for y in range(-3, 46, 4):
        p.cube((0, y+.45, 7.53), (5.82, 1.24, .21), INK)
        for dy in (.06, .44, .82):
            p.patch((-2.81, y+dy+.18, 7.407), X, S, 5.62, .279, MINT, True)
    for sign in (-1, 1):
        for k in range(13):
            y = -5.93 + 4*k
            x = 7.87 * sign
            u = S if sign > 0 else Y
            origin = (x, y + (3.94 if sign > 0 else .04), 5.64)
            p.patch(origin, u, UP, 3.86, 1.78, INK)
            p.patch((x-.02*sign, origin[1], 5.76), u, UP, 3.86, 1.48, GLASS)
            p.patch((x-.04*sign, origin[1], 6.76), u, UP, 3.86, .48, "5f847f")


def booth(p, name, b):
    x, y, z, xx, yy, zz = b
    faces = sides(b)
    if name.startswith("Divider"):
        shell(p, b, INK, AMBER)
        for wall in faces:
            wall.paint(p, .024, .17, wall.w-.048, 2.17, DAMP, .017)
            wall.paint(p, .024, 2.35, wall.w-.048, .36, TEAL, .017)
            if wall.w > 1:
                slats(p, wall, .085, .28, wall.w-.17, 1.94, 19, 823)
                wall.paint(p, .12, 1.12, wall.w-.24, .39, CARBON, .039)
                for j in range(10):
                    wall.paint(p, .22+j*.26, 1.24, .18, .16,
                               AMBER if j < 3 else METAL, .046)
            else:
                wall.paint(p, .076, .28, .12, 1.96, AMBER, .024, True)
    elif name.startswith("Bench"):
        shell(p, b, METAL, COPPER)
        face = faces[0]
        for j in range(3):
            face.paint(p, .076+.855*j, .16, .813, .621, SLATE, .028)
            face.paint(p, .27+.855*j, .593, .425, .091, BONE, .043)
        p.patch((x-.04,y-.04,zz+.006), X, Y, xx-x+.08, yy-y+.08, COPPER)
    elif name.startswith("Locker"):
        shell(p, b, TEAL, BONE)
        wall = faces[2 if x < 0 else 3]
        for i in range(5):
            left = .062 + i * .84
            wall.paint(p, left, .16, .806, 2.17, DAMP, .029)
            wall.paint(p, left+.04, .20, .726, 2.08, METAL, .038)
            for k in range(4):
                wall.paint(p, left+.14, 1.83 + .093*k, .52, .042, INK, .054)
            wall.paint(p, left+.54, 1.04, .121, .38, INK, .06)
            wall.paint(p, left+.11, 1.16, .31, .17, IVORY, .057)
    elif name.startswith("Bags"):
        shell(p, b, WOOD, AMBER)
        for wall in faces:
            for j in range(3):
                wall.paint(p, .052, .18+j*.41, wall.w-.104, .39, DAMP, .021)
                for k in (.21, wall.w-.28):
                    wall.paint(p, k, .20+j*.41, .07, .35, METAL, .032)
    else:
        raise ValueError(name)


def board(p, b):
    shell(p, b, DAMP, ORANGE)
    f = sides(b)[1]
    f.paint(p, .13, .26, 5.9, 2.81, INK, .026)
    label(p, f, "RANGE   /   M", 2.45, .34, AMBER)
    for k, s in enumerate(("01","03","05","10","20","40")):
        x = .42 + k*.93
        f.paint(p, x, 1.02, .76, 1.07, TEAL, .041)
        label(p, f, s, 1.38, .36, IVORY, .056, x+.38)
        f.paint(p, x, .72, .76, .097, FLUOR, .044, True)


def build(plan):
    for name, *b in plan["pieces"]:
        if name == "Pavement":
            continue
        category = "03  Booths" if b[1] < 0 else "02  Firing lane"
        if name in ("North", "South", "Roof") or name.startswith("Back"):
            category = "04  Shell"
        p = Part(name, category)
        if name == "Roof":
            ceiling(p)
        elif name == "Trap":
            backstop(p, b)
        elif name in ("North", "South"):
            end_wall(p, name, b)
        elif name.startswith("Back"):
            shell(p, b, SLATE, BONE)
        elif name.startswith("Liner"):
            line_wall(p, b)
        elif name.startswith("Post"):
            column(p, name, b)
        elif name == "Scoreboard":
            board(p, b)
        else:
            booth(p, name, b)
        p.finish()
    camera("01  Line", (0, -2.72, 1.6), (0, 10., 2.16), True)
    camera("02  Locker", (4.72, -3.32, 1.57), (-1.84, -5.37, 2.))
    camera("03  Rails", (-2.85, 6.8, 1.46), (4.45, 16., 2.61))
