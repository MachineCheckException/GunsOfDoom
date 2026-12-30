"""BLADE. Forward-canted rescue knife with a clipped spine and a blunt knuckle guard."""
from mathutils import Vector
from arsenal import Part, INK, RUBBER, DARK, STEEL, GUN, SILVER, IVORY, GOLD, BRASS

EMBER = "e15423"
PERSIMMON = "ff902e"
COOL = "507687"
EDGE = "caf6ff"
COAT = "243348"


def point(x, along, high):
    # A 3:4 rise keeps the blade's broad face visible over the knuckles.
    return Vector((x, 6 + .8 * along - .6 * high, 1 + .6 * along + .8 * high))


def grind(m):
    # Each ring runs from the cutting edge up both grinds to the spine.
    # Shared edges avoid seams between the differently coloured facets.
    cuts = [(0, -16, 20, 1), (32, -19, 26, 1), (53, -28, 27, 1),
            (145, -31, 26, .94), (194, -29, 27, .88),
            (213, -26, 15, .76), (244, -18, 8, .51), (280, -3, -1, .10)]
    palette = [EDGE, SILVER, COOL, COAT, GUN, IVORY, GUN, COAT, COOL, SILVER, EDGE, IVORY]
    n = len(palette)
    for i, (distance, bottom, top, width) in enumerate(cuts):
        start = len(m.vertices)
        profile = [(1.0, .0), (3, .075), (7.2, .30), (8.5, .58), (8.5, .83), (5, 1.0)]
        profile += [(-x, f) for x, f in reversed(profile)]
        m.vertices.extend(point(x * width, distance, bottom + f * (top - bottom)) for x, f in profile)
        if i == 0:
            m.face(range(start, start + n), DARK)
            continue
        for j, color in enumerate(palette):
            a = start + j
            b = start + (j + 1) % n
            m.face([a - n, a, b, b - n], color)
    m.face(range(start + n - 1, start - 1, -1), EDGE)
    # Insets on the flat of the blade and a row of thumb jimping.
    for sign in (-1, 1):
        for x, y, length, high, colour in [(8.6, 55, 121, 10, INK), (9.1, 59, 107, 5, EMBER),
                                             (9.6, 65, 50, 2, GOLD)]:
            m.span(point(sign * x, y, 10), point(sign * x * .91, y + length, 10), 1.1, high, colour, .25, .6)
        for i in range(3):
            m.span(point(sign * 8.6, 32 + i * 6, 6), point(sign * 8.6, 38 + i * 6, 16), 1.4, 3.2, GOLD, .3)
    for i in range(5):
        d = 49 + i * 9
        m.span(point(0, d, 27), point(0, d + 6, 27), 10, 4, STEEL, .7)


def parts():
    m = Part()
    grind(m)
    # Full tang and flared pommel follow the existing trigger-hand curl.
    m.span((0, -25, -159), (0, -9, -18), 39, 43, RUBBER, 8)
    m.span((0, -26, -165), (0, -24, -144), 48, 59, COAT, 8)
    m.span((0, -25, -162), (0, -24, -155), 49, 60, EMBER, 5)
    m.plate(0, 27, [(-42, -154), (-56, -171), (-51, -184), (-30, -185), (-19, -159)], STEEL)
    m.fastener(14, -43, -173, 8)
    m.fastener(-14, -43, -173, 8)
    for sign in (-1, 1):
        x = sign * 18
        m.plate(x, 7, [(-40, -142), (-30, -50), (-17, -31), (11, -42), (-3, -143)], EMBER)
        m.plate(x, 10, [(-34, -137), (-24, -54), (-14, -44), (6, -52), (-9, -137)], COAT)
        for i in range(6):
            m.box((sign * 24, -12 - i * 1.8, -61 - 13 * i), (5, 22, 6), STEEL, 1, (23, 0, 0))
        m.fastener(sign * 23, -18, -134, 5)
    # Two opposed quillons. The lower hook sits beyond the index finger.
    m.plate(0, 37, [(-36, 24), (-17, 35), (28, 5), (28, -22),
                    (7, -47), (-21, -48), (-37, -31)], COAT)
    m.span((0, -39, 24), (0, 61, -33), 46, 22, GUN, 6, .82)
    m.span((0, 57, -31), (0, 65, -69), 27, 17, DARK, 6, .77)
    m.span((0, 65, -68), (0, 51, -85), 19, 12, EMBER, 3)
    m.span((0, -38, 22), (0, -43, 42), 41, 15, EMBER, 4, .87)
    for sign in (-1, 1):
        m.plate(sign * 23, 5, [(-32, 24), (-13, 23), (22, -2), (6, -24), (-20, -23)], EMBER)
        m.rod((sign * 25, -7, 0), (sign * 29, -7, 0), 13, COAT, 12)
        m.rod((sign * 29, -7, 0), (sign * 31, -7, 0), 7, BRASS, 6)
        m.rod((sign * 31, -7, 0), (sign * 32, -7, 0), 3, INK, 6)
    return [("BladeFrame", m)]
