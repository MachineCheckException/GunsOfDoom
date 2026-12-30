"""DOUBLE. Short, hinged side-by-side with walnut furniture and brass engraving."""
from arsenal import Part, INK, RUBBER, DARK, STEEL, GUN, SILVER, IVORY, GOLD, BRASS
from kit import screw, trigger, sleeve

TIMBER = "47212d"
WALNUT = "9b4935"
CHERRY = "bc6340"
BRONZE = "a56531"
BORDER = "f1c05d"
BROWN = "684029"
BLUED = "25434d"
STRIPE = "62959a"
RED = "e03731"


def stock():
    m = Part()
    trigger(m, GOLD, BRONZE)
    # A cut-down, swept stock. Staggered grain follows its changing section.
    m.plate(0, 40, [(-73, 16), (-32, 24), (28, -24), (1, -87), (-20, -138),
                    (-69, -165), (-126, -139), (-92, -98), (-67, -51)], TIMBER)
    m.span((0, -89, -155), (0, -109, -133), 57, 78, RUBBER, 7)
    m.span((0, -81, -150), (0, -96, -131), 55, 81, BRONZE, 7)
    for s in (-1, 1):
        m.plate(s * 22, 8, [(-70, -21), (-31, -13), (2, -40), (-11, -99),
                               (-38, -136), (-75, -153), (-107, -127),
                               (-76, -87), (-65, -44)], WALNUT)
        for i in range(4):
            m.span((s * 26, -48 + i * 10, -52), (s * 26, -68 + i * 12, -112),
                   2, 4, CHERRY if i % 2 else TIMBER, 1, .52)
        screw(m, s * 27, -68, -126, 6, BRASS)
    m.shell([(-87, -7, 42, 42, 9), (-63, -3, 60, 53, 12),
             (-10, -1, 83, 68, 11), (56, -5, 95, 78, 13),
             (99, -3, 97, 77, 12)], BLUED)
    m.box((0, 91, 0), (105, 23, 79), BRONZE, 10)
    m.box((0, 100, -34), (93, 56, 22), BROWN, 6)
    m.rod((-56, 113, -34), (56, 113, -34), 14, BORDER, 14)
    m.box((0, -88, -7), (35, 7, 34), BRONZE, 3)
    m.box((0, -91, -7), (30, 5, 29), DARK, 3)
    for sign in (-1, 1):
        m.span((0, -95, 4), (sign * 10, -95, -7), 3, 3, BORDER, .7)
        m.span((0, -95, -18), (sign * 10, -95, -7), 3, 3, BORDER, .7)
    m.axle(0, -96, -7, 4, 4, GUN, sides=8)
    # Twin hammers and a central top lever, deliberately visible while aiming.
    m.axle(0, -52, 27, 128, 12, STEEL, sides=8)
    m.span((0, 43, 36), (0, -27, 39), 11, 12, GUN, 2, 1.5)
    m.box((0, -30, 39), (21, 21, 11), BRASS, 3)
    for s in (-1, 1):
        m.plate(s * 27, 11, [(-46, 11), (-37, 32), (-23, 45),
                              (-11, 43), (-8, 24), (9, 15)], BRONZE)
        m.box((s * 27, -26, 42), (16, 23, 9), BORDER, 2, (17, 0, 0))
        m.box((s * 17, 80, 38), (17, 18, 12), BLUED, 3)
        m.axle(s * 17, 69, 40, 4, 3.2, IVORY, sides=8)
        m.plate(s * 44, 8, [(-41, 12), (-3, 24), (67, 25), (85, 11),
                               (84, -25), (24, -31), (-17, -23)], BRONZE)
        m.plate(s * 48, 4, [(-26, 9), (3, 18), (62, 18), (75, 4),
                               (65, -17), (8, -20), (-12, -14)], DARK)
        # Inlaid diamonds and a small sunburst around the hinge.
        for center, size in [(4, 7), (28, 15), (53, 7)]:
            for d in (-1, 1):
                m.span((s * 51, center - size, -1), (s * 51, center, d * size * .72 - 1), 2, 3, BORDER, .45)
                m.span((s * 51, center, d * size * .72 - 1), (s * 51, center + size, -1), 2, 3, BORDER, .45)
        screw(m, s * 51, 28, -1, 6, BRASS)
        screw(m, s * 56, 113, -34, 9, GUN)
    return m


def barrels():
    m = Part()
    for sign in (-1, 1):
        x = sign * 24
        sleeve(m, x, 107, 5, 88, 25, 16, STRIPE, BORDER, 14)
        m.axle(x, 189, 5, 45, 24, BLUED, sides=14, taper=.87)
        m.axle(x, 220, 5, 236, 21, BLUED, sides=14, end=INK)
        sleeve(m, x, 427, 5, 49, 22, 14, GUN, SILVER, 14)
        sleeve(m, x, 469, 5, 11, 23, 14, BRONZE, BORDER, 14)
        for y in (136, 176, 397, 421):
            m.axle(x, y, 5, 6, 26 if y < 190 else 22, BRONZE, sides=14)
        m.span((x + sign * 11, 220, 20), (x + sign * 10, 394, 20), 8, 5, STRIPE, 1, .8)
    m.box((0, 284, 23), (20, 349, 10), STEEL, 2)
    for i in range(16):
        m.box((0, 127 + 19 * i, 29), (14, 11, 4), RUBBER, 1)
    m.box((0, 428, 32), (18, 37, 12), BLUED, 3)
    m.axle(0, 419, 42, 21, 6, GOLD, sides=10)
    # Separate wooden forend, following the barrel hinge during reload.
    m.shell([(147, -26, 75, 29, 8), (209, -34, 84, 52, 11),
             (253, -37, 80, 68, 12), (343, -38, 77, 66, 12),
             (382, -24, 71, 33, 10)], WALNUT)
    m.box((0, 309, -62), (68, 101, 19), TIMBER, 6)
    for s in (-1, 1):
        m.plate(s * 40, 7, [(185, -22), (245, -9), (342, -13),
                               (365, -26), (316, -53), (209, -43)], TIMBER)
        for i in range(8):
            m.box((s * 44, 221 + i * 16, -29), (4, 9, 24), CHERRY, 1, (-20, 0, 0))
        screw(m, s * 44, 207, -29)
    return m


def cartridges():
    m = Part()
    for x in (-24, 24):
        m.axle(x, 107, 5, 76, 15, RED, sides=14)
        m.axle(x, 104, 5, 14, 15.6, BRASS, sides=14)
        m.axle(x, 102, 5, 5, 17.8, BORDER, sides=14)
        m.axle(x, 100, 5, 3, 7, BRONZE, sides=10)
        m.axle(x, 99, 5, 3, 4, SILVER, sides=10)
        for y in (122, 128, 173):
            m.axle(x, y, 5, 3, 15.4, IVORY, sides=12)
    return m


def parts():
    return [("DoubleFrame", stock()), ("DoubleMagazine", cartridges()), ("DoubleBolt", barrels())]
