"""BOLT. A yellow compound bow with swept limbs, a moving string and a removable quarrel."""
from math import cos, sin, tau
from arsenal import Part, INK, RUBBER, DARK, STEEL, GUN, SILVER, GOLD
from kit import handle, trigger, screw

CARBON = "272333"
INDIGO = "403271"
IRIS = "7053c3"
LAVENDER = "b3afff"
OCHRE = "ca6b20"
SAFFRON = "ffbc34"
GLINT = "ffe18e"
FIBRE = "21e7de"


def bow():
    m = Part()
    handle(m, INDIGO, CARBON, SAFFRON)
    trigger(m, SAFFRON)
    # A compact braced stock and open cheek rail.
    m.box((0, -235, -34), (47, 21, 129), CARBON, 6, (6, 0, 0))
    m.box((0, -224, -36), (49, 18, 123), OCHRE, 6, (6, 0, 0))
    m.span((0, -218, -78), (0, -64, -21), 22, 23, INDIGO, 5)
    m.span((0, -212, -60), (0, -107, -13), 16, 10, IRIS, 3)
    m.span((0, -221, 12), (0, -47, -3), 41, 32, DARK, 7)
    m.box((0, -178, 23), (49, 105, 26), IRIS, 6, (-4, 0, 0))
    for i in range(5):
        y = -214 + i * 17
        m.box((0, y, 39 - i * 1.2), (36, 8, 4), INDIGO, 1, (-4, 0, 0))
    for s in (-1, 1):
        m.span((s * 13, -187, 41), (0, -165, 40), 4, 4, GLINT, 1)
    m.shell([(-96, 0, 51, 51, 11), (-63, -3, 70, 70, 13),
             (39, -4, 74, 76, 11), (98, -6, 67, 74, 10), (154, -4, 60, 53, 10)], CARBON)
    m.box((0, 287, 3), (44, 437, 36), INDIGO, 6)
    m.box((0, 285, 22), (54, 411, 13), GUN, 3)
    m.box((0, 282, 29), (16, 434, 7), CARBON, 2)
    m.box((0, 281, -19), (52, 303, 22), OCHRE, 5)
    m.shell([(212, -30, 43, 41, 9), (259, -39, 73, 71, 13),
             (342, -39, 75, 66, 14), (390, -19, 53, 32, 7)], INDIGO)
    for i in range(7):
        m.box((0, 260 + i * 14, -63), (71, 9, 21), CARBON, 2)
    for s in (-1, 1):
        m.plate(s * 35, 7, [(-73, 10), (-45, 28), (50, 26), (103, 1),
                             (63, -22), (-16, -25)], SAFFRON)
        m.plate(s * 39, 5, [(-32, 15), (43, 15), (75, 0), (23, -10)], INDIGO)
        m.plate(s * 42, 3, [(-12, 9), (31, 8), (51, 0), (19, 2)], FIBRE)
        screw(m, s * 38, -41, 6)
        screw(m, s * 37, 61, -8)
        m.box((s * 24, 288, 30), (8, 411, 9), SILVER, 2)
        m.span((s * 22, 90, -16), (s * 27, 207, 10), 12, 11, IRIS, 3)
        m.plate(s * 34, 8, [(250, -20), (317, -7), (374, -12),
                              (337, -39), (269, -47)], SAFFRON)
        for i in range(4):
            m.box((s * 39, 276 + i * 15, -28 + i * 3), (4, 9, 20), OCHRE, 1, (-20, 0, 0))
    m.box((0, -36, 36), (41, 101, 17), IRIS, 4)
    m.box((0, -90, 12), (40, 14, 33), STEEL, 4)
    for s in (-1, 1):
        m.span((s * 14, -98, 21), (0, -98, 8), 5, 6, SAFFRON, 1)
    # Side-mounted post supports straddle the arrow slot.
    m.box((0, -36, 50), (36, 22, 18), INK, 4)
    for s in (-1, 1):
        m.box((s * 18, -36, 69), (11, 23, 24), GUN, 3)
        m.axle(s * 18, -50, 76, 4, 3, FIBRE, sides=8)
        m.span((s * 38, 435, 8), (s * 32, 435, 64), 13, 19, INDIGO, 3)
        m.span((s * 32, 435, 64), (s * 17, 435, 74), 10, 13, IRIS, 2)
    m.box((0, 435, 73), (44, 14, 7), STEEL, 2)
    m.box((0, 435, 79), (8, 11, 11), FIBRE, 2)
    m.box((0, 467, 0), (137, 83, 47), STEEL, 10)
    m.box((0, 484, -9), (104, 49, 54), INDIGO, 10)
    # Paired narrow limbs sweep back from the rail into axle housings.
    for s in (-1, 1):
        def at(x, y, z):
            return (s * x, y, z)
        for z in (-16, 12):
            m.span(at(39, 455, z), at(135, 502, z + 5), 56, 22, IRIS, 5, .82)
            m.span(at(122, 500, z + 5), at(242, 462, z + 9), 43, 19, CARBON, 4, .94)
            m.span(at(233, 466, z + 9), at(337, 360, z + 19), 39, 18, CARBON, 4, .70)
            m.span(at(131, 505, z + 13), at(229, 473, z + 17), 27, 6, SAFFRON, 1, .77)
            m.span(at(232, 470, z + 17), at(322, 379, z + 26), 22, 5, OCHRE, 1, .63)
        m.box(at(125, 495, 6), (64, 62, 61), SAFFRON, 8, (0, 0, s * 13))
        m.box(at(240, 460, 8), (41, 46, 58), INDIGO, 7, (0, 0, s * 28))
        m.rod(at(125, 495, 33), at(125, 495, 43), 18, GUN, sides=10)
        m.rod(at(125, 495, 43), at(125, 495, 48), 9, INK, sides=6)
        # Compound wheel, rim stripe, exposed radial bolts and under-cable.
        for bottom, top, radius, tint in [(-14, 29, 34, STEEL), (24, 32, 45, CARBON),
                                          (32, 41, 38, SAFFRON), (41, 48, 44, INDIGO),
                                          (47, 51, 31, GUN), (50, 56, 16, INK), (56, 61, 10, FIBRE)]:
            m.rod(at(333, 349, bottom), at(333, 349, top), radius, tint, sides=14)
        for j in range(6):
            a = tau * j / 6
            x, y = 333 + cos(a) * 23, 349 + sin(a) * 23
            m.rod(at(x, y, 50), at(x, y, 55), 4, DARK, sides=6)
        m.rod(at(333, 348, 1), at(47, 459, -16), 3.4, RUBBER, sides=7)
    return m


def string():
    m = Part()
    for s in (-1, 1):
        m.rod((s * 333, 349, 37), (s * 4, 80, 37), 3.0, LAVENDER, sides=7)
        m.rod((s * 75, 138, 37), (s * 4, 80, 37), 4.0, CARBON, sides=7)
        m.rod((s * 50, 118, 37), (s * 34, 105, 37), 4.6, FIBRE, sides=7)
    m.box((0, 77, 37), (29, 14, 15), GOLD, 3)
    return m


def quarrel():
    m = Part()
    m.axle(0, 84, 40, 434, 7.5, FIBRE, sides=10)
    m.axle(0, 81, 40, 33, 10, INDIGO, sides=10)
    for s in (-1, 1):
        m.span((s * 5, 100, 40), (s * 13, 156, 47), 13, 6, IRIS, 1, .55)
        m.span((s * 10, 101, 42), (s * 17, 145, 47), 4, 5, GLINT, 1, .54)
        m.span((s * 9, 505, 40), (s * 22, 482, 40), 11, 9, SILVER, 1, .42)
    m.axle(0, 491, 40, 30, 10, OCHRE, sides=10)
    m.axle(0, 515, 40, 68, 17, SILVER, sides=6, taper=.04)
    m.axle(0, 514, 40, 8, 18, SAFFRON, sides=6)
    return m


def parts():
    return [("BoltFrame", bow()), ("BoltMagazine", quarrel()), ("BoltBolt", string())]
