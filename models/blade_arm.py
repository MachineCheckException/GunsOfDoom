"""Independent joints for the first-person grip and two operator uniforms."""
from pathlib import Path
import sys
import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import arsenal
import operators


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    collection = bpy.context.scene.collection
    rig = bpy.data.objects.new("BladeArm", None)
    collection.objects.link(rig)
    material = arsenal.paint_material()
    arm = arsenal.Part()
    arsenal.forearm(arm, (39, -69, -131), (214, -370, -265), False)
    arm.object("Cuff", collection, rig, material)
    arsenal.right_glove(blade=True).object("Fist", collection, rig, material)
    for name in ("Ember", "Tide"):
        outfit = operators.Operator(name, collection)
        parts = {}
        outfit.arms(None, parts)
        for key, part in parts.items():
            outfit.piece(key, part, (0, .015, 1.399), outfit.root)
    bpy.context.view_layer.update()
    target = HERE.parent / "art" / "arsenal" / "blade_arm.glb"
    result = bpy.ops.export_scene.gltf(
        filepath=str(target), export_format="GLB", export_yup=True,
        export_vertex_color="ACTIVE", export_animations=False,
        export_texcoords=False, export_normals=True, export_materials="EXPORT")
    if result != {"FINISHED"}:
        raise RuntimeError("Could not export articulated arms")


if __name__ == "__main__":
    build()
