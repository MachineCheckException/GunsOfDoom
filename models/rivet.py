"""Build only Dusk Relay's RIVET. Run in a clean background Blender:

  blender -b --factory-startup --python-exit-code 1 -P models/rivet.py
  blender -b --factory-startup --python-exit-code 1 -P models/weapon_icons.py -- art/ui/weapons rivet

The trigger and hand stop use the original operator pivots. The belt and
box travel together so a replacement can use the same painted mesh.
"""
import sys
from pathlib import Path

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from arsenal import (
    Part, paint_material, stock_and_handle, BONE, DARK, GUN, INK, RUBBER,
    SILVER, STEEL, TEAL, ICE,
)

OXIDE = "6a2234"
RED = "c83343"
SCARLET = "ff5144"
CREAM = "fff0ce"
AMBER = "ffbb39"
BRASS = "efaf4d"
PRIMER = "ffe098"
COPPER = "c96b32"


def receiver(m):
    stock_and_handle(m, RED, OXIDE)
    m.plate(0, 60, [(-241, 18), (-218, 34), (-131, 35), (-83, 16),
                    (-100, -23), (-161, -17), (-239, 5)], DARK)
    m.shell([(-112, 6, 73, 62, 12), (-86, 0, 101, 100, 14),
             (203, 0, 104, 100, 15), (249, 4, 88, 82, 16)], STEEL)
    m.shell([(-109, 29, 79, 45, 11), (-73, 34, 111, 58, 13),
             (180, 34, 112, 58, 13), (216, 32, 99, 48, 10),
             (236, 30, 94, 36, 10)], OXIDE)
    # Ribbed rear block with a lit status chevron facing the player.
    m.box((0, -106, 20), (85, 24, 58), RED, 8)
    m.box((0, -119, 18), (62, 9, 41), RUBBER, 4)
    for sign in (-1, 1):
        m.box((sign * 11, -124, 26), (24, 3, 5), CREAM, 1, (0, -sign * 21, 0))
        m.box((sign * 11, -124, 13), (23, 3, 5), SCARLET, 1, (0, -sign * 21, 0))
        m.box((sign * 35, -118, 22), (5, 6, 23), GUN, 1)
        m.box((sign * 30, -184, 10), (6, 95, 10), RED, 2)
        m.plate(sign * 54, 7, [(-79, 35), (-59, 52), (125, 52), (102, 27),
                               (32, 27), (12, 16), (-67, 16)], RED)
        m.plate(sign * 58, 3, [(-60, 46), (34, 46), (21, 34), (-71, 34)], SCARLET)
        for i in range(3):
            m.box((sign * 59, 48 + i * 18, 40), (4, 10, 21), CREAM, 0, (-29, 0, 0))
        m.box((sign * 51, 8, 0), (12, 155, 22), RUBBER, 3)
        m.box((sign * 57, 8, 1), (3, 141, 9), INK)
        m.box((sign * 50, 11, -23), (12, 124, 18), DARK, 3)
        m.fastener(sign * 56, -36, -22)
        m.fastener(sign * 56, 49, -22)
        m.box((sign * 54, 185, 35), (9, 74, 34), RED, 4)
        m.fastener(sign * 59, 210, 34, 6)
        m.box((sign * 54, 219, -3), (10, 26, 44), RUBBER, 4)
    m.box((0, 151, -45), (111, 145, 35), RUBBER, 6)
    m.box((0, 151, -60), (118, 151, 13), GUN, 3)
    m.box((-59, 141, 1), (24, 112, 54), DARK, 4)
    m.box((-69, 141, -1), (13, 97, 30), INK, 3)
    m.box((-65, 141, 24), (25, 115, 11), RED, 3)
    m.box((54, 145, -1), (9, 106, 30), INK, 3)
    m.box((59, 147, 2), (7, 85, 13), GUN, 2)
    # A sequence of raised blocks breaks up the spine in first person.
    m.box((0, 58, 60), (58, 279, 13), RUBBER, 4)
    for y in range(-65, 200, 19):
        m.box((0, y, 67), (49, 11, 6), GUN, 1)


def sights(m):
    # No glass or baked crosshair. Only the game draws the aiming point.
    m.box((0, 39, 68), (92, 63, 13), DARK, 4)
    for d in (-1, 1):
        m.span((d * 48, 37, 70), (d * 44, 37, 145), 12, 39, STEEL, 3)
        m.span((d * 44, 37, 143), (d * 30, 37, 158), 12, 39, GUN, 3)
        m.box((d * 46, 26, 108), (9, 18, 47), RED, 3, (0, -d * 3, 0))
        m.box((d * 46, 16, 113), (5, 3, 16), ICE, 1)
        m.box((d * 53, 38, 84), (10, 33, 24), RUBBER, 3)
        m.fastener(d * 58, 38, 84, 7)
    m.box((0, 37, 159), (66, 39, 10), STEEL, 3)
    m.box((0, 17, 159), (44, 3, 4), RED, 1)
    m.box((0, 629, 54), (39, 32, 24), DARK, 4)
    m.box((0, 630, 76), (12, 21, 26), STEEL, 2)
    m.box((0, 627, 89), (12, 15, 7), TEAL, 1)


def jacket(m):
    # A large ventilated shroud and stepped collar leave a broad profile.
    m.axle(0, 223, 6, 547, 28, INK, sides=12)
    m.shell([(212, 4, 88, 82, 13), (254, 5, 95, 91, 13),
             (379, 5, 92, 88, 14), (409, 6, 84, 80, 14)], DARK)
    m.box((0, 306, -50), (63, 158, 53), RUBBER, 8)
    for i in range(7):
        m.box((0, 239 + 22 * i, -52), (68, 11, 50), STEEL, 3)
    m.box((0, 386, -44), (77, 19, 84), RED, 4)
    m.box((0, 316, 44), (64, 162, 21), RED, 5)
    for side in (-1, 1):
        m.plate(side * 46, 9, [(240, 26), (260, 41), (373, 39),
                                (398, 10), (368, -16), (247, -12)], RED)
        for i in range(5):
            m.box((side * 51, 269 + 22 * i, 11), (4, 12, 33), OXIDE, 1, (-22, 0, 0))
        m.box((side * 49, 313, -22), (5, 112, 7), AMBER, 1)
    m.axle(0, 396, 6, 257, 46, STEEL, sides=12)
    for y in (392, 614):
        m.axle(0, y, 6, 30, 52, DARK, sides=12)
        m.axle(0, y + 4, 6, 16, 53, RED, sides=12)
    for i in range(7):
        y = 436 + 26 * i
        m.box((0, y, 50), (33, 14, 7), INK, 2)
        for d in (-1, 1):
            m.box((d * 44, y, 8), (6, 15, 26), INK, 2)
            m.box((d * 47, y, 3), (2, 9, 6), OXIDE)
    for d in (-1, 1):
        m.box((d * 42, 516, -16), (10, 199, 9), GUN, 2)
    for y, length, radius, color in (
        (643, 22, 40, GUN), (664, 47, 31, INK), (675, 12, 33, AMBER),
        (700, 16, 38, DARK), (714, 81, 43, GUN), (716, 10, 45, RED),
        (790, 12, 45, DARK), (801, 6, 36, SILVER), (806, 3, 28, INK),
    ):
        m.axle(0, y, 6, length, radius, color, sides=12)
    for d in (-1, 1):
        for y in (737, 757, 777):
            m.box((d * 41, y, 6), (6, 11, 26), INK, 1, (-11, 0, 0))


def magazine():
    m = Part()
    m.box((-4, 151, -131), (137, 128, 162), RUBBER, 12)
    m.box((-4, 151, -138), (147, 140, 123), OXIDE, 11)
    m.box((-4, 151, -84), (152, 145, 27), RED, 6)
    m.box((-4, 151, -202), (148, 143, 28), STEEL, 6)
    for d in (-1, 1):
        x = -4 + d * 77
        m.box((x, 151, -148), (9, 115, 95), DARK, 5)
        m.box((x + d * 5, 151, -146), (5, 95, 74), STEEL, 3)
        m.box((x + d * 8, 151, -142), (4, 75, 43), RUBBER, 2)
        for i in range(3):
            m.box((x + d * 11, 130 + i * 21, -142), (4, 11, 32),
                  AMBER if i == 2 else BONE, 1, (-20, 0, 0))
        m.box((x, 151, -200), (8, 91, 9), AMBER, 2)
    for x in (-48, -22, 4, 30, 56):
        m.box((x, 81, -146), (12, 12, 83), DARK, 3)
    m.box((-4, 75, -93), (77, 14, 21), INK, 4)
    m.box((-4, 67, -93), (53, 5, 9), AMBER, 2)
    # The exposed arc is part of the cartridge box. Linking each case at
    # its waist leaves the brass heads readable from the camera behind it.
    belt = [(-83, -83), (-100, -72), (-112, -56), (-117, -36),
            (-114, -16), (-101, 0), (-82, 6), (-62, 6)]
    for a, b in zip(belt, belt[1:]):
        m.span((a[0], 135, a[1]), (b[0], 135, b[1]), 14, 17, DARK, 2)
    for x, z in belt:
        m.axle(x, 101, z, 63, 8.5, BRASS, sides=8)
        m.axle(x, 98, z, 5, 9, PRIMER, sides=8)
        m.axle(x, 96, z, 3, 5, COPPER, sides=8)
        m.axle(x, 122, z, 9, 9.5, STEEL, sides=8)
        m.axle(x, 163, z, 19, 8.5, COPPER, sides=8, taper=0.25)
    return m


def bolt():
    m = Part()
    m.box((-59, 49, 1), (12, 64, 17), GUN, 3)
    m.rod((-57, 55, 1), (-96, 46, 7), 8, STEEL, sides=8)
    m.box((-99, 44, 9), (24, 40, 30), RED, 4)
    for i in range(3):
        m.box((-111, 33 + i * 11, 9), (4, 6, 21), DARK, 1)
    m.box((-99, 23, 11), (15, 4, 9), CREAM, 1)
    return m


def build():
    frame = Part()
    receiver(frame)
    jacket(frame)
    sights(frame)
    pieces = {"RivetFrame": frame, "RivetMagazine": magazine(), "RivetBolt": bolt()}
    collection = bpy.data.collections.new("RIVET")
    bpy.context.scene.collection.children.link(collection)
    root = bpy.data.objects.new("Rig_rivet", None)
    collection.objects.link(root)
    material = paint_material()
    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    for label, part in pieces.items():
        part.object(label, collection, root, material).select_set(True)
    bpy.context.view_layer.objects.active = root
    bpy.context.view_layer.update()
    target = HERE.parent / "art" / "arsenal" / "rivet.glb"
    status = bpy.ops.export_scene.gltf(
        filepath=str(target), export_format="GLB", use_selection=True,
        export_yup=True, export_vertex_color="ACTIVE", export_animations=False,
        export_texcoords=False, export_tangents=False, export_cameras=False, export_lights=False,
    )
    if "FINISHED" not in status:
        raise RuntimeError(f"Export failed for {target}")


if __name__ == "__main__":
    build()
