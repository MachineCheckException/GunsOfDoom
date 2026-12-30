"""WHISPER. Compact suppressed carbine with an inset wire stock and canted magazine."""
from arsenal import Part, INK, RUBBER, DARK, STEEL, GUN, SILVER, GOLD, BRASS
from kit import screw, trigger, sleeve, handle, irons

PINE = "123632"
MOSS = "316252"
SAGE = "69a482"
CELADON = "a2d4a0"
AQUA = "47ebc7"
DUST = "c1b481"
INKWELL = "121e27"


def body():
    m = Part()
    handle(m, MOSS, RUBBER, SAGE)
    trigger(m, AQUA)
    # A light sliding wire stock with two separate tubes and a folded shoulder plate.
    m.box((0, -184, -42), (48, 18, 123), INKWELL, 6, (6, 0, 0))
    m.box((0, -174, -44), (50, 15, 103), MOSS, 5, (6, 0, 0))
    for s in (-1, 1):
        m.axle(s * 21, -178, 1, 140, 8, GUN)
        m.span((s * 18, -167, -83), (s * 21, -84, 0), 12, 12, PINE, 3)
        m.axle(s * 21, -121, 1, 50, 12, MOSS)
        m.axle(s * 21, -111, 1, 5, 13, CELADON)
        screw(m, s * 25, -175, -68, 5)
    m.box((0, -151, 3), (49, 56, 27), PINE, 6)
    # Stepped, enclosing receiver and a low sliding top action.
    m.shell([(-87, 0, 51, 53, 10), (-68, 0, 68, 71, 13),
             (78, -2, 71, 74, 14), (141, -7, 74, 86, 15),
             (186, -1, 68, 72, 11), (218, 1, 57, 57, 9)], PINE)
    m.box((0, 62, 33), (59, 254, 21), MOSS, 6)
    m.box((0, -76, 0), (57, 27, 55), MOSS, 8)
    m.box((0, -87, 0), (43, 9, 41), RUBBER, 4)
    for i, size in enumerate((13, 23, 31, 23, 13)):
        m.box((-14 + 7 * i, -92, 0), (3, 5, size), AQUA if i == 2 else SAGE, 1)
    m.box((0, 121, -47), (55, 75, 43), MOSS, 8, (11, 0, 0))
    m.box((0, 124, -64), (58, 76, 13), INKWELL, 3, (11, 0, 0))
    m.box((0, 126, -61), (61, 71, 6), CELADON, 2, (11, 0, 0))
    for s in (-1, 1):
        m.plate(s * 34, 6, [(-60, 19), (-32, 32), (61, 32), (83, 12),
                             (68, -14), (-28, -22), (-61, -9)], MOSS)
        m.box((s * 36, 7, 14), (6, 95, 18), INK, 3)
        m.plate(s * 34, 8, [(71, 28), (174, 28), (192, 7), (150, -31), (88, -27)], SAGE)
        m.plate(s * 38, 4, [(81, 19), (167, 19), (149, 2), (89, -15)], PINE)
        # A low-profile waveform repeated at the back cap.
        for i, size in enumerate((8, 14, 22, 14, 8)):
            m.box((s * 41, 96 + 9 * i, 4 + 1.4 * i), (2, 5, size), AQUA if i == 2 else CELADON, .6)
        screw(m, s * 37, 46, -11, 4)
        screw(m, s * 38, 150, -12, 5, DUST)
        m.box((s * 40, -26, -8), (9, 26, 9), DUST, 2, (13, 0, 0))
    # Foreguard wraps the rear third of the integrated can. No sharp exposed barrel.
    m.axle(0, 182, 4, 288, 33, DARK, sides=16, end=INK)
    m.shell([(188, -9, 71, 70, 13), (216, -10, 78, 76, 13),
             (268, -15, 80, 95, 18), (322, -13, 80, 95, 16),
             (343, -3, 72, 71, 12)], MOSS)
    m.box((0, 302, -54), (69, 92, 31), PINE, 6)
    for s in (-1, 1):
        m.plate(s * 40, 4, [(202, 7), (246, 30), (329, 22),
                             (330, -25), (249, -32), (217, -22)], PINE)
        for i in range(6):
            m.box((s * 42, 235 + 16 * i, -2), (3, 8, 26), INKWELL, 1, (22, 0, 0))
            m.box((s * 43, 246 + 16 * i, 21), (3, 7, 6), SAGE, 1)
    m.box((0, 207, 32), (40, 259, 16), PINE, 4)
    for i in range(15):
        m.box((0, -7 + i * 21, 43), (38, 11, 8), DARK, 2)
    irons(m, -44, 315, 39, 72, AQUA)
    m.axle(0, 343, 4, 23, 37, RUBBER, sides=16)
    m.axle(0, 365, 4, 8, 37, SAGE, sides=16)
    m.axle(0, 373, 4, 75, 36, INKWELL, sides=16)
    m.axle(0, 449, 4, 18, 36, STEEL, sides=16)
    sleeve(m, 0, 464, 4, 32, 37, 16, PINE, SAGE, 16)
    sleeve(m, 0, 493, 4, 8, 29, 13, GUN, GUN, 16)
    sleeve(m, 0, 500, 4, 6, 19, 10, RUBBER, DARK, 16)
    for i in range(5):
        m.axle(0, 379 + i * 14, 4, 5, 37, DARK, sides=16)
    return m


def magazine():
    m = Part()
    m.plate(0, 36, [(94, -43), (151, -34), (175, -142), (199, -211),
                    (153, -233), (125, -171)], INKWELL)
    m.box((0, 175, -218), (46, 63, 21), PINE, 4, (22, 0, 0))
    m.box((0, 174, -212), (44, 62, 6), AQUA, 2, (22, 0, 0))
    for s in (-1, 1):
        m.plate(s * 18, 4, [(115, -76), (147, -73), (164, -146),
                             (186, -197), (157, -209), (134, -151)], MOSS)
        for i in range(7):
            m.box((s * 21, 130 + i * 4.5, -91 - 15 * i), (3, 18, 7), DARK, 1, (19, 0, 0))
            m.box((s * 22, 130 + i * 4.5, -91 - 15 * i), (3, 7, 4), BRASS if i < 4 else INK, 1)
        m.axle(s * 7, 98, -41, 33, 6, BRASS, end=GOLD)
        m.axle(s * 7, 131, -41, 13, 6, GOLD, taper=.37)
    return m


def bolt():
    m = Part()
    m.box((0, 15, 13), (79, 45, 16), STEEL, 3)
    m.box((-48, 15, 12), (31, 11, 8), SILVER, 2)
    m.box((-68, 14, 11), (23, 31, 19), MOSS, 4)
    m.box((-68, 1, 12), (15, 7, 9), CELADON, 2)
    for i in range(3):
        m.box((-68, 7 + i * 8, 20), (17, 4, 4), INKWELL, 1)
        m.box((40, 6 + i * 9, 14), (3, 5, 9), GUN, .7, (18, 0, 0))
    return m


def parts():
    return [("WhisperFrame", body()), ("WhisperMagazine", magazine()), ("WhisperBolt", bolt())]
