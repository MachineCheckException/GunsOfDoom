"""Shared fittings for the additional stylized arms. Coordinates follow arsenal.Part."""
from math import cos, sin, tau
from mathutils import Vector
from arsenal import INK, RUBBER, DARK, STEEL, GUN, SILVER, IVORY


def sleeve(m, x, y, z, length, radius, bore, paint, rim=SILVER, sides=12):
    """Hollow, faceted tube with a separately painted lip."""
    base = len(m.vertices)
    for r, depth in [(radius, 0), (radius, length), (bore, length), (bore, 0)]:
        for i in range(sides):
            a = tau * (i + .5) / sides
            m.vertices.append(Vector((x + cos(a) * r, y + depth, z + sin(a) * r)))
    for ring, tint in enumerate((paint, rim, INK, paint)):
        a = base + ring * sides
        b = base + ((ring + 1) % 4) * sides
        for i in range(sides):
            j = (i + 1) % sides
            m.face((a + i, b + i, b + j, a + j), tint)


def screw(m, x, y, z, r=5, head=SILVER):
    d = 1 if x > 0 else -1
    m.rod((x - d * 1.5, y, z), (x + d, y, z), r, INK, 10)
    m.rod((x + d, y, z), (x + d * 1.8, y, z), r * .68, head, 6)
    m.box((x + d * 2, y, z), (.6, r * .81, 1.1), DARK, .1, (32, 0, 0))


def handle(m, plates, base=RUBBER, trim=GUN):
    m.plate(0, 37, [(-42, -22), (26, -25), (5, -81), (-11, -151),
                    (-64, -143), (-43, -63)], base)
    m.box((0, -26, -95), (43, 48, 113), base, 8, (-14, 0, 0))
    m.box((0, -41, -148), (47, 57, 14), trim, 4, (-14, 0, 0))
    for sign in (-1, 1):
        m.plate(sign * 20, 6, [(-35, -53), (-9, -49), (5, -66),
                              (-17, -137), (-55, -129), (-46, -94)], plates)
        for i in range(5):
            m.box((sign * 23, -18 - 3.3 * i, -66 - 12 * i), (3, 29, 6), base, 1, (18, 0, 0))
        screw(m, sign * 23, -38, -123, 4, trim)


def trigger(m, tint, trim=DARK):
    m.span((0, 0, -83), (0, 55, -83), 16, 11, trim)
    m.span((0, 54, -83), (0, 72, -67), 16, 11, trim)
    m.span((0, 70, -68), (0, 79, -25), 16, 12, trim)
    m.span((0, 20, -32), (0, 21, -57), 10, 9, INK)
    m.span((0, 21, -57), (0, 34, -66), 10, 8, tint, 2, .8)


def irons(m, rear, front, floor, pin, tint=IVORY):
    """Sight height is the top of the front insert. Leave a real notch in the rear."""
    base = pin - 19
    m.box((0, rear, (base + floor) * .5), (54, 29, base - floor), STEEL, 3)
    for s in (-1, 1):
        m.box((s * 19, rear, base + 9), (15, 23, 21), INK, 3)
        m.axle(s * 19, rear - 12.8, pin - 5, 2.6, 3.5, IVORY, sides=8)
        m.box((s * 11, front, pin - 13), (4, 17, 15), DARK, 1)
    m.box((0, front, (floor + pin - 12) * .5), (27, 24, pin - floor - 12), RUBBER, 2)
    m.box((0, front, pin - 9), (10, 13, 16), STEEL, 2)
    m.box((0, front - 2, pin - 4), (7, 11, 8), tint, 1)
