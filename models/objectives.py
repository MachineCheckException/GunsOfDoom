"""Rebuild the original objective props in Blender 5, in millimetres, Z up.

blender --background --factory-startup --python-exit-code 1 --threads 4 \
        --python models/objectives.py -- flags
"""
from math import cos, sin, tau
from pathlib import Path
import sys

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from arsenal import Part, paint_material, INK, RUBBER, DARK, STEEL, GUN, SILVER, IVORY, BRASS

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


BUILDERS = {"flags": flags}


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
