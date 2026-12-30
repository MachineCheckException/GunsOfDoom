"""TWIN. Paired, mirrored match pistols with independently moving slides and magazines."""
from arsenal import Part, INK, RUBBER, DARK, STEEL, GUN, SILVER, BONE, IVORY, GOLD, BRASS
from kit import handle, trigger, screw, sleeve

SPACE = 125
PLUM = "362148"
VIOLET = "984bd8"
ORCHID = "ff71cb"
AUBURN = "662937"
CORAL = "f75937"
SUN = "ffc646"
OPAL = "d1f6fa"


def frame(base, paint, stripe):
    m = Part()
    handle(m, base, RUBBER, paint)
    trigger(m, stripe, STEEL)
    # A scalloped front strap and a slim compensator below the fixed barrel.
    m.shell([(-64, -14, 43, 21, 6), (-39, -18, 59, 35, 7),
             (44, -15, 54, 35, 7), (84, -20, 52, 36, 7),
             (123, -18, 47, 28, 8), (140, -16, 43, 22, 6)], base)
    m.axle(0, 89, -18, 45, 13, DARK, sides=12)
    m.axle(0, 133, -18, 12, 12, SILVER, sides=12)
    m.axle(0, 110, 12, 40, 16, STEEL, sides=12, end=INK)
    sleeve(m, 0, 148, 12, 23, 18, 9, GUN, stripe, 12)
    for s in (-1, 1):
        m.plate(s * 26, 5, [(-42, -7), (113, -7), (93, -20), (17, -31), (-25, -23)], paint)
        m.box((s * 28, -11, -18), (6, 25, 10), DARK, 2)
        m.box((s * 29, 59, -14), (3, 42, 4), stripe, .8)
        m.box((s * 24, 108, -26), (3, 25, 6), OPAL, .8, (8, 0, 0))
        screw(m, s * 30, 26, -18, 4)
    return m


def magazine(base, paint, stripe):
    m = Part()
    angle = (-14, 0, 0)
    m.box((0, -31, -104), (32, 38, 135), GUN, 4, angle)
    m.box((0, -44, -160), (39, 51, 22), base, 5, angle)
    m.box((0, -48, -170), (47, 58, 14), paint, 3, angle)
    m.box((0, -49, -168), (49, 59, 5), stripe, 1, angle)
    for s in (-1, 1):
        m.axle(s * 7, -29, -33, 25, 6, BRASS)
        m.axle(s * 7, -4, -33, 10, 6, GOLD, taper=.3)
        for i in range(3):
            m.box((s * 16, -24 - i * 6, -68 - i * 25), (3, 17, 7), DARK, 1, angle)
    return m


def slide(base, paint, stripe, hand):
    m = Part()
    m.shell([(-69, 13, 43, 36, 9), (-54, 14, 58, 43, 7),
             (58, 14, 58, 43, 7), (128, 10, 52, 39, 8),
             (150, 8, 44, 34, 7)], OPAL)
    m.box((0, -13, 32), (41, 106, 13), base, 4)
    m.box((0, 7, 37), (29, 51, 7), GUN, 2)
    m.box((0, 76, 30), (34, 66, 12), paint, 3)
    for s in (-1, 1):
        m.plate(s * 28, 4, [(-58, 23), (36, 30), (120, 21), (115, 8),
                             (46, 1), (-54, 4)], paint)
        m.plate(s * 30, 3, [(-44, 23), (25, 24), (-2, 9), (-53, 10)], base)
        for i in range(3):
            m.box((s * 32, -40 + i * 14, 17), (3, 6, 13), stripe, .8, (-24, 0, 0))
        m.plate(s * 31, 2, [(39, 20), (100, 17), (59, 10)], OPAL)
        m.box((s * 15, -45, 42), (10, 23, 14), DARK, 2)
        m.axle(s * 15, -59, 44, 4, 3, stripe, sides=8)
    m.box((0, 124, 32), (13, 20, 14), DARK, 2)
    m.box((0, 122, 42), (7, 12, 9), stripe, 1)
    for i in range(4):
        m.box((0, 52 + i * 15, 37), (21, 7, 4), INK, 1)
    # Mirror the maker's divided lightning icon on the rear caps.
    m.box((0, -67, 14), (43, 13, 33), base, 5)
    m.box((0, -73, 14), (35, 7, 27), paint, 3)
    m.span((hand * 9, -77, 24), (0, -77, 13), 4, 5, OPAL, 1)
    m.span((0, -77, 13), (-hand * 9, -77, 24), 4, 5, stripe, 1)
    m.box((0, -77, 9), (5, 3, 8), OPAL, 1)
    return m


def parts():
    for name, hand, colors in [("Right", 1, (PLUM, VIOLET, ORCHID)), ("Left", -1, (AUBURN, CORAL, SUN))]:
        for label, item in [("Frame", frame(*colors)), ("Magazine", magazine(*colors)),
                            ("Bolt", slide(*colors, hand))]:
            for vertex in item.vertices:
                vertex.x += hand * SPACE
            yield ("Twin" + name + label, item)
