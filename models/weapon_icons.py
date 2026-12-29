"""Render Dusk Relay's vertex-painted glTF guns, without the separate hand rig.

From the project directory, with Blender 5:
  blender -b --factory-startup --python-exit-code 1 -P models/weapon_icons.py
Append '-- /path/to/preview [rivet ...]' to choose the directory and guns.
"""
import sys
from math import ceil
from pathlib import Path

import bpy
from mathutils import Matrix, Vector


ROOT = Path(__file__).resolve().parents[1]
GUNS = ("dart", "pulse", "viper", "scatter", "pike", "rivet")
MAX_WIDTH, MAX_HEIGHT = 512, 256
PAD = 3


def studio(scene, center):
    """Large softboxes keep the dark grips readable without a painted outline."""
    scene.world = bpy.data.worlds.new("Sky")
    scene.world.color = (0.19, 0.23, 0.30)
    for name, pos, watts, width, height, tint in (
        ("Key", (1.55, -1.05, 2.0), 144, 2.1, 1.0, (1.0, 0.95, 0.83)),
        ("Fill", (1.60, 1.1, 0.18), 54, 1.7, 1.3, (0.66, 0.84, 1.0)),
        ("Strip", (-0.55, -0.25, 1.05), 85, 2.4, 0.34, (0.53, 0.86, 1.0)),
        ("Bounce", (0.30, 0.12, -1.20), 95, 1.75, 0.38, (0.56, 0.77, 1.0)),
        ("Edge", (-0.3, -1.1, 0.24), 60, 0.55, 1.25, (0.78, 0.81, 1.0)),
    ):
        data = bpy.data.lights.new(name, "AREA")
        data.shape = "RECTANGLE"
        data.size, data.size_y = width, height
        data.color = tint
        data.energy = watts
        lamp = bpy.data.objects.new(name, data)
        scene.collection.objects.link(lamp)
        lamp.location = center + Vector(pos)
        lamp.rotation_euler = (-Vector(pos)).to_track_quat("-Z", "Y").to_euler()


def frame(scene, meshes):
    # Look a little down and into the muzzle. Projecting the barrel direction
    # onto the view plane keeps each barrel level and pointing to the right.
    back = Vector((1, 0.32, 0.20)).normalized()
    barrel = Vector((0, 1, 0))
    right = (barrel - back * barrel.dot(back)).normalized()
    up = back.cross(right)
    view = Matrix((right, up, back))
    points = []
    for obj in meshes:
        project = view @ obj.matrix_world.to_3x3()
        offset = view @ obj.matrix_world.translation
        points.extend(project @ vertex.co + offset for vertex in obj.data.vertices)
    low = Vector(map(min, zip(*points)))
    high = Vector(map(max, zip(*points)))
    size = high - low
    center = view.transposed() @ ((low + high) * 0.5)
    density = min((MAX_WIDTH - 2 * PAD) / size.x, (MAX_HEIGHT - 2 * PAD) / size.y)
    width = min(MAX_WIDTH, ceil(size.x * density) + 2 * PAD)
    height = min(MAX_HEIGHT, ceil(size.y * density) + 2 * PAD)
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    lens = bpy.data.cameras.new("Profile")
    lens.type = "ORTHO"
    lens.ortho_scale = max(width, height) / density
    camera = bpy.data.objects.new("Camera", lens)
    scene.collection.objects.link(camera)
    camera.location = center + back * 2
    camera.rotation_euler = view.transposed().to_euler()
    scene.camera = camera
    return center


def render(name, target):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    bpy.ops.import_scene.gltf(filepath=str(ROOT / "art" / "arsenal" / f"{name}.glb"))
    meshes = [obj for obj in scene.objects if obj.type == "MESH"]
    if not meshes or not all(obj.data.color_attributes for obj in meshes):
        raise ValueError(f"{name}: expected the original enamel vertex colors")
    if name == "rivet":
        # Show the feed side while keeping every icon pointed right.
        for mesh in meshes:
            mesh.scale.x = -1
    bpy.context.view_layer.update()
    studio(scene, frame(scene, meshes))
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 128
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.use_denoising = True
    scene.cycles.denoiser = "OPENIMAGEDENOISE"
    scene.cycles.max_bounces = 2
    scene.view_settings.view_transform = "Khronos PBR Neutral"
    scene.render.film_transparent = True
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.render.filepath = str(target / f"{name}.png")
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    if not bpy.app.background:
        raise RuntimeError("Run as a separate background Blender process")
    dest = ROOT / "art" / "ui" / "weapons"
    selected = GUNS
    if "--" in sys.argv:
        folder, *names = sys.argv[sys.argv.index("--") + 1:]
        dest = Path(folder).resolve()
        if names:
            if any(name not in GUNS for name in names):
                raise ValueError("Expected gun names from " + ", ".join(GUNS))
            selected = names
    dest.mkdir(parents=True, exist_ok=True)
    for gun in selected:
        render(gun, dest)
