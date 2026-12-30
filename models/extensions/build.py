"""Build one additional loadout. From the project root run this using Blender 5.
blender -b --factory-startup --python-exit-code 1 -t 4 -P models/extensions/build.py -- blade
Author in millimetres, +Y down range, +Z up. The principal hand sits below (0, 0, 0).
"""
from importlib import import_module
from pathlib import Path
import sys

import bpy

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path[:0] = [str(HERE), str(HERE.parent)]
from arsenal import paint_material
from weapon_icons import render


def export(name):
    if not name.isalpha() or not (HERE / f"{name}.py").is_file() or name == "build":
        raise ValueError(f"Unknown model: {name}")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    collection = bpy.context.scene.collection
    rig = bpy.data.objects.new("Rig_" + name, None)
    collection.objects.link(rig)
    material = paint_material()
    for label, part in import_module(name).parts():
        part.object(label, collection, rig, material)
    bpy.context.view_layer.update()
    target = ROOT / "art" / "arsenal" / f"{name}.glb"
    result = bpy.ops.export_scene.gltf(
        filepath=str(target), export_format="GLB", export_yup=True,
        export_vertex_color="ACTIVE", export_animations=False,
        export_texcoords=False, export_tangents=False, export_cameras=False, export_lights=False,
    )
    if "FINISHED" not in result:
        raise RuntimeError(f"Export failed for {target}")
    render(name, ROOT / "art" / "ui" / "weapons")


if __name__ == "__main__":
    if not bpy.app.background or "--" not in sys.argv:
        raise RuntimeError(__doc__)
    for weapon in sys.argv[sys.argv.index("--") + 1:]:
        export(weapon)
