"""JUDGE. Heavy six-shot sidearm with a brass sight bridge and fluted drum."""
from math import cos, sin, tau
from arsenal import Part, INK, RUBBER, DARK, STEEL, GUN, SILVER, BONE, GOLD, BRASS
from kit import screw, trigger, sleeve, irons

OAK = "61342d"
WALNUT = "9d5842"
BURNISH = "bb7636"
MALT = "f1b957"
ONYX = "242138"
OIL = "3a3754"
SPARK = "ffec8a"


def frame():
    m = Part()
    # Broad curved grip with wood scales, brass ferrules and an inset thumb rest.
    m.plate(0, 40, [(-42, -12), (31, -15), (22, -50), (3, -85),
                    (-2, -143), (-12, -164), (-69, -155), (-55, -129),
                    (-48, -83), (-57, -61), (-71, -50), (-72, -21)], ONYX)
    for sign in (-1, 1):
        m.plate(sign * 20, 8, [(-39, -49), (0, -57), (-9, -99),
                               (-7, -149), (-57, -144), (-43, -121), (-37, -78)], WALNUT)
        m.plate(sign * 24, 4, [(-33, -64), (-9, -69), (-17, -100),
                               (-14, -140), (-46, -135), (-31, -104)], OAK)
        for i in range(5):
            m.box((sign * 26, -21 - 1.8 * i, -78 - i * 11), (2, 19, 3), WALNUT, .6, (-18, 0, 0))
        m.rod((sign * 24, -23, -100), (sign * 28, -23, -100), 10, MALT, 8)
        screw(m, sign * 28, -23, -100, 6, BURNISH)
        m.span((sign * 22, -57, -148), (sign * 22, -8, -156), 4, 8, MALT, 1)
    trigger(m, GOLD, BURNISH)
    m.shell([(-84, 3, 42, 44, 9), (-57, 0, 56, 83, 10), (-5, -2, 65, 92, 12),
             (17, -4, 75, 96, 13)], OIL)
    m.axle(0, 11, 0, 10, 48, STEEL, sides=14)
    m.axle(0, 16, 0, 6, 45, BRASS, sides=14)
    # The window through the frame is occupied by a separately animated cylinder.
    m.box((0, 65, 47), (48, 130, 15), ONYX, 4)
    m.box((0, 64, -45), (43, 107, 13), DARK, 3)
    m.box((0, 106, 0), (59, 27, 105), BURNISH, 9)
    m.box((0, 112, 6), (64, 15, 65), OIL, 4)
    m.shell([(111, 6, 71, 85, 13), (143, 4, 65, 77, 12),
             (215, 8, 63, 70, 10), (237, 13, 61, 56, 8)], OIL)
    m.box((0, 171, 45), (41, 136, 17), STEEL, 4)
    m.box((0, 68, 51), (34, 239, 8), BURNISH, 2)
    m.axle(0, 99, -28, 109, 12, STEEL, sides=10)
    m.axle(0, 181, -28, 24, 14, MALT, sides=10)
    m.axle(0, 202, -28, 12, 12, SILVER, sides=10, taper=.73)
    m.axle(0, 217, 19, 24, 23, INK, sides=14)
    sleeve(m, 0, 226, 19, 27, 25, 16, STEEL, MALT, 14)
    sleeve(m, 0, 249, 19, 9, 20, 13, GUN, SILVER, 14)
    for sign in (-1, 1):
        m.plate(sign * 32, 4, [(121, 30), (224, 29), (214, 9), (133, 3)], BURNISH)
        for i in range(4):
            m.box((sign * 35, 136 + i * 22, 18), (4, 13, 16), INK, 2, (-18, 0, 0))
        screw(m, sign * 34, 132, -13)
        m.plate(sign * 30, 7, [(-61, -2), (-28, 21), (0, 11), (4, -26), (-40, -26)], MALT)
        m.box((sign * 35, -22, -5), (9, 31, 16), STEEL, 3)
        screw(m, sign * 40, -26, -5)
        m.span((sign * 28, -54, 29), (sign * 28, -10, 35), 5, 6, GOLD, 2)
    for i in range(9):
        m.box((0, -6 + 23 * i, 56), (29, 11, 5), GUN, 1)
    irons(m, -36, 211, 51, 79, SPARK)
    return m


def drum():
    m = Part()
    m.axle(0, 19, 0, 76, 43, STEEL, sides=18)
    m.axle(0, 23, 0, 9, 46, ONYX, sides=18)
    m.axle(0, 85, 0, 10, 46, ONYX, sides=18)
    m.axle(0, 31, 0, 4, 45, MALT, sides=18)
    m.axle(0, 81, 0, 4, 45, MALT, sides=18)
    for i in range(6):
        a = i * tau / 6
        x, z = 26 * sin(a), 26 * cos(a)
        m.axle(x, 15, z, 7, 13, BRASS, sides=10)
        m.axle(x, 14, z, 3, 7, BURNISH, sides=8)
        m.axle(x, 12, z, 3, 4, SILVER, sides=8)
        m.axle(x, 93, z, 5, 12, INK, sides=10)
        m.axle(x, 96, z, 4, 8, BRASS, sides=10)
        m.axle(x, 99, z, 10, 8, BURNISH, sides=10, taper=.64)
        m.box((43 * sin(a), 58, 43 * cos(a)), (24, 51, 7), GUN, 3, (0, i * 60, 0))
        m.box((46 * sin(a), 58, 46 * cos(a)), (16, 41, 5), OIL, 2, (0, i * 60, 0))
    return m


def hammer():
    m = Part()
    m.plate(0, 21, [(-51, -14), (-70, -17), (-83, 7), (-100, 27), (-92, 42),
                    (-75, 26), (-53, 34)], GUN)
    m.box((0, -92, 35), (26, 25, 13), MALT, 4, (-28, 0, 0))
    for i in range(4):
        m.box((0, -101 + i * 5, 46 - i * 2.5), (22, 3, 3), ONYX, .8, (-28, 0, 0))
    for side in (-1, 1):
        screw(m, side * 11, -78, 16, 5, BRASS)
        m.box((side * 11, -86, 27), (4, 12, 10), BURNISH, 2, (-25, 0, 0))
    return m


def parts():
    return [("JudgeFrame", frame()), ("JudgeMagazine", drum()), ("JudgeBolt", hammer())]
