"""Rebuild the original objective props in Blender 5, in millimetres, Z up.

blender --background --factory-startup --python-exit-code 1 --threads 4 \
        --python models/objectives.py -- flags cargo capsule
"""
from math import cos, sin, tau
from pathlib import Path
import sys

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from arsenal import Part, paint_material, INK, RUBBER, DARK, STEEL, GUN, SILVER, IVORY, BRASS, GOLD, TEAL

TARGET = HERE.parent / "art" / "objectives"


def column(part, z1, z2, r1, r2, tone, n=12, cap=None):
    part.rod((0, 0, z1), (0, 0, z2), r1, tone, n, r2 / r1, cap)


def flag_socket(paint, shadow):
    m = Part()
    column(m, 0, 35, 430, 444, RUBBER)
    column(m, 35, 86, 444, 415, STEEL)
    column(m, 86, 120, 415, 402, paint)
    column(m, 120, 151, 406, 345, DARK)
    column(m, 151, 166, 343, 332, GUN, cap=STEEL)
    column(m, 164, 170, 231, 231, INK)
    column(m, 168, 201, 164, 130, shadow)
    column(m, 201, 217, 134, 128, paint)
    column(m, 217, 222, 113, 109, SILVER)
    column(m, 222, 224, 86, 86, INK)
    for i in range(4):
        a = i * tau / 4
        x, y = cos(a), sin(a)
        # Recessed feet, retaining bolts and a reflected white registration bar.
        m.box((407*x, 407*y, 66), (175, 166, 126), RUBBER, 25, (0, 0, i*90))
        m.box((394*x, 394*y, 119), (161, 130, 58), STEEL, 14, (0, 0, i*90))
        m.box((495*x, 495*y, 66), (4, 97, 26), IVORY, 0, (0, 0, i*90))
        m.rod((416*x, 416*y, 146), (416*x, 416*y, 156), 24, SILVER, 6)
        m.rod((416*x, 416*y, 156), (416*x, 416*y, 157), 10, INK, 6)
        m.box((278*x, 278*y, 169), (64, 144, 7), paint, 1, (0, 0, i*90))
    return m


def mast(paint):
    m = Part()
    column(m, 170, 371, 69, 57, RUBBER, 10)
    column(m, 314, 359, 66, 66, paint, 10)
    column(m, 359, 405, 61, 43, STEEL, 10)
    column(m, 404, 1160, 39, 38, GUN, 10)
    column(m, 1114, 1184, 52, 48, INK, 10)
    column(m, 1133, 1159, 53, 53, BRASS, 10)
    column(m, 1184, 2255, 33, 26, SILVER, 10)
    for z in (1367, 2130):
        column(m, z-30, z+30, 48, 48, DARK, 10)
        m.rod((27, 0, z), (87, 0, z), 19, BRASS, 8)
    column(m, 2203, 2240, 48, 53, STEEL, 10)
    column(m, 2240, 2300, 48, 39, paint, 10)
    column(m, 2300, 2340, 39, 14, IVORY, 10)
    return m


def pennant(paint, shade, red):
    # Sew the chevrons into the strips themselves. They follow every fold
    # without a coplanar decal or a second transparent surface.
    cloth = Part()
    ribbons = ([0, .037, .087, .19, .29, .41, .47, .59, .66, .75, .85, .96, 1] if red
               else [0, .037, .087, .19, .24, .33, .39, .48, .54, .63, .73, .83, .96, 1])
    rows = (0, .035, .16, .22, .36, .5, .64, .78, .84, .965, 1)
    for v in rows:
        center = 1 - abs(v * 2 - 1)
        for u in ribbons:
            bow = min(1.0, u * 5, (1 - u) * 2.4)
            x = 56 + u * (1050 - 157 * center) + 175 * bow * center
            y = sin(7.7 * u - 1.1 * v) * (31 + 93 * u) * min(1.0, 4 * u)
            z = 2157 - 811 * v - 115 * u + 50 * u * cos(8 * u + 2.4 * v)
            cloth.vertices.append(Vector((x, y, z)))
    n = len(ribbons)
    for j in range(len(rows) - 1):
        for i in range(n - 1):
            tone = paint
            if j in (0, len(rows) - 2) or i in (0, n - 2):
                tone = shade
            elif i == 1:
                tone = IVORY
            elif 3 <= j <= 6 and i in ((4, 6) if red else (4, 6, 8)):
                tone = "fff4dc" if red else "253340"
            at = j*n+i
            cloth.face([at, at+1, at+1+n, at+n], tone)
    return cloth


def flags():
    for side, paint, shade in [("red", "f13c40", "992634"), ("gold", "ffca28", "ce770e")]:
        yield "flag_" + side, [
            ("Dock", flag_socket(paint, shade)),
            ("Mast", mast(paint)),
            ("Pennant", pennant(paint, shade, side == "red")),
        ]


def trolley_axle():
    m = Part()
    m.rod((-512, 0, 0), (512, 0, 0), 62, DARK, 8)
    for sign in (-1, 1):
        x = sign * 475
        # The same pivot drives the two wheels. Offset tread and hub
        # markings make rotation readable even on a small display.
        def ring(start, end, r, color, taper=1, n=14):
            m.rod((x + sign * start, 0, 0), (x + sign * end, 0, 0), r, color, n, taper)

        ring(-88, 59, 210, RUBBER)
        ring(59, 84, 210, INK, .89)
        ring(84, 95, 155, STEEL)
        ring(95, 108, 116, GUN, .92)
        ring(108, 120, 63, GOLD, .82, 8)
        ring(120, 131, 35, INK, .92, 6)
        for i in range(14):
            a = tau * i / 14
            m.box((x, cos(a) * 206, sin(a) * 206), (142, 25, 54),
                  "303842", 0, (i * 360 / 14, 0, 0))
        for i in range(5):
            a = tau * i / 5
            m.box((x + sign * 99, cos(a) * 124, sin(a) * 124), (13, 54, 29),
                  IVORY if i == 0 else INK, 0, (i * 72, 0, 0))
    return m


def cargo():
    m, lamps = Part(), Part()
    # Electric flatbed, two suspension rails and reinforced end bumpers.
    m.box((0, 0, 237), (742, 1410, 210), RUBBER, 48)
    m.box((0, 0, 365), (833, 1520, 182), STEEL, 36)
    m.box((0, 0, 473), (1020, 1430, 93), DARK, 24)
    for sign in (-1, 1):
        m.box((0, sign * 760, 287), (1020, 136, 152), RUBBER, 32)
        m.box((0, sign * 812, 292), (866, 50, 84), GUN, 12)
        m.box((0, sign * 838, 292), (496, 8, 63), INK)
        for i in range(-2, 3):
            m.box((i * 92, sign * 844, 292), (47, 8, 58), GOLD, 0, (0, 26, 0))
        for s in (-1, 1):
            m.box((s * 371, sign * 754, 420), (195, 115, 98), INK, 21)
            lamps.box((s * 371, sign * 814, 420), (124, 9, 44), IVORY)
            # Wheel arches extend beyond the case, with clear daylight below.
            m.plate(s * 506, 188, [(sign * y, z) for y, z in
                    [(191, 446), (246, 517), (685, 517), (724, 446)]], STEEL)
        m.box((sign * 443, 0, 342), (97, 367, 258), DARK, 22)
        for j in range(3):
            m.box((sign * 495, 0, 287 + j * 57), (12, 294, 14), GUN)
    # Stone-coloured transit case. Painted straps and a recessed black lid
    # make a distinct silhouette from any side and from the upper gallery.
    m.box((0, 0, 727), (955, 1285, 406), "c8cbc2", 53)
    m.box((0, 0, 913), (982, 1309, 93), DARK, 24)
    m.box((0, 0, 994), (970, 1301, 119), "e1e3d6", 39)
    m.box((0, 0, 1054), (693, 934, 20), STEEL, 7)
    m.box((0, 0, 1065), (600, 833, 12), INK, 3)
    for sign in (-1, 1):
        m.box((sign * 479, 0, 721), (16, 612, 303), STEEL)
        m.box((sign * 489, 0, 721), (10, 570, 252), DARK)
        for j in (-1, 1):
            y = j * 83
            m.plate(sign * 499, 10, [(y - 72, 627), (y + 4, 627), (y + 76, 721),
                    (y + 4, 815), (y - 72, 815), (y - 2, 721)], IVORY)
        m.box((0, sign * 467, 777), (1010, 142, 543), "b76618", 28)
        m.box((0, sign * 467, 790), (1024, 95, 542), GOLD, 24)
        m.box((0, sign * 645, 719), (715, 22, 231), STEEL, 6)
        for i in range(-3, 4):
            m.box((i * 89, sign * 659, 723), (35, 10, 151), RUBBER)
        for s in (-1, 1):
            m.box((sign * 512, s * 467, 738), (35, 165, 133), INK, 10)
            m.box((sign * 536, s * 467, 737), (24, 136, 77), SILVER, 6)
            m.box((sign * 552, s * 467, 738), (11, 72, 24), DARK)
        m.box((sign * 491, 0, 922), (15, 470, 48), INK)
        lamps.box((sign * 500, 0, 922), (8, 405, 27), TEAL)
    for y in (-235, 0, 235):
        m.box((0, y, 1096), (528, 143, 65), GUN, 19)
        m.box((0, y, 1131), (358, 71, 8), RUBBER)
        lamps.box((0, y, 1136), (293, 28, 4), TEAL)
    yield "cargo", [("Hull", m), ("RunningLights", lamps),
                    ("FrontAxle", trolley_axle(), (0, 457, 220)),
                    ("RearAxle", trolley_axle(), (0, -457, 220))]


def capsule():
    m, lamps = Part(), Part()
    # A portable relay with a luminous core. Broad collars protect the
    # recessed windows and carry the same chevrons as the larger props.
    column(m, 0, 27, 171, 191, RUBBER)
    column(m, 27, 51, 191, 191, STEEL)
    column(m, 51, 67, 189, 175, GUN)
    column(m, 65, 102, 173, 173, "ebede2")
    column(m, 102, 131, 175, 149, DARK)
    column(m, 131, 314, 142, 142, INK)
    column(m, 139, 151, 146, 146, BRASS)
    column(m, 290, 302, 146, 146, BRASS)
    column(m, 314, 336, 145, 172, STEEL)
    column(m, 336, 373, 172, 172, "ebede2")
    column(m, 373, 396, 185, 185, DARK)
    column(m, 396, 420, 185, 159, GUN, cap=STEEL)
    column(m, 420, 428, 142, 136, INK)
    column(lamps, 428, 432, 122, 122, "ffffff")
    column(m, 431, 437, 93, 88, INK, cap=DARK)
    # Keep both arrows unbroken when viewed from above.
    chevron = [(-50, 9), (0, -25), (50, 9), (41, 23), (0, -4), (-41, 23)]
    for offset in (-28, 28):
        m.loft([[Vector((x, y + offset, z)) for x, y in chevron] for z in (436, 439)], IVORY)
    for i in range(6):
        a = i * tau / 6
        x, y = cos(a), sin(a)
        tilt = (0, 0, i * 60)
        m.box((153*x, 153*y, 222), (44, 58, 251), DARK, 12, tilt)
        m.box((175*x, 175*y, 222), (13, 39, 177), GOLD, 0, tilt)
        m.box((181*x, 181*y, 258), (4, 41, 12), STEEL, 0, tilt)
        m.box((167*x, 167*y, 358), (8, 41, 15), INK, 0, tilt)
        m.rod((137*x, 137*y, 415), (137*x, 137*y, 423), 12, SILVER, 6)
        # Enclosed lamps are a separate mesh so a single material can
        # signal dropped, active and interrupted states from every angle.
        a += tau / 12
        x, y = cos(a), sin(a)
        tilt = (0, 0, i * 60 + 30)
        m.box((138*x, 138*y, 221), (11, 76, 134), STEEL, 0, tilt)
        lamps.box((145*x, 145*y, 234), (6, 55, 85), "ffffff", 0, tilt)
        lamps.box((145*x, 145*y, 173), (6, 55, 18), "ffffff", 0, tilt)
        m.box((183*x, 183*y, 39), (10, 99, 22), INK, 0, tilt)
        lamps.box((188*x, 188*y, 39), (5, 76, 13), "ffffff", 0, tilt)
    yield "capsule", [("Capsule", m), ("PilotLights", lamps)]


BUILDERS = {"flags": flags, "cargo": cargo, "capsule": capsule}


def export(name, parts):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    collection = bpy.context.scene.collection
    root = bpy.data.objects.new("Objective_" + name, None)
    collection.objects.link(root)
    material = paint_material()
    triangles = 0
    for label, part, *pivot in parts:
        obj = part.object(label, collection, root, material)
        if pivot:
            obj.location = Vector(pivot[0]) * .001
        triangles += sum(len(face) - 2 for face in part.faces)
    bpy.context.view_layer.update()
    result = bpy.ops.export_scene.gltf(
        filepath=str(TARGET / f"{name}.glb"), export_format="GLB", export_yup=True,
        export_vertex_color="ACTIVE", export_animations=False, export_texcoords=False,
        export_tangents=False, export_cameras=False, export_lights=False,
    )
    if "FINISHED" not in result:
        raise RuntimeError(f"Export failed for {name}")
    print(f"EXPORT {name} {len(parts)} meshes, {triangles} triangles")


if __name__ == "__main__":
    if not bpy.app.background:
        raise RuntimeError(__doc__)
    TARGET.mkdir(parents=True, exist_ok=True)
    chosen = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for key in chosen or BUILDERS:
        for name, pieces in BUILDERS[key]():
            export(name, pieces)
