"""HAMMER. Industrial single-charge launcher with a sliding barrel and a bright capsule."""
from math import cos, sin, tau
from arsenal import Part, INK, RUBBER, DARK, STEEL, GUN, SILVER, IVORY, GOLD
from kit import screw, trigger, sleeve, handle

ASPHALT = "292d39"
BLACK = "191c26"
PRIMER = "736152"
EMBER = "df4825"
RUST = "8f341e"
PUNCH = "ff7025"
CAUTION = "ffce3b"
HAZE = "ffe7a4"
RED = "ee283c"
ICE = "46fdf3"


def frame():
    m = Part()
    handle(m, PRIMER, BLACK, EMBER)
    trigger(m, CAUTION, STEEL)
    # Shock pad and short recoil buffer, with opposing side struts.
    m.box((0, -220, -36), (68, 34, 157), RUBBER, 10, (-6, 0, 0))
    m.box((0, -199, -37), (61, 19, 151), RUST, 6, (-6, 0, 0))
    m.axle(0, -199, 1, 142, 32, GUN, sides=14)
    m.axle(0, -203, 1, 53, 38, ASPHALT, sides=14)
    for i in range(5):
        m.axle(0, -147 + i * 14, 1, 6, 36, BLACK, sides=14)
    for s in (-1, 1):
        m.span((s * 16, -208, -89), (s * 16, -69, -25), 18, 26, EMBER, 5)
        m.span((s * 21, -193, -72), (s * 21, -80, -20), 8, 8, CAUTION, 2)
        screw(m, s * 31, -194, -61, 7)
    m.shell([(-109, 2, 70, 70, 13), (-77, 5, 103, 99, 18),
             (17, 7, 107, 111, 21), (83, 6, 110, 117, 18),
             (110, 5, 102, 106, 17)], ASPHALT)
    m.box((0, 55, -34), (93, 88, 31), BLACK, 7)
    m.axle(0, 83, 5, 27, 62, GUN, sides=16, end=INK)
    m.axle(0, 90, 5, 11, 64, RUST, sides=16)
    m.axle(0, -113, 1, 21, 43, PRIMER, sides=14)
    m.box((0, -73, 34), (82, 41, 52), EMBER, 9)
    m.box((0, -93, 38), (62, 11, 34), BLACK, 4)
    for i in range(4):
        m.box((-20 + i * 13, -99, 39), (7, 4, 17), CAUTION, .8, (0, -22, 0))
    m.box((0, 164, 64), (43, 309, 13), DARK, 3)
    m.box((0, 163, -53), (40, 260, 11), GUN, 2)
    for s in (-1, 1):
        m.plate(s * 53, 7, [(-73, 31), (-36, 52), (53, 50),
                             (83, 9), (57, -38), (-42, -31), (-70, -9)], EMBER)
        m.plate(s * 57, 6, [(-57, 18), (-27, 35), (45, 37),
                             (66, 10), (34, -26), (-36, -18)], RUST)
        m.box((s * 61, 4, 6), (9, 65, 26), INK, 4)
        for i in range(4):
            m.box((s * 66, -17 + 14 * i, 6), (3, 8, 19), CAUTION, .8, (-23, 0, 0))
        screw(m, s * 58, 45, -19, 7)
        screw(m, s * 57, -32, 25, 5)
        m.box((s * 43, 59, -35), (18, 41, 16), CAUTION, 4)
    # Open launcher ladder. The middle slot remains clear under the HUD dot.
    m.box((0, -5, 66), (79, 45, 26), STEEL, 6)
    m.box((0, -3, 78), (68, 31, 16), BLACK, 4)
    for s in (-1, 1):
        m.box((s * 29, -7, 103), (15, 20, 52), PRIMER, 4)
        m.box((s * 29, -7, 125), (18, 23, 9), CAUTION, 2)
        for i, size in enumerate((16, 11, 18)):
            m.box((s * 25, -19, 91 + i * 12), (size, 5, 4), IVORY, 1)
    return m


def barrel():
    m = Part()
    # Entire barrel runs forward as a unit. The front opening and the
    # chamber behind the charge remain hollow throughout the reload.
    sleeve(m, 0, 112, 5, 135, 49, 32, STEEL, GUN, 16)
    sleeve(m, 0, 115, 5, 24, 55, 33, ASPHALT, SILVER, 16)
    sleeve(m, 0, 135, 5, 13, 54, 33, CAUTION, EMBER, 16)
    sleeve(m, 0, 236, 5, 174, 45, 32, DARK, GUN, 16)
    for s in (-1, 1):
        m.plate(s * 49, 9, [(148, 29), (213, 34), (257, 12),
                             (239, -17), (156, -21)], EMBER)
        for i in range(4):
            m.box((s * 54, 165 + i * 20, 7), (4, 12, 24), INK, 2, (19, 0, 0))
        screw(m, s * 50, 242, 8)
    m.box((0, 310, -50), (74, 139, 34), BLACK, 7)
    for i in range(8):
        m.box((0, 255 + i * 15, -56), (78, 8, 31), PRIMER, 2)
    m.box((0, 340, 55), (48, 84, 16), RUST, 4)
    for i in range(4):
        sleeve(m, 0, 265 + 26 * i, 5, 9, 48, 33, DARK if i % 2 else GUN, STEEL, 16)
    sleeve(m, 0, 370, 5, 77, 58, 32, EMBER, RUST, 16)
    sleeve(m, 0, 381, 5, 24, 61, 33, ASPHALT, STEEL, 16)
    sleeve(m, 0, 421, 5, 13, 61, 33, CAUTION, CAUTION, 16)
    sleeve(m, 0, 440, 5, 42, 66, 32, BLACK, GUN, 16)
    sleeve(m, 0, 465, 5, 20, 57, 33, PRIMER, EMBER, 16)
    sleeve(m, 0, 482, 5, 22, 45, 33, STEEL, SILVER, 16)
    for i in range(8):
        a = i * tau / 8
        m.axle(54 * cos(a), 477, 5 + 54 * sin(a), 11, 5, RUBBER, sides=8)
        m.axle(58 * cos(a), 441, 5 + 58 * sin(a), 30, 11, ASPHALT, sides=8)
    m.box((0, 391, 73), (38, 42, 25), DARK, 5)
    m.box((0, 391, 89), (18, 22, 28), STEEL, 3)
    m.box((0, 391, 106), (9, 13, 13), ICE, 1)
    for s in (-1, 1):
        m.span((s * 13, 391, 79), (s * 27, 391, 110), 9, 16, GUN, 2)
    return m


def charge():
    m = Part()
    m.axle(0, 111, 5, 94, 29, PRIMER, sides=14)
    m.axle(0, 111, 5, 14, 31, GOLD, sides=14)
    m.axle(0, 109, 5, 4, 17, BLACK, sides=14)
    m.axle(0, 108, 5, 3, 10, ICE, sides=14)
    m.axle(0, 125, 5, 53, 30, RED, sides=14)
    for i in range(3):
        m.axle(0, 139 + i * 11, 5, 4, 31, HAZE, sides=14)
    m.axle(0, 181, 5, 21, 31, ASPHALT, sides=14)
    m.axle(0, 194, 5, 12, 30, ICE, sides=14)
    m.axle(0, 206, 5, 29, 30, PUNCH, sides=14, taper=.37)
    m.axle(0, 235, 5, 5, 11, CAUTION, sides=10)
    return m


def parts():
    return [("HammerFrame", frame()), ("HammerMagazine", charge()), ("HammerBolt", barrel())]
