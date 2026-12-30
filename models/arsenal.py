"""Dusk Relay. Build the two weapons and first-person gloves from faceted parts.

Blender's +Y is the line of sight. The origin lies over the trigger.
In Blender use runpy.run_path(path)["build"]() for editable objects. Running
the file directly also writes the three game assets into art/arsenal.
"""
from pathlib import Path
from math import cos, sin, tau, radians
from functools import lru_cache

import bpy
from mathutils import Vector, Euler, Matrix
from mathutils.bvhtree import BVHTree

INK = "101821"
RUBBER = "202731"
DARK = "2b3741"
STEEL = "455662"
GUN = "697e88"
SILVER = "9eb1b9"
IVORY = "dde7dc"
BONE = "b9c9c7"
ICE = "9ffff4"
TEAL = "18e9d8"
DEEP = "136067"
GOLD = "ffb236"
LAVA = "ff712e"
ORANGE = "d44c1f"
RUST = "8d3521"
BRASS = "e8ad57"
TAN = "a57943"
HIDE = "74533a"
GLOVE = "38363a"
NYLON = "493f3b"


@lru_cache(None)
def linear(code):
    def channel(at):
        s = int(code[at:at + 2], 16) / 255
        return s / 12.92 if s < .04045 else ((s + .055) / 1.055) ** 2.4
    return (channel(0), channel(2), channel(4), 1.0)


def paint_material():
    material = bpy.data.materials.new("Arsenal • baked enamel")
    if material.node_tree is None:
        material.use_nodes = True
    nodes = material.node_tree.nodes
    color = nodes.new("ShaderNodeVertexColor")
    color.layer_name = "Paint"
    color.location = (-480, 210)
    shader = nodes.get("Principled BSDF")
    shader.inputs["Metallic"].default_value = .18
    shader.inputs["Roughness"].default_value = .49
    material.node_tree.links.new(color.outputs["Color"], shader.inputs["Base Color"])
    return material


def frame(start, end):
    forward = (Vector(end) - Vector(start)).normalized()
    right = forward.cross(Vector((0, 0, 1)))
    if right.length < .01:
        right = forward.cross(Vector((0, 1, 0)))
    right.normalize()
    up = right.cross(forward).normalized()
    return Matrix((right, forward, up)).transposed()


def rotation(degrees):
    return Euler(tuple(map(radians, degrees)), "XYZ").to_matrix()


def octagon(w, h, cut):
    a, b = w * .5, h * .5
    k = min(cut, a * .95, b * .95)
    return [(-a + k, -b), (a - k, -b), (a, -b + k), (a, b - k),
            (a - k, b), (-a + k, b), (-a, b - k), (-a, -b + k)]


class Part:
    """One rigid part, single draw call. Paint is on the face corners."""

    def __init__(self):
        self.vertices = []
        self.faces = []
        self.colors = []

    def face(self, ids, paint):
        self.faces.append(tuple(ids))
        self.colors.extend([linear(paint)] * len(ids))

    def loft(self, loops, paint, end=None, start=None):
        a, b = loops[0], loops[-1]
        normal = (a[1] - a[0]).cross(a[2] - a[1])
        if normal.dot(b[0] - a[0]) < 0:
            loops = [list(reversed(points)) for points in loops]
        sides = len(a)
        first = len(self.vertices)
        self.face(range(first + sides - 1, first - 1, -1), start or paint)
        for i, points in enumerate(loops):
            at = len(self.vertices)
            self.vertices.extend(points)
            if not i:
                continue
            for j in range(sides):
                k = (j + 1) % sides
                self.face([at + j - sides, at + k - sides, at + k, at + j], paint)
        self.face(range(at, at + sides), end or paint)

    def shell(self, sections, paint, end=None, start=None):
        """Longitudinal panels, (y, z, width, height, bevel[, x])."""
        loops = []
        for y, z, w, h, edge, *x in sections:
            offset = x[0] if x else 0
            loops.append([Vector((u + offset, y, z + v)) for u, v in octagon(w, h, edge)])
        self.loft(loops, paint, end, start)

    def plate(self, x, depth, profile, paint):
        self.loft([[Vector((xx, y, z)) for y, z in profile] for xx in (x - depth / 2, x + depth / 2)], paint)

    def box(self, pos, size, paint, chamfer=0, angle=None):
        x, y, z = size
        matrix = rotation(angle) if angle else Matrix.Identity(3)
        p = Vector(pos)
        bevel = min(chamfer, x * .45, y * .45, z * .45)
        if bevel:
            cross = octagon(x, z, bevel)
            ends = octagon(x - bevel * 1.3, z - bevel * 1.3, bevel * .4)
            keys = [(-y / 2, ends), (-y / 2 + bevel, cross), (y / 2 - bevel, cross), (y / 2, ends)]
        else:
            cross = [(-x / 2, -z / 2), (x / 2, -z / 2), (x / 2, z / 2), (-x / 2, z / 2)]
            keys = [(-y / 2, cross), (y / 2, cross)]
        self.loft([[p + matrix @ Vector((u, j, v)) for u, v in outline] for j, outline in keys], paint)

    def span(self, a, b, w, h, paint, cut=3, taper=1):
        m = frame(a, b)
        self.loft([[Vector(p) + m @ Vector((x * t, 0, z * t)) for x, z in octagon(w, h, cut)]
                   for p, t in ((a, 1), (b, taper))], paint)

    def rod(self, a, b, radius, paint, sides=10, taper=1, end=None):
        m = frame(a, b)
        rim = [m @ Vector((radius * cos((i + .5) * tau / sides), 0,
                           radius * sin((i + .5) * tau / sides))) for i in range(sides)]
        self.loft([[Vector(p) + v * s for v in rim] for p, s in ((a, 1), (b, taper))], paint, end)

    def axle(self, x, y, z, depth, radius, paint, **kw):
        self.rod((x, y, z), (x, y + depth, z), radius, paint, **kw)

    def fastener(self, x, y, z, radius=4.5):
        d = 1 if x >= 0 else -1
        self.rod((x - d * 1.5, y, z), (x + d, y, z), radius, DARK, 8)
        self.rod((x + d * .8, y, z), (x + d * 1.2, y, z), radius * .55, INK, 6)

    def bake_crevices(self):
        # Radii are measured in the same authoring units as the bevels. Sample
        # only within this moving part, so the pump never leaves a false shadow.
        tree = BVHTree.FromPolygons(self.vertices, self.faces)
        colors = []
        k = 0
        ring = [(cos(j * tau / 8), sin(j * tau / 8), .67 if j % 2 else .34)
                for j in range(8)]
        for face in self.faces:
            points = [self.vertices[j] for j in face]
            center = sum(points, Vector()) / len(face)
            n = (points[1] - points[0]).cross(points[2] - points[1]).normalized()
            u = (points[1] - points[0]).normalized()
            v = n.cross(u)
            rays = [n] + [(u * dx + v * dy + n * h).normalized() for dx, dy, h in ring]
            for point in points:
                color = self.colors[k]
                k += 1
                if max(color[:3]) > .8:
                    colors.extend(color)
                    continue
                start = point.lerp(center, .16) + n * .36
                shadow = 0.0
                for direction in rays:
                    distance = tree.ray_cast(start, direction, 56.0)[3]
                    if distance is not None:
                        shadow += 1.0 - distance / 56
                brightness = max(.38, 1.0 - .082 * shadow)
                colors.extend([color[0] * brightness, color[1] * brightness,
                               color[2] * brightness, 1.0])
        return colors

    def object(self, name, collection, root, material):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([v * .001 for v in self.vertices], [], self.faces)
        mesh.update()
        if mesh.validate():
            raise ValueError(f"{name} contains invalid faces")
        paint = mesh.color_attributes.new(name="Paint", type="FLOAT_COLOR", domain="CORNER")
        paint.data.foreach_set("color", self.bake_crevices())
        mesh.materials.append(material)
        obj = bpy.data.objects.new(name, mesh)
        collection.objects.link(obj)
        obj.parent = root
        return obj


def stock_and_handle(m, strip, cover):
    # Adjustable butt pad and twin braces.
    m.box((0, -267, -43), (55, 24, 132), RUBBER, 7, (7, 0, 0))
    m.box((0, -253, -43), (51, 19, 127), STEEL, 6, (7, 0, 0))
    for z in range(-88, 14, 14):
        m.box((0, -279 - (z + 43) * .12, z), (44, 5, 6), INK)
    m.plate(0, 47, [(-254, 15), (-208, 22), (-173, -12), (-244, -99)], DARK)
    m.axle(0, -241, -7, 199, 22, STEEL, sides=12)
    m.axle(0, -168, -7, 99, 18, GUN, sides=12)
    m.axle(0, -102, -7, 78, 30, RUBBER, sides=12)
    m.axle(0, -120, -7, 20, 25, STEEL, sides=12)
    m.axle(0, -125, -7, 8, 26, INK, sides=12)
    m.box((0, -188, 10), (58, 112, 28), cover, 9)
    m.box((0, -184, 20), (56, 103, 14), DARK, 5)
    m.box((0, -135, 8), (59, 8, 29), strip, 3)
    m.span((0, -231, -85), (0, -82, -28), 25, 16, DARK, 4)
    m.span((0, -221, -79), (0, -109, -37), 26, 6, GUN, 2)
    for d in (-1, 1):
        m.fastener(d * 24, -225, -19, 7)
        m.fastener(d * 24, -224, -61, 4)
    m.plate(0, 32, [(-29, -23), (38, -28), (11, -68), (-16, -162),
                    (-60, -150), (-43, -60)], DARK)
    m.box((0, -27, -105), (38, 45, 99), RUBBER, 7, (-15, 0, 0))
    for i in range(5):
        m.box((0, -15 - i * 5, -63 - i * 19), (39, 49, 5), STEEL, 2, (-15, 0, 0))
    m.box((0, -42, -154), (43, 58, 18), INK, 5, (-15, 0, 0))
    # Trigger and guard.
    m.box((0, 40, -85), (15, 71, 8), DARK, 2)
    m.box((0, 77, -63), (15, 8, 50), DARK, 2, (11, 0, 0))
    m.plate(0, 10, [(20, -38), (31, -42), (26, -60), (30, -70),
                    (38, -73), (30, -74), (17, -63)], GUN)


def pulse():
    m = Part()
    stock_and_handle(m, TEAL, GUN)
    m.shell([(-90, -5, 67, 68, 11), (-66, -4, 82, 91, 13),
             (44, -3, 82, 101, 12), (200, 0, 75, 96, 13), (239, 0, 58, 72, 10)], DARK)
    m.box((0, 45, -32), (68, 216, 39), RUBBER, 7)
    m.box((0, 131, -50), (63, 91, 35), GUN, 6, (6, 0, 0))
    # Cell pack.
    m.box((0, 142, -114), (53, 73, 124), STEEL, 9, (11, 0, 0))
    m.box((0, 153, -169), (58, 82, 19), RUBBER, 5, (11, 0, 0))
    m.box((0, 151, -158), (55, 76, 8), TEAL, 3, (11, 0, 0))
    for side in (-1, 1):
        for i in range(3):
            m.box((side * 27, 119 + i * 15, -107), (3, 8, 75), RUBBER, 1, (11, 0, 0))
        m.box((side * 29, 162, -109), (3, 4, 62), DEEP, 0, (11, 0, 0))
    # Enamel receiver. The small inset horizontal cooling vanes sit in
    # a charcoal recess between the lower chassis and the light upper cover.
    m.shell([(-70, 24, 75, 26, 10), (-50, 20, 99, 61, 14),
             (112, 20, 98, 61, 14), (153, 20, 94, 49, 14), (188, 20, 83, 35, 10)], BONE)
    m.box((0, 7, 33), (75, 122, 42), IVORY, 9)
    for d in (-1, 1):
        m.plate(d * 49, 5, [(-44, 8), (30, 8), (45, -6), (97, -6),
                             (82, -25), (-38, -25), (-49, -10)], STEEL)
        m.plate(d * 51, 5, [(-49, 30), (32, 30), (13, 14), (-48, 14)], DARK)
        m.plate(d * 54, 2, [(-39, 26), (14, 26), (6, 20), (-39, 20)], TEAL)
        m.box((d * 53, -11, 23), (2, 4, 10), INK)
        m.box((d * 51, 89, 15), (5, 72, 24), GUN, 2)
        for i in range(5):
            m.box((d * 54, 62 + i * 13, 15), (4, 6, 20), RUBBER, 1, (-22, 0, 0))
        m.plate(d * 51, 5, [(-31, -9), (-21, -19), (-6, -19), (-15, -9)], ORANGE)
        m.plate(d * 51, 6, [(-17, -9), (-8, -19), (2, -19), (-6, -9)], LAVA)
        m.fastener(d * 52, -38, -15)
        m.fastener(d * 52, 23, -12)
        m.box((d * 43, 178, 8), (13, 62, 54), ORANGE, 4)
        for j in range(3):
            m.box((d * 50, 163 + j * 13, 10), (4, 5, 31), LAVA, 1, (-16, 0, 0))
        m.fastener(d * 49, 200, -8, 5)
    # Rear readout and locking lugs.
    m.box((0, -73, 24), (83, 42, 55), STEEL, 7)
    m.box((0, -90, 34), (79, 24, 42), GUN, 6, (-18, 0, 0))
    m.box((0, -102, 38), (66, 6, 31), INK, 2, (-18, 0, 0))
    m.box((0, -106, 39), (56, 3, 23), DEEP, 1, (-18, 0, 0))
    m.box((0, -108, 40), (54, 2, 20), RUBBER, 1, (-18, 0, 0))
    for i in range(5):
        m.box((-19 + i * 9.5, -110, 40), (6, 2, 13), ICE if i < 4 else TEAL, 0,
              (-18, 12, 0))
    for d in (-1, 1):
        m.box((d * 39, -64, 13), (17, 60, 42), GUN, 5)
        m.box((d * 39, -94, 15), (9, 6, 16), ORANGE, 2)
        m.fastener(d * 48, -78, 19, 4)
        m.fastener(d * 48, -59, 19, 3)
    m.box((0, 53, 49), (41, 216, 14), STEEL, 5)
    for i in range(16):
        m.box((0, -44 + i * 13, 57), (41, 8, 6), GUN if i % 2 else DARK, 1.7)
    # Open sight with two illuminated rear posts and a distant front pin.
    m.box((0, 35, 64), (71, 70, 16), RUBBER, 4)
    m.box((0, 34, 71), (67, 57, 8), STEEL, 2)
    for d in (-1, 1):
        m.span((d * 30, 26, 64), (d * 23, 23, 97), 15, 20, GUN, 4)
        m.box((d * 22, 12, 88), (8, 5, 11), ICE, 1)
        m.box((d * 31, 39, 73), (13, 26, 15), DARK, 3)
        m.fastener(d * 38, 43, 73, 4)
    m.box((0, -3, 67), (26, 9, 6), TEAL, 1.5)
    # Forward shroud, hand stop and heat sinks.
    m.axle(0, 191, 2, 409, 24, INK, sides=12)
    m.box((0, 300, -39), (56, 184, 47), STEEL, 7)
    m.box((0, 303, -58), (53, 143, 38), RUBBER, 8)
    for y in range(246, 363, 15):
        m.box((0, y, -56), (57, 7, 35), DARK, 3)
    m.shell([(209, 4, 73, 77, 12), (227, 4, 84, 83, 17),
             (393, 4, 76, 79, 14), (428, 4, 64, 64, 11)], DARK)
    m.box((0, 310, 35), (62, 191, 20), IVORY, 7)
    for d in (-1, 1):
        m.box((d * 39, 310, 8), (10, 162, 34), BONE, 4)
        m.box((d * 45, 309, 11), (4, 149, 16), INK, 1)
        m.box((d * 47, 310, 12), (2, 143, 6), TEAL)
        for y in range(245, 389, 23):
            m.box((d * 49, y, 11), (3, 10, 22), STEEL, 1, (-14, 0, 0))
    for i in range(7):
        m.box((0, 239 + 22 * i, 46), (36, 11, 4), DARK, 1.8)
    m.box((0, 423, 7), (80, 37, 75), GUN, 9)
    m.box((0, 423, 44), (38, 29, 16), DARK, 4)
    m.box((0, 422, 61), (11, 17, 23), INK, 2)
    m.box((0, 419, 75), (8, 10, 12), GOLD, 2)
    for i in range(5):
        m.axle(0, 442 + i * 16, 2, 10, 30, STEEL, sides=12)
    m.axle(0, 521, 2, 24, 29, GUN, sides=12)
    m.axle(0, 541, 2, 9, 30, TEAL, sides=12)
    m.axle(0, 557, 2, 29, 24, DARK, sides=12)
    m.axle(0, 575, 2, 80, 35, STEEL, sides=10, taper=.92)
    for d in (-1, 1):
        for y in [591, 612, 633]:
            m.box((d * 32, y, 1), (6, 9, 21), INK, 2)
    m.axle(0, 653, 2, 8, 31, DARK, sides=12)
    m.axle(0, 660, 2, 2, 22, GUN, sides=12, end=INK)
    m.axle(0, 662, 2, 1, 12, DEEP, sides=12)
    return m


def scatter():
    m, pump = Part(), Part()
    stock_and_handle(m, LAVA, RUST)
    # Large rounded receiver and a separate chassis below the twin tubes.
    m.shell([(-94, -15, 70, 71, 13), (-55, -9, 108, 108, 20),
             (59, -8, 116, 113, 24), (142, -1, 106, 101, 19), (214, 0, 98, 87, 16)], STEEL)
    m.box((0, 82, -42), (73, 247, 37), DARK, 7)
    m.box((0, -55, 10), (94, 38, 73), DARK, 11)
    m.box((0, -78, 21), (83, 27, 46), INK, 7)
    m.box((0, -91, 31), (76, 17, 39), ORANGE, 5, (-18, 0, 0))
    m.box((0, -101, 34), (63, 6, 30), RUST, 2, (-18, 0, 0))
    m.box((0, -105, 35), (60, 4, 24), DARK, 2, (-18, 0, 0))
    for d in (-1, 1):
        m.box((d * 6, -109, 36), (6, 3, 15), IVORY, 0, (-18, 12, 0))
        m.box((d * 22, -109, 36), (7, 3, 8), GOLD, 0, (-18, 0, 0))
        m.box((d * 48, -42, 13), (13, 52, 48), TAN, 4)
        m.fastener(d * 55, -47, 21, 6)
    m.shell([(-51, 35, 83, 24, 7), (-37, 39, 101, 30, 8),
             (78, 40, 105, 29, 9), (133, 38, 99, 24, 8)], RUST)
    m.box((0, 28, 48), (88, 125, 19), ORANGE, 7)
    m.box((0, 24, 56), (57, 98, 9), DARK, 4)
    for i in range(5):
        m.box((0, -16 + i * 19, 61), (44, 9, 6), GUN, 1)
    for d in (-1, 1):
        m.box((d * 40, 23, 55), (10, 78, 6), LAVA, 2)
        m.plate(d * 55, 8, [(-52, 22), (-32, 38), (58, 38), (101, 12), (100, -23),
                             (82, -30), (-40, -30)], ORANGE)
        m.box((d * 60, 16, -1), (6, 124, 45), RUST, 2)
        m.plate(d * 55, 10, [(100, -22), (148, -22), (167, -9), (167, 21),
                              (144, 30), (100, 30)], TAN)
        m.fastener(d * 60, 145, 8, 7)
        m.fastener(d * 60, 119, -6, 6)
    # A cartridge rack on the exposed side of the receiver.
    m.box((-66, 12, 1), (14, 131, 47), RUBBER, 5)
    for i in range(4):
        y = -29 + 29 * i
        m.rod((-76, y - 4, -36), (-76, y + 6, 24), 12, ORANGE if i != 3 else LAVA)
        m.rod((-76, y - 5, -37), (-76, y - 4, -33), 11, RUST)
        m.rod((-76, y + 6, 22), (-76, y + 8, 38), 12, BRASS)
        m.rod((-76, y + 8, 37), (-76, y + 8, 40), 13, TAN, end=BRASS)
        m.rod((-76, y + 8, 40), (-76, y + 8, 41), 5, DARK)
        m.rod((-76, y - 1, -12), (-76, y + 1, 3), 13.2, DARK)
    m.box((66, 13, 2), (9, 88, 27), INK, 3)
    m.box((69, 16, 2), (6, 78, 18), GUN, 2)
    m.rod((65, -12, 1), (81, -12, 1), 9, BRASS, 8)
    m.box((84, -12, 1), (8, 28, 18), DARK, 3)
    m.box((0, 100, 52), (40, 52, 11), STEEL, 3)
    for d in (-1, 1):
        m.box((d * 17, 91, 67), (17, 28, 30), DARK, 3)
        m.box((d * 17, 76, 74), (8, 5, 6), GOLD, 1)
    # Hinged brass throat and the two independently outlined barrels.
    for y in (144, 179):
        m.box((0, y, 4), (121, 21, 98), DARK, 8)
        m.box((0, y - 1, 16), (124, 13, 86), ORANGE, 6)
        m.box((0, y - 1, 59), (90, 12, 4), LAVA, 1.8)
    for d in (-1, 1):
        x = d * 27
        m.axle(x, 168, 9, 478, 25.8, GUN, sides=14)
        m.axle(x, 197, 9, 168, 27, STEEL, sides=14)
        m.axle(x, 201, 9, 14, 27.8, TAN, sides=14)
        m.axle(x, 349, 9, 18, 27.8, TAN, sides=14)
        for y in range(236, 337, 21):
            m.axle(x, y, 9, 6, 28, DARK, sides=14)
        for y in [421, 469]:
            m.axle(x, y, 9, 9, 26.4, SILVER, sides=14)
        m.axle(x, 563, 9, 92, 27.8, DARK, sides=14)
        m.axle(x, 580, 9, 14, 28.1, TAN, sides=14)
        m.axle(x, 640, 9, 18, 28.4, STEEL, sides=14)
        m.axle(x, 658, 9, 4, 26.9, GUN, sides=14)
        m.axle(x, 661, 9, 2, 20.5, RUBBER, sides=14, end=INK)
        m.box((x + d * 24, 602, 9), (6, 9, 22), INK, 2)
        m.box((x + d * 24, 624, 9), (6, 9, 22), INK, 2)
    m.box((0, 341, 24), (14, 340, 22), INK, 4)
    m.box((0, 365, 35), (8, 335, 4), BRASS, 1)
    m.box((0, 540, 5), (115, 39, 78), STEEL, 7)
    m.box((0, 541, 6), (117, 18, 78), ORANGE, 5)
    m.box((0, 547, 53), (22, 38, 20), DARK, 4)
    m.box((0, 545, 67), (9, 10, 15), GOLD, 2)
    m.axle(0, 177, -39, 357, 16, RUBBER)
    m.axle(0, 396, -39, 127, 19, GUN)
    m.axle(0, 497, -39, 47, 21, DARK)
    # Pump travel stays below the receiver so the supporting hand can move.
    pump.box((0, 317, -53), (70, 170, 53), RUST, 9)
    pump.box((0, 319, -61), (70, 163, 42), ORANGE, 9)
    for y in range(253, 395, 18):
        pump.box((0, y, -59), (75, 10, 55), DARK, 4)
    for y in (228, 407):
        pump.box((0, y, -53), (84, 21, 68), RUBBER, 6)
        pump.box((0, y, -51), (85, 8, 72), TAN, 3)
    return m, pump


def forearm(m, wrist, elbow, left):
    a, b = Vector(wrist), Vector(elbow)
    r = frame(a, b)
    # Forearm silhouette narrows at the wrist. The cuff, fabric folds and
    # curved guard each have their own offset along the forearm's axis.
    def point(t, u=0, v=0):
        return a.lerp(b, t) + r @ Vector((u, 0, v))
    def band(t0, t1, w0, w1, h0, h1, color, shift=0):
        m.loft([[point(t, u, v + shift) for u, v in octagon(w, h, min(h, w) * .31)]
                for t, w, h in ((t0, w0, h0), (t1, w1, h1))], color)
    band(.00, .28, 68, 89, 58, 80, GLOVE)
    band(.22, 1.0, 90, 116, 81, 112, NYLON)
    band(.86, 1.05, 105, 119, 106, 112, GLOVE)
    band(.07, .16, 80, 87, 73, 78, INK)
    band(.09, .135, 85, 88, 77, 80, STEEL)
    band(.14, .17, 89, 90, 80, 81, LAVA)
    band(.18, .24, 89, 92, 79, 84, RUBBER)
    band(.24, .69, 91, 110, 82, 102, DARK)
    for i in range(4):
        t = .70 + .041 * i
        band(t, t + .037, 106 + i * 3, 114 + i, 101 + i, 112, NYLON if i % 2 else HIDE)
    for t in (.26, .59):
        band(t, t + .065, 101 + 22 * t, 102 + 22 * t, 90 + 26 * t, 93 + 26 * t, RUBBER)
    band(.268, .303, 108, 110, 102, 102, STEEL)
    # Dorsal shell, contrasting chamfers and raised woven strip.
    band(.31, .56, 72, 81, 24, 33, GUN, 40)
    band(.34, .55, 67, 74, 20, 32, BONE, 45)
    m.span(point(.35, 0, 55), point(.535, 0, 62), 23, 5, RUBBER, 2)
    for i in range(3):
        t = .365 + i * .048
        m.span(point(t, -3, 58 + i * 2), point(t + .026, 0, 59 + i * 2),
               14, 4, TEAL if left else LAVA, 1)
    for i in (-1, 1):
        m.span(point(.335, i * 43, 21), point(.57, i * 46, 22), 12, 22, STEEL, 4)
        m.span(point(.355, i * 49, 25), point(.55, i * 53, 26), 5, 8, TAN, 2)


def left_glove():
    m = Part()
    forearm(m, (-52, 245, -103), (-365, -108, -262), True)
    m.span((-60, 241, -100), (-51, 305, -79), 72, 58, GLOVE, 19, 1.05)
    m.span((-52, 274, -90), (-39, 348, -75), 71, 60, NYLON, 19, .82)
    m.span((-33, 263, -90), (-20, 347, -92), 75, 49, GLOVE, 15)
    # Four independently bent fingers wrap around the underside and far side.
    for i in range(4):
        y = 273 + 20 * i
        z = (-2, -3, -1, 1)[i]
        length = (.82, .97, 1.0, .92)[i]
        m.span((-43, y, -76), (-13, y, -99 + z), 20, 28, NYLON, 6)
        m.span((-31, y - 1, -91), (9, y, -102 + z), 18, 25, RUBBER, 6)
        m.span((3, y, -99 + z), (35 * length, y + 1, -91 + z), 19, 23, GLOVE, 5)
        m.span((27 * length, y + 1, -95), (46, y + 2, -69), 19, 22, NYLON, 6)
        m.span((45, y + 2, -75), (46, y + 1, -51 + (1 - length) * 55), 18, 19, GLOVE, 5, .82)
        m.box((-66, y, -78 + z), (29, 19, 23), DARK, 5, (0, -30, -10))
        m.box((-78, y, -76 + z), (11, 15, 15), GUN, 4, (0, -21, -10))
        m.box((-80, y - 4, -72 + z), (7, 4, 10), TAN, 1, (0, -21, -10))
    # Thumb and thenar pad in silhouette along the hand stop.
    m.span((-70, 254, -79), (-62, 279, -44), 40, 45, GLOVE, 11)
    m.span((-61, 270, -53), (-59, 300, -24), 33, 32, NYLON, 10)
    m.span((-60, 291, -28), (-58, 321, -19), 31, 31, HIDE, 10, .94)
    m.span((-58, 317, -19), (-53, 340, -20), 28, 28, GLOVE, 8, .83)
    m.span((-70, 238, -69), (-62, 277, -31), 27, 18, DARK, 6)
    m.span((-70, 237, -63), (-64, 263, -37), 19, 11, GUN, 4)
    m.span((-70, 242, -55), (-66, 253, -44), 5, 6, IVORY, 2)
    m.span((-62, 272, -31), (-59, 291, -16), 21, 12, HIDE, 4)
    m.span((-57, 298, -13), (-55, 318, -5), 19, 9, DARK, 3)
    m.span((-53, 321, -6), (-52, 335, -8), 16, 6, GUN, 2)
    m.plate(-84, 10, [(248, -89), (254, -72), (270, -61), (291, -62),
                      (281, -91), (264, -101)], RUBBER)
    m.plate(-90, 4, [(252, -87), (259, -74), (270, -69), (277, -69),
                     (273, -87), (265, -95)], GUN)
    return m


def right_glove(blade=False):
    m = Part()
    if not blade:
        forearm(m, (39, -69, -131), (214, -370, -265), False)
    else:
        # Rounded wrist plug hides the joint through pronation.
        m.rod((39, -48, -111), (39, -86, -143), 33, GLOVE, 12)
    m.span((45, -72, -131), (37, -28, -91), 75, 63, NYLON, 18)
    m.span((37, -47, -99), (33, 2, -94), 53, 80, GLOVE, 16)
    m.span((32, -43, -87), (27, -31, -52), 49, 43, NYLON, 12)
    m.span((35, -44, -58), (-29, -41, -52), 28, 29, GLOVE, 9)
    m.span((-23, -42, -55), (-29, -6, -61), 26, 22, HIDE, 7)
    m.span((-29, -10, -62), (-29, 11, -66), 25, 22, RUBBER, 6)
    for i in range(3):
        y, z = -6 + 6 * i, -132 + 19 * i
        m.span((39, -27, z), (28, y, z), 24, 21, GLOVE, 6)
        m.span((31, y, z), (4, y + 13, z), 21, 19, NYLON, 5)
        m.span((8, y + 12, z), (-19, y + 9, z), 20, 19, GLOVE, 6)
        m.span((-14, y + 11, z), (-28, y - 9, z), 18, 18, RUBBER, 5)
        m.box((52, -1, z), (17, 24, 15), STEEL, 5)
    if blade:
        # Wrap around the handle just behind the guard, tucked under the thumb.
        m.span((37, -23, -73), (30, 11, -74), 24, 21, GLOVE, 7)
        m.span((31, 11, -74), (8, 24, -76), 22, 21, NYLON, 6)
        m.span((11, 24, -76), (-18, 19, -76), 22, 20, GLOVE, 5)
        m.span((-15, 20, -76), (-28, 1, -75), 18, 18, RUBBER, 5)
        m.box((49, 5, -73), (15, 22, 15), STEEL, 4)
        return m
    # Index finger curls separately to meet the trigger.
    m.span((41, -14, -71), (38, 20, -58), 26, 22, GLOVE, 7)
    m.span((37, 18, -58), (13, 42, -59), 22, 21, NYLON, 6)
    m.span((14, 40, -59), (-3, 35, -62), 18, 18, GLOVE, 6)
    return m


def build(export_dir=None):
    """Add three editable asset groups. Only export when requested."""
    scene = bpy.context.scene
    material = paint_material()
    scatter_body, handguard = scatter()
    groups = {
        "pulse": [("PulseFrame", pulse())],
        "scatter": [("ScatterFrame", scatter_body), ("Pump", handguard)],
        "grip": [("TriggerHand", right_glove()), ("SupportHand", left_glove())],
    }
    roots = {}
    selected = list(bpy.context.selected_objects)
    active = bpy.context.view_layer.objects.active
    try:
        for name, parts in groups.items():
            collection = bpy.data.collections.new("Arsenal • " + name)
            scene.collection.children.link(collection)
            root = bpy.data.objects.new("Rig_" + name, None)
            collection.objects.link(root)
            root.empty_display_size = .02
            objects = [root]
            roots[name] = root
            for part_name, part in parts:
                obj = part.object(part_name, collection, root, material)
                objects.append(obj)
            if export_dir is None:
                continue
            folder = Path(export_dir).resolve()
            folder.mkdir(parents=True, exist_ok=True)
            bpy.context.view_layer.update()
            for item in bpy.context.selected_objects:
                item.select_set(False)
            for item in objects:
                item.select_set(True)
            bpy.context.view_layer.objects.active = root
            status = bpy.ops.export_scene.gltf(
                filepath=str(folder / (name + ".glb")),
                export_format="GLB", use_selection=True, export_yup=True,
                export_vertex_color="ACTIVE", export_animations=False,
                export_texcoords=False, export_tangents=False,
                export_cameras=False, export_lights=False,
            )
            if "FINISHED" not in status:
                raise RuntimeError(f"Could not export {name}")
            print(f"Built {name} with {sum(len(m.faces) for _, m in parts)} faces")
    finally:
        if export_dir is not None:
            for item in bpy.context.selected_objects:
                item.select_set(False)
            for item in selected:
                item.select_set(True)
            bpy.context.view_layer.objects.active = active
    return roots


if __name__ == "__main__":
    build(Path(__file__).resolve().parents[1] / "art" / "arsenal")
