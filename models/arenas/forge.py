"""Shared modelling tools for the editable arenas.

Run from Blender in background mode. Local coordinates are X east, Y north,
Z up. Meshes, materials, UVs and vertex colours are saved in the .blend. The
small mesh stream is an intermediate file for bake.gd, not a game dependency.
"""
import bpy
import importlib
import json
from math import cos, sin, tau
from mathutils import Vector
from pathlib import Path
import struct
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.modules["forge"] = sys.modules[__name__]
OUTH = None
PLAN = {}
MATERIALS = {}
# Compact block-stencil alphabet. Each character has five columns.
LETTERS = {
    '0': '0e11131519110e', '1': '040c040404040e', '2': '1e01010e10101f',
    '3': '1e01010e01011e', '4': '02060a121f0202', '5': '1f10101e01011e',
    '6': '0f10101e11110e', '7': '1f010204080808', '8': '0e11110e11110e',
    '9': '0e11110f01011e', 'A': '0e11111f111111', 'B': '1e11111e11111e',
    'C': '0f10101010100f', 'D': '1e11111111111e', 'E': '1f10101e10101f',
    'F': '1f10101e101010', 'G': '0f10101711110e', 'H': '1111111f111111',
    'I': '0e04040404040e', 'J': '0702020202120c', 'K': '11121418141211',
    'L': '1010101010101f', 'M': '111b1515111111', 'N': '11191915131311',
    'O': '0e11111111110e', 'P': '1e11111e101010', 'Q': '0e11111115120d',
    'R': '1e11111e141211', 'S': '0f10100e01011e', 'T': '1f040404040404',
    'U': '1111111111110e', 'V': '11111111110a04', 'W': '1111111515150a',
    'X': '11110a040a1111', 'Y': '11110a04040404', 'Z': '1f01020408101f',
    '-': '0000001f000000', '/': '01020204080810', ' ': '00000000000000'
}


def rgb(color):
    if isinstance(color, str):
        return tuple(bytes.fromhex(color.lstrip('#')))
    return color


def shade(color, factor):
    return tuple(min(255, max(0, round(c * factor))) for c in rgb(color))


def add(a, b):
    return tuple(x + y for x, y in zip(a, b))


def mul(a, n):
    return tuple(x * n for x in a)


def axis(p, u, v, s=0, t=0):
    return add(p, add(mul(u, s), mul(v, t)))


UP = (0, 0, 1)
X = (1, 0, 0)
Y = (0, 1, 0)
W = (-1, 0, 0)
S = (0, -1, 0)


class Part:
    def __init__(self, name, group, surface='enamel'):
        self.name, self.group, self.surface = name, group, surface
        self.verts, self.faces, self.paint = [], [], []

    def face(self, points, color, bright=False):
        first = len(self.verts)
        self.faces.append(tuple(range(first, first + len(points))))
        self.verts.extend(points)
        self.paint.append((rgb(color), bright))

    def box(self, lo, hi, color):
        x0, y0, z0 = lo
        x1, y1, z1 = hi
        a, b = min(x0, x1), max(x0, x1)
        c, d = min(y0, y1), max(y0, y1)
        e, f = min(z0, z1), max(z0, z1)
        assert b > a and d > c and f > e, (lo, hi)
        corners = [(a, c, e), (b, c, e), (b, d, e), (a, d, e),
                   (a, c, f), (b, c, f), (b, d, f), (a, d, f)]
        for ids in ((3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5),
                    (2, 3, 7, 6), (3, 0, 4, 7)):
            self.face([corners[n] for n in ids], color)

    def cube(self, centre, size, color):
        h = mul(size, 0.5)
        self.box(add(centre, mul(h, -1)), add(centre, h), color)

    def beam(self, a, b, w, color, depth=None):
        d = (Vector(b) - Vector(a)).normalized()
        u = Vector(X) if abs(d.z) > .999 else d.cross(Vector(UP)).normalized()
        v = d.cross(u).normalized()
        self._profile(a, b, [tuple(u * (w * i / 2) + v * ((depth or w) * j / 2))
                              for i, j in [(-1, -1), (1, -1), (1, 1), (-1, 1)]], color)

    def pipe(self, a, b, r, color, n=8):
        d = (Vector(b) - Vector(a)).normalized()
        u = Vector(X) if abs(d.z) > .999 else d.cross(Vector(UP)).normalized()
        v = d.cross(u).normalized()
        self._profile(a, b, [tuple((u * cos(tau * i / n) + v * sin(tau * i / n)) * r)
                              for i in range(n)], color)

    def _profile(self, a, b, corners, color):
        lo = [add(a, p) for p in corners]
        hi = [add(b, p) for p in corners]
        self.face(lo[::-1], color)
        self.face(hi, color)
        for i in range(len(corners)):
            self.face([lo[i - 1], lo[i], hi[i], hi[i - 1]], color)

    def patch(self, p, u, v, width, height, color, bright=False):
        self.face([p, axis(p, u, v, width), axis(p, u, v, width, height),
                   axis(p, u, v, 0, height)], color, bright)

    def text(self, p, u, v, text, height, color, bright=False):
        pitch = height / 7
        for li, char in enumerate(text):
            bitmap = bytes.fromhex(LETTERS[char])
            for row, mask in enumerate(bitmap):
                col = 0
                while col < 5:
                    if not (mask & (16 >> col)):
                        col += 1
                        continue
                    stop = col + 1
                    while stop < 5 and (mask & (16 >> stop)):
                        stop += 1
                    origin = axis(p, u, v, (6 * li + col) * pitch, (6 - row) * pitch)
                    self.patch(origin, u, v, (stop - col) * pitch, pitch, color, bright)
                    col = stop

    def caution(self, p, u, v, length, height, spacing=.34,
                pale='f7be55', dark='29343e'):
        normal = tuple(Vector(u).cross(Vector(v)))
        self.patch(p, u, v, length, height, dark)
        front = add(p, mul(normal, .007))
        for i in range(int(length / spacing) - 1):
            t = i * spacing
            self.face([axis(front, u, v, t + spacing * k, height * h)
                       for k, h in [(0, 0), (.51, 0), (1.11, 1), (.6, 1)]], pale)

    def finish(self):
        if not self.verts:
            return
        group = bpy.data.collections.get(self.group)
        if not group:
            group = bpy.data.collections.new(self.group)
            bpy.context.scene.collection.children.link(group)
        mesh = bpy.data.meshes.new(self.name)
        origin = tuple((min(col) + max(col)) / 2 for col in zip(*self.verts))
        mesh.from_pydata([add(v, mul(origin, -1)) for v in self.verts], [], self.faces)
        mesh.update()
        obj = bpy.data.objects.new(self.name, mesh)
        group.objects.link(obj)
        obj.location = origin
        obj['surface'] = self.surface
        obj.data.materials.append(MATERIALS[self.surface])
        tint = mesh.color_attributes.new(name="Finish", type="BYTE_COLOR", domain="CORNER")
        uv = mesh.uv_layers.new(name="Paint")
        shades, coords = [], []
        x0, y0, x1, y1 = PLAN['bounds']
        for face, (color, bright) in zip(mesh.polygons, self.paint):
            n = face.normal
            # Deliberately bake readability into the palette so the mobile
            # renderer does not need shadow maps or per-pixel point lights.
            diffuse = max(0, n.dot(Vector((-.40, -.53, .74))))
            light = .81 + .37 * diffuse + .07 * n.z
            if PLAN['name'] == "factory":
                light = .84 + .24 * max(0, n.z) + .13 * abs(n.x)
            for loop in face.loop_indices:
                px, py, pz = self.verts[mesh.loops[loop].vertex_index]
                if self.surface == "deck":
                    a, b = (px - x0) / (x1 - x0), (py - y0) / (y1 - y0)
                    rgb8 = color
                else:
                    if abs(n.z) > .6:
                        a, b = px, py
                    else:
                        a, b = (py if abs(n.x) > .6 else px), pz
                    a, b = a * .36, b * .36
                    ao = .76 + .24 * min(1., max(0., pz) / .64)
                    rgb8 = color if bright else shade(color, light * ao)
                coords.extend((a, b))
                shades.extend([v / 255. for v in rgb8] + [1.])
        tint.data.foreach_set("color_srgb", shades)
        uv.data.foreach_set("uv", coords)
        mesh.color_attributes.active_color_index = 0
        mesh.color_attributes.render_color_index = 0


def material(name, source):
    mat = bpy.data.materials.new(name)
    if mat.node_tree is None:
        mat.use_nodes = True
    tree = mat.node_tree
    tree.nodes.clear()
    tex = tree.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(str(OUTH / source))
    tex.image.pack()
    tex.image.filepath = "//" + source
    tex.location = (-600, 80)
    vertex = tree.nodes.new("ShaderNodeVertexColor")
    vertex.layer_name = "Finish"
    vertex.location = (-580, -180)
    mix = tree.nodes.new("ShaderNodeMixRGB")
    mix.blend_type = "MULTIPLY"
    mix.inputs[0].default_value = 1.0
    mix.location = (-280, 50)
    tree.links.new(tex.outputs['Color'], mix.inputs[1])
    tree.links.new(vertex.outputs['Color'], mix.inputs[2])
    light = tree.nodes.new("ShaderNodeEmission")
    tree.links.new(mix.outputs['Color'], light.inputs['Color'])
    output = tree.nodes.new("ShaderNodeOutputMaterial")
    output.location = (205, 0)
    tree.links.new(light.outputs[0], output.inputs['Surface'])
    return mat


def camera(name, position, focus, active=False):
    data = bpy.data.cameras.new(name)
    data.lens = 24
    camera = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(camera)
    camera.location = position
    camera.rotation_euler = (Vector(focus) - Vector(position)).to_track_quat('-Z', 'Y').to_euler()
    if active:
        bpy.context.scene.camera = camera


def export(path):
    # Read the editable mesh data, including any artist changes. Godot uses
    # clockwise triangles, downwards V, and -Z for the northern direction.
    with open(path, 'wb') as file:
        file.write(b'DRM1')
        for surface in ('enamel', 'deck'):
            unique, indices, points = {}, [], bytearray()
            for obj in bpy.context.scene.objects:
                if obj.type != 'MESH' or obj.get("surface") != surface:
                    continue
                mesh = obj.data
                mesh.calc_loop_triangles()
                col = mesh.color_attributes['Finish'].data
                uv = mesh.uv_layers['Paint'].data
                verts = [None] * len(mesh.loops)
                for loop in mesh.loops:
                    p = obj.matrix_world @ mesh.vertices[loop.vertex_index].co
                    a, b = uv[loop.index].uv
                    r, g, blue, _ = col[loop.index].color_srgb
                    packed = struct.pack('<5f3B', p.x, p.z, -p.y, a, 1 - b,
                                         round(r * 255), round(g * 255), round(blue * 255))
                    if packed not in unique:
                        unique[packed] = len(unique)
                        points.extend(packed)
                    verts[loop.index] = unique[packed]
                for face in mesh.loop_triangles:
                    indices.extend(verts[i] for i in reversed(face.loops))
            file.write(struct.pack('<II', len(unique), len(indices) // 3))
            file.write(points)
            file.write(struct.pack('<%dI' % len(indices), *indices))
            print(surface, 'vertices', len(unique), 'triangles', len(indices) // 3)


def main():
    global OUTH, PLAN
    args = sys.argv[sys.argv.index('--') + 1:]
    OUTH = Path(args[0]).resolve()
    PLAN = json.loads((OUTH / 'plan.json').read_text())
    if '--export-only' not in args:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        MATERIALS['enamel'] = material('Enamel / powder coat', 'wear.png')
        MATERIALS['deck'] = material('Pavement / marked concrete', 'deck.png')
        module = importlib.import_module(PLAN["name"])
        ground = Part('Pavement', '01  Surface', 'deck')
        for name, x0, y0, base, x1, y1, top in PLAN["pieces"]:
            if name.startswith("Pavement"):
                ground.patch((x0, y0, top), X, Y, x1 - x0, y1 - y0, 'ffffff', True)
        ground.finish()
        module.build(PLAN)
        scene = bpy.context.scene
        scene.world = bpy.data.worlds.new("Sky")
        scene.world.color = (.52, .69, .81)
        if scene.world.node_tree:
            sky = scene.world.node_tree.nodes.get('Background')
            if sky:
                sky.inputs[0].default_value = (.31, .56, .78, 1.)
        scene.render.engine = 'CYCLES'
        scene.cycles.samples = 4
        scene.cycles.max_bounces = 1
        scene.cycles.device = 'CPU'
        scene.render.resolution_x = 1024
        scene.render.resolution_y = 576
        scene.render.resolution_percentage = 100
        scene.view_settings.view_transform = "Standard"
        for area in bpy.context.screen.areas:
            if area.type == 'VIEW_3D':
                view = area.spaces.active
                view.overlay.show_overlays = False
                view.shading.type = 'SOLID'
                view.shading.color_type = 'VERTEX'
                view.region_3d.view_distance = 39
        bpy.context.preferences.filepaths.save_version = 0
        bpy.context.view_layer.update()
        bpy.ops.wm.save_as_mainfile(filepath=str(HERE / (PLAN["name"] + ".blend")), compress=True)
    export(OUTH / "surfaces.bin")
    if '--render' in args:
        bpy.context.scene.render.filepath = str(OUTH / 'camera.png')
        bpy.ops.render.render(write_still=True)


if __name__ == '__main__':
    main()
