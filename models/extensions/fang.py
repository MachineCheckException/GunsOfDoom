"""FANG. Long semi-automatic rifle with a ring sight and swept ivory cheekpiece."""
from arsenal import Part, INK, RUBBER, DARK, STEEL, GUN, SILVER, IVORY, BONE, GOLD, BRASS
from kit import screw, trigger, sleeve, handle

BLACK = "211e2c"
PLUM = "4f2035"
MERLOT = "831d3d"
SCARLET = "c5304a"
PINK = "ff6772"
PEARL = "e8dcc5"
PIN = "a6ff61"


def body():
    m = Part()
    handle(m, PLUM, BLACK, SCARLET)
    trigger(m, PINK)
    # A high, swept comb above a deep thumbhole stock.
    m.box((0, -289, -36), (59, 23, 159), RUBBER, 6, (-7, 0, 0))
    m.box((0, -274, -36), (57, 14, 156), MERLOT, 4, (-7, 0, 0))
    m.plate(0, 48, [(-278, 19), (-168, 19), (-134, -3), (-236, -32), (-268, -96)], BLACK)
    m.span((0, -258, -93), (0, -61, -124), 33, 22, PLUM, 6)
    m.span((0, -248, -84), (0, -95, -108), 28, 12, PEARL, 3)
    m.span((0, -91, -118), (0, -33, -82), 39, 38, BLACK, 6)
    m.shell([(-283, 25, 55, 38, 9), (-248, 32, 63, 42, 10),
             (-181, 30, 60, 42, 8), (-117, 18, 54, 51, 10),
             (-64, 1, 49, 48, 9)], MERLOT)
    m.box((0, -217, 46), (61, 110, 23), PEARL, 6)
    m.box((0, -216, 55), (48, 101, 11), BLACK, 3)
    for y in range(-250, -171, 13):
        m.box((0, y, 61), (42, 5, 4), PLUM, 1)
    for s in (-1, 1):
        m.plate(s * 30, 4, [(-266, 24), (-242, 40), (-166, 39),
                             (-116, 10), (-181, 12)], SCARLET)
        m.plate(s * 33, 3, [(-231, 30), (-161, 30), (-187, 19)], PEARL)
        screw(m, s * 27, -258, -7, 6, IVORY)
        screw(m, s * 24, -77, -106)
    # Receiver and short curved 12-round box.
    m.shell([(-103, 1, 60, 56, 8), (-58, 0, 70, 76, 11),
             (69, -1, 71, 79, 10), (107, -5, 68, 87, 11),
             (188, -7, 67, 87, 11), (225, 0, 62, 70, 10)], BLACK)
    m.box((0, 138, -47), (74, 105, 37), DARK, 6, (6, 0, 0))
    m.axle(0, -108, 16, 317, 24, STEEL, sides=12)
    m.axle(0, -109, 16, 15, 25, PLUM, sides=12)
    m.box((0, 72, 39), (46, 247, 17), RUBBER, 4)
    for s in (-1, 1):
        m.plate(s * 33, 9, [(-68, 23), (-27, 38), (188, 29), (211, 7),
                              (164, -29), (60, -26), (-54, -13)], MERLOT)
        m.plate(s * 39, 5, [(-45, 28), (67, 28), (44, 2), (-61, 3)], INK)
        m.plate(s * 39, 6, [(60, 3), (83, 27), (178, 21),
                              (145, -19), (89, -23)], SCARLET)
        for i in range(3):
            y = 93 + 22 * i
            m.plate(s * 43, 3, [(y, 14), (y + 13, 14), (y - 11, -11 + i * 4)], PEARL)
        m.box((s * 37, 5, -17), (8, 29, 11), PINK, 2, (24, 0, 0))
        screw(m, s * 40, -41, -6)
        screw(m, s * 39, 143, -37)
    # Receiver-mounted peep sight. The reticle looks through open geometry.
    m.box((0, 9, 55), (48, 124, 26), PLUM, 6)
    m.box((0, 6, 66), (38, 124, 10), SCARLET, 3)
    for y in (-37, 42):
        m.box((0, y, 77), (25, 24, 28), INK, 4)
        sleeve(m, 0, y - 10, 106, 20, 32, 23, STEEL, GUN, 16)
    sleeve(m, 0, -60, 106, 11, 33, 23, BLACK, PEARL, 16)
    sleeve(m, 0, -62, 106, 3, 32, 29, PEARL, PEARL, 16)
    sleeve(m, 0, -49, 106, 7, 34, 24, SCARLET, SCARLET, 16)
    for s in (-1, 1):
        m.span((s * 27, -34, 109), (s * 27, 45, 109), 9, 19, BLACK, 2)
        m.rod((s * 24, -7, 106), (s * 44, -7, 106), 13, PLUM, 10)
        screw(m, s * 44, -7, 106, 8, PEARL)
        m.axle(s * 28, -63, 106, 4, 2.4, PINK, sides=8)
    # Slender forward handguard and arrowhead gas cover.
    m.axle(0, 166, 6, 574, 17, STEEL, sides=14)
    m.shell([(189, -2, 68, 84, 15), (245, -8, 74, 91, 13),
             (366, -6, 73, 83, 15), (465, 2, 59, 63, 10),
             (493, 7, 48, 43, 11)], PLUM)
    m.box((0, 305, -54), (67, 124, 34), RUBBER, 8)
    m.box((0, 340, 34), (31, 266, 14), STEEL, 3)
    for i in range(12):
        m.box((0, 210 + 21 * i, 42), (34, 11, 9), GUN, 2)
    for s in (-1, 1):
        m.plate(s * 34, 8, [(201, 22), (245, 33), (374, 32),
                              (470, 21), (427, -6), (276, -32), (226, -31)], SCARLET)
        m.plate(s * 39, 5, [(237, 18), (438, 17), (390, -1), (270, -14)], PEARL)
        for i in range(6):
            m.box((s * 42, 276 + 19 * i, 5 + i), (4, 9, 14 - i), BLACK, 1, (-22, 0, 0))
    m.axle(0, 480, 6, 59, 23, INK, sides=12)
    m.axle(0, 487, 6, 12, 25, SCARLET, sides=12)
    m.box((0, 511, 51), (19, 27, 65), BLACK, 5)
    m.box((0, 511, 85), (8, 12, 14), PIN, 2)
    for s in (-1, 1):
        m.span((s * 9, 511, 63), (s * 19, 511, 89), 8, 13, GUN, 2)
    m.axle(0, 630, 6, 18, 20, MERLOT, sides=14)
    m.axle(0, 654, 6, 53, 21, GUN, sides=14, end=INK)
    sleeve(m, 0, 696, 6, 66, 27, 13, BLACK, SILVER, 14)
    sleeve(m, 0, 754, 6, 13, 28, 13, MERLOT, SCARLET, 14)
    for s in (-1, 1):
        for i in range(3):
            m.box((s * 26, 703 + i * 18, 6), (4, 11, 18), STEEL, 1, (15, 0, 0))
    return m


def magazine():
    m = Part()
    m.plate(0, 47, [(103, -38), (181, -40), (189, -123),
                    (181, -142), (118, -151), (106, -143)], GUN)
    m.box((0, 149, -140), (54, 91, 20), RUBBER, 4, (6, 0, 0))
    m.box((0, 148, -133), (56, 88, 6), SCARLET, 1, (6, 0, 0))
    for s in (-1, 1):
        m.box((s * 23, 143, -103), (6, 61, 53), STEEL, 2, (6, 0, 0))
        for i in range(4):
            m.box((s * 26, 121 + 15 * i, -102), (4, 6, 41), BLACK, 1, (8, 0, 0))
        m.axle(s * 8, 106, -40, 50, 7, BRASS)
        m.axle(s * 8, 156, -40, 23, 7, GOLD, taper=.18)
    return m


def bolt():
    m = Part()
    m.box((0, 12, 16), (87, 71, 17), GUN, 4)
    m.box((-46, 8, 12), (16, 48, 19), BLACK, 3)
    m.span((-41, 5, 15), (-92, -25, -9), 14, 15, GUN, 4)
    m.axle(-96, -41, -11, 32, 16, STEEL, sides=10)
    m.axle(-96, -46, -11, 13, 17, MERLOT, sides=10)
    m.axle(-96, -49, -11, 5, 12, PEARL, sides=10)
    m.axle(-96, -51, -11, 4, 8, DARK, sides=10)
    m.box((41, 18, 19), (6, 43, 7), SILVER, 1)
    return m


def parts():
    return [("FangFrame", body()), ("FangMagazine", magazine()), ("FangBolt", bolt())]
