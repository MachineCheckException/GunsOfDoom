"""TRIDENT. A three-round rifle with a forked pearl shroud and skeleton stock."""
from arsenal import Part, INK, RUBBER, DARK, STEEL, GUN, SILVER, IVORY, BONE, GOLD, BRASS
from kit import handle, trigger, sleeve, screw, irons

PEARL = "d3eff4"
MIDNIGHT = "183659"
BLUE = "2369ad"
FROST = "6cbcf3"
CYAN = "28f8fa"
VERMILION = "ff5b24"


def stock(m):
    m.box((0, -245, -36), (49, 31, 123), RUBBER, 9, (11, 0, 0))
    m.box((0, -233, -36), (58, 24, 119), MIDNIGHT, 8, (11, 0, 0))
    for i in range(6):
        m.box((0, -269 + i * 3, 5 - 16 * i), (39, 7, 7), GUN, 1, (11, 0, 0))
    m.span((0, -225, -69), (0, -74, -20), 32, 25, BLUE, 6)
    m.span((0, -227, -53), (0, -146, -11), 33, 13, STEEL, 4)
    m.shell([(-242, 6, 55, 33, 7), (-226, 14, 61, 43, 9),
             (-134, 14, 61, 43, 9), (-105, 8, 52, 33, 7)], PEARL)
    m.axle(0, -157, 2, 95, 21, GUN, sides=10)
    m.axle(0, -119, 2, 23, 24, MIDNIGHT, sides=10)
    for s in (-1, 1):
        m.plate(30 * s, 5, [(-210, 8), (-199, 25), (-128, 25), (-139, 8)], BLUE)
        screw(m, s * 28, -235, -26, 6)


def body():
    m = Part()
    stock(m)
    handle(m, MIDNIGHT, RUBBER, BLUE)
    trigger(m, VERMILION)
    m.shell([(-106, 0, 58, 52, 11), (-79, -3, 72, 81, 13),
             (44, -3, 75, 85, 15), (88, -7, 77, 89, 11),
             (196, -11, 70, 97, 13), (237, -4, 67, 82, 12)], MIDNIGHT)
    m.plate(0, 74, [(76, -24), (191, -30), (189, -80), (111, -68), (91, -58)], DARK)
    m.box((0, 151, -58), (78, 93, 19), BLUE, 5, (-8, 0, 0))
    m.box((0, 49, 40), (51, 259, 16), STEEL, 4)
    m.box((0, -84, 5), (59, 19, 62), BLUE, 6)
    for s in (-1, 1):
        x = 37 * s
        m.plate(x, 6, [(-76, 19), (-57, 34), (149, 34), (112, 1), (-38, -18)], PEARL)
        m.plate(40 * s, 4, [(-62, 15), (-39, 24), (39, 24), (22, 7), (-53, 5)], DARK)
        m.plate(39 * s, 7, [(23, -12), (101, -5), (145, 30), (202, 25),
                             (188, -32), (122, -48), (73, -27)], BLUE)
        for i in range(3):
            m.box((s * 44, 99 + i * 20, -14 + i * 3), (3, 10, 25), CYAN, 1, (-33, 0, 0))
        m.box((s * 42, -58, -22), (9, 26, 12), VERMILION, 3, (20, 0, 0))
        screw(m, s * 42, 167, -26, 6)
        screw(m, s * 39, 14, -25, 4)
    # Open triangular shoulder guides and three bright alignment marks at the rear.
    m.box((0, -96, 7), (46, 9, 42), INK, 4)
    for i in range(3):
        m.box(((i - 1) * 11, -101, 9), (6, 4, 21 - 5 * abs(i - 1)), CYAN, 1, (0, 0, 0))
    m.axle(0, 198, 1, 392, 19, GUN, sides=12)
    m.shell([(188, 0, 74, 81, 15), (222, -2, 87, 94, 16),
             (253, -6, 82, 89, 15), (354, -6, 80, 85, 14),
             (418, 3, 75, 69, 13), (453, 5, 65, 60, 12)], RUBBER)
    m.box((0, 304, -56), (71, 122, 34), MIDNIGHT, 8)
    for i in range(8):
        m.box((0, 251 + i * 15, -63), (73, 8, 23), STEEL, 2)
    for s in (-1, 1):
        m.plate(s * 39, 9, [(195, 21), (251, 42), (433, 33), (462, 4),
                              (395, -8), (263, -26), (223, -16)], PEARL)
        m.plate(s * 44, 5, [(237, 18), (277, 30), (414, 24), (386, 4), (253, -5)], BLUE)
        for j in range(6):
            m.box((s * 47, 265 + 22 * j, 11 + j), (4, 11, 17), INK, 1, (-21, 0, 0))
        m.span((s * 32, 410, 12), (s * 26, 518, 1), 16, 29, MIDNIGHT, 5, .76)
        m.span((s * 36, 449, 13), (s * 28, 507, 6), 8, 5, CYAN, 1)
    m.box((0, 308, 37), (47, 285, 20), MIDNIGHT, 5)
    for i in range(20):
        m.box((0, -5 + i * 21, 47), (38, 9, 8), GUN, 1)
    irons(m, -46, 439, 43, 86, VERMILION)
    m.axle(0, 463, 1, 45, 28, STEEL)
    m.axle(0, 513, 1, 14, 22, VERMILION)
    m.axle(0, 534, 1, 46, 24, MIDNIGHT, sides=12)
    sleeve(m, 0, 575, 1, 38, 26, 13, GUN, PEARL, 12)
    for x, z in [(0, 21), (-18, -9), (18, -9)]:
        m.span((x, 587, z), (x, 629, z), 13, 12, BLUE, 2, .8)
    return m


def magazine():
    m = Part()
    m.plate(0, 47, [(112, -35), (185, -40), (194, -134), (215, -211),
                    (140, -225), (122, -160)], STEEL)
    m.box((0, 177, -214), (58, 84, 23), MIDNIGHT, 6, (10, 0, 0))
    m.box((0, 177, -208), (60, 85, 7), CYAN, 2, (10, 0, 0))
    for s in (-1, 1):
        m.plate(s * 24, 4, [(121, -71), (177, -77), (186, -139), (199, -192),
                             (145, -201), (133, -147)], MIDNIGHT)
        for i in range(3):
            m.span((s * 27, 130 + i * 18, -86), (s * 27, 138 + i * 18, -140), 4, 10, BLUE, 1)
            m.span((s * 27, 138 + i * 18, -140), (s * 27, 151 + i * 18, -190), 4, 10, BLUE, 1)
        m.axle(s * 9, 115, -37, 43, 7, BRASS, end=GOLD)
        m.axle(s * 9, 158, -37, 20, 7, BONE, taper=.18)
    return m


def bolt():
    m = Part()
    m.box((0, -8, 14), (86, 59, 15), STEEL, 3)
    m.span((-35, -7, 13), (-82, -4, 18), 13, 13, SILVER, 3)
    m.box((-86, -5, 19), (36, 22, 21), INK, 5)
    m.box((-89, -6, 28), (21, 11, 6), VERMILION, 2)
    m.box((40, -8, 15), (9, 35, 7), BONE, 2)
    for i in range(3):
        m.box((-99 + i * 9, -15, 17), (4, 4, 15), BLUE, 1)
    return m


def parts():
    return [("TridentFrame", body()), ("TridentMagazine", magazine()), ("TridentBolt", bolt())]
