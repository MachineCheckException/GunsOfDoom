"""Dusk Relay's DART sidearm. Run with Blender --background --factory-startup.

The origin matches grip.glb. +Y points down the sight line. The frame carries
the fixed barrel, the slide carries both sights, and the magazine follows the
canted grip. Each assembly is a single vertex-painted surface.
"""
from pathlib import Path
import sys

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from arsenal import (
    Part, paint_material, INK, RUBBER, DARK, STEEL, GUN, SILVER, IVORY,
    BONE, GOLD, BRASS, TAN,
)

MIDNIGHT = "1b2549"
INDIGO = "323d93"
COBALT = "4864db"
PERIWINKLE = "8facff"
LIME = "ceff59"


def frame():
    m = Part()
    # Swept backstrap, thumb shelf and a flared magazine well.
    m.plate(0, 40, [(-52, -14), (26, -20), (10, -70), (-14, -152),
                    (-68, -148), (-48, -68)], DARK)
    m.box((0, -31, -95), (43, 55, 116), RUBBER, 8, (-14, 0, 0))
    m.box((0, -44, -149), (49, 63, 16), MIDNIGHT, 5, (-14, 0, 0))
    for d in (-1, 1):
        x = d * 22
        m.plate(x, 5, [(-41, -54), (-5, -55), (3, -75), (-15, -137),
                       (-60, -129)], STEEL)
        m.plate(x+d*2, 4, [(-39, -59), (-13, -60), (-4, -78),
                          (-20, -131), (-53, -125)], INK)
        for i in range(5):
            m.box((x+d*4, -23-i*3, -73-i*11), (3, 25, 5), GUN, 1, (15, 0, 0))
        m.fastener(x+d*4, -43, -116, 5)
        m.box((x+d*2, -43, -149), (4, 33, 5), COBALT, 1, (-14, 0, 0))
    # Angular trigger guard and short hooked trigger.
    m.span((0, 5, -83), (0, 58, -83), 16, 10, STEEL)
    m.span((0, 56, -83), (0, 79, -66), 17, 10, STEEL)
    m.span((0, 78, -69), (0, 82, -28), 18, 12, STEEL)
    m.span((0, 15, -31), (0, 23, -61), 11, 9, INK)
    m.span((0, 23, -62), (0, 35, -68), 11, 8, COBALT)
    m.box((0, 76, -52), (20, 7, 17), RUBBER, 2)
    # A scalloped underlug and a stepped recoil spring cover.
    m.shell([(-68, -15, 44, 21, 6), (-47, -20, 59, 39, 8),
             (49, -19, 58, 38, 6), (86, -25, 53, 44, 7),
             (147, -18, 47, 29, 7), (165, -16, 41, 22, 6)], RUBBER)
    m.shell([(78, -33, 46, 26, 6), (101, -34, 48, 25, 6),
             (143, -30, 42, 17, 5)], MIDNIGHT)
    for i in range(4):
        m.box((0, 92+i*14, -43+i*2), (43, 7, 9), STEEL, 2)
    for d in (-1, 1):
        m.plate(d*28, 7, [(-58, -9), (33, -10), (15, -35),
                          (-32, -40), (-46, -26)], INDIGO)
        m.plate(d*27, 6, [(55, -10), (148, -10), (130, -26),
                          (76, -31)], STEEL)
        m.box((d*31, 99, -18), (3, 41, 6), INK, 1)
        m.fastener(d*32, 63, -19, 5)
        m.fastener(d*32, -35, -18, 6)
        m.box((d*32, -4, -22), (6, 25, 11), RUBBER, 2, (10, 0, 0))
        m.box((d*36, -4, -22), (3, 17, 5), BONE, 1, (10, 0, 0))
    # Exposed, stationary chamber in the ejection window. The bright muzzle
    # bushing remains visible when the slide springs back.
    m.box((0, 45, 16), (47, 63, 44), GUN, 5)
    m.box((0, 44, 36), (39, 53, 6), SILVER, 2)
    m.box((0, 26, 39), (16, 7, 2), DARK)
    m.axle(0, 60, 14, 126, 16, STEEL, sides=14)
    m.axle(0, 159, -16, 15, 10, GUN, sides=12, end=RUBBER)
    for y, length, radius, colour in [(162, 10, 21, MIDNIGHT), (171, 8, 20, SILVER),
                                       (178, 7, 20, COBALT), (184, 4, 19, STEEL),
                                       (187, 3, 15, RUBBER), (189, 2, 10, INK)]:
        m.axle(0, y, 14, length, radius, colour, sides=14)
    return m


def slide():
    m = Part()
    m.shell([(-71, 16, 47, 38, 7), (-60, 17, 62, 53, 10),
             (-19, 18, 63, 54, 9), (14, 18, 58, 51, 9)], MIDNIGHT)
    m.shell([(74, 18, 59, 51, 8), (139, 17, 60, 49, 8),
             (159, 14, 57, 45, 9), (166, 12, 49, 42, 8)], INDIGO)
    m.box((-22, 45, 17), (15, 72, 49), MIDNIGHT, 4)
    m.box((25, 45, 3), (10, 72, 20), MIDNIGHT, 3)
    for d in (-1, 1):
        x = d*31
        # Swept fins around a bright dart-shaped inlay on each cheek.
        m.plate(x, 5, [(-61, 25), (-49, 37), (11, 37), (-2, 6), (-54, 6)], COBALT)
        for i in range(4):
            m.box((x+d*3, -46+i*12, 20), (4, 5, 28), MIDNIGHT, 1, (-19, 0, 0))
            m.box((x+d*5, -48+i*12, 21), (2, 2, 20), PERIWINKLE, 0, (-19, 0, 0))
        m.plate(d*29, 6, [(72, 34), (138, 34), (159, 20), (125, 0),
                          (64, 2), (86, 17)], COBALT)
        m.plate(d*33, 3, [(85, 30), (126, 29), (151, 20),
                          (86, 8), (110, 19)], IVORY)
        m.plate(d*35, 2, [(83, 24), (125, 20), (78, 16), (89, 20)], LIME)
        m.box((d*25, -19, 37), (13, 69, 7), PERIWINKLE, 2, (0, d*33, 0))
        m.box((d*23, 109, 37), (13, 65, 7), BONE, 2, (0, d*34, 0))
        m.box((d*28, 30, -3), (5, 149, 6), STEEL, 1)
    # Open rear notch, contrasting two-dot inserts and single lime front post.
    m.box((0, -44, 43), (56, 32, 9), GUN, 3)
    for d in (-1, 1):
        m.box((d*18, -46, 53), (15, 29, 22), INK, 4)
        m.axle(d*18, -62, 55, 3, 4.5, IVORY, sides=8)
    for i in range(5):
        m.box((0, 86+i*12, 42), (22, 6, 4), MIDNIGHT, 1)
    m.box((0, 147, 45), (17, 21, 14), DARK, 3)
    m.box((0, 146, 54), (8, 14, 10), LIME, 2)
    # Recessed back plate and a split arrow emblem visible from the hip.
    m.box((0, -71, 16), (44, 7, 37), STEEL, 5)
    m.box((0, -75, 16), (37, 5, 31), INK, 4)
    for d in (-1, 1):
        m.span((d*12, -78, 11), (d*2, -78, 24), 4, 5, LIME, 1)
        m.box((d*23, -69, 15), (5, 6, 24), COBALT, 1)
    m.box((0, -78, 12), (5, 3, 11), PERIWINKLE, 1)
    return m


def magazine():
    m = Part()
    tilt = (-14, 0, 0)
    m.box((0, -30, -100), (31, 39, 143), STEEL, 5, tilt)
    m.box((0, -46, -164), (42, 54, 23), INDIGO, 5, tilt)
    m.box((0, -50, -179), (47, 60, 14), RUBBER, 4, tilt)
    m.box((0, -48, -172), (44, 55, 5), LIME, 1, tilt)
    for d in (-1, 1):
        m.box((d*16, -27, -89), (3, 17, 108), RUBBER, 1, tilt)
        for i in range(5):
            m.box((d*18, -18-5*i, -53-19*i), (2, 7, 5), BRASS if i < 3 else INK, 1, tilt)
        m.box((d*13, -12, -32), (5, 36, 16), DARK, 1, tilt)
        m.axle(d*6, -28, -27, 25, 6, TAN, end=GOLD)
        m.axle(d*6, -3, -27, 9, 6, BRASS, taper=.37)
    return m


def build(folder):
    collection = bpy.data.collections.new("DART")
    bpy.context.scene.collection.children.link(collection)
    root = bpy.data.objects.new("Rig_dart", None)
    collection.objects.link(root)
    material = paint_material()
    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    for label, part in [("DartFrame", frame()), ("DartMagazine", magazine()), ("DartBolt", slide())]:
        model = part.object(label, collection, root, material)
        model.select_set(True)
    bpy.context.view_layer.objects.active = root
    bpy.context.view_layer.update()
    target = folder / "dart.glb"
    status = bpy.ops.export_scene.gltf(
        filepath=str(target), export_format="GLB", use_selection=True,
        export_yup=True, export_vertex_color="ACTIVE", export_animations=False,
        export_texcoords=False, export_tangents=False, export_cameras=False, export_lights=False,
    )
    if "FINISHED" not in status:
        raise RuntimeError(f"Export failed for {target}")


if __name__ == "__main__":
    build(Path(sys.argv[sys.argv.index("--")+1]) if "--" in sys.argv else HERE.parent / "art" / "arsenal")
