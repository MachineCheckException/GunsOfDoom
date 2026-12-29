"""Presentation scene for the editable Dusk Relay source models."""
from pathlib import Path
from math import radians, pi
from mathutils import Vector
import bpy, runpy
SOURCE = Path(__file__).resolve().parent
PROJECT = SOURCE.parent


def group(name):
    old=bpy.data.collections.get(name)
    if old:
        for obj in list(old.objects):
            data=obj.data
            bpy.data.objects.remove(obj,do_unlink=True)
            if data and not data.users:
                if isinstance(data,bpy.types.Mesh): bpy.data.meshes.remove(data)
                elif isinstance(data,bpy.types.Camera): bpy.data.cameras.remove(data)
                elif isinstance(data,bpy.types.Light): bpy.data.lights.remove(data)
        bpy.data.collections.remove(old)
    target=bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(target)
    return target


def link(coll, name, data, pos, focus=None):
    ob=bpy.data.objects.new(name, data)
    coll.objects.link(ob)
    ob.location=pos
    if focus is not None:
        ob.rotation_euler=(Vector(focus)-Vector(pos)).to_track_quat('-Z','Y').to_euler()
    return ob


def stage():
    coll=group('Studio | Light rig')
    scene=bpy.context.scene
    bpy.context.view_layer.objects.active=None
    for ob in bpy.context.selected_objects:
        ob.select_set(False)
    for name,x,ang in [('Tide',.69,23),('Ember',-.69,-18)]:
        ob=bpy.data.objects[name]
        ob.location.x=x
        ob.rotation_euler.z=radians(ang)
        bpy.data.objects[name+'_Head'].rotation_euler.z=radians(-ang*.62)
        bpy.data.objects[name+'_Aim'].rotation_euler.x=radians(-8 if name=='Tide' else -12)
    mod=runpy.run_path(str(SOURCE/'operators.py'))
    Part=mod['Part']
    platform=Part()
    platform.box((0,0,-.183),(40,40,.23),'202b37',.008)
    for x,accent in [(.69,'27cccd'),(-.69,'e86a2f')]:
        platform.shaft((x,0,-.080),(x,0,-.024),.55,'131f2a',sides=48)
        platform.shaft((x,0,-.039),(x,0,-.015),.543,accent,sides=48)
        platform.shaft((x,0,-.019),(x,0,.002),.547,'405162',sides=48)
        platform.shaft((x,0,.001),(x,0,.004),.497,'304051',sides=48,bevel=0)
        for k in range(3):
            platform.box((x-.043+k*.043,.410,.006),(.022,.061,.004),accent,.001,(0,0,20))
    platform.mesh('Turntables',Vector((0,0,0)),None,coll)
    lens=bpy.data.cameras.new('Portrait lens')
    lens.lens=64
    camera=link(coll,'Gallery',lens,(0,5.75,1.49),(0,.065,.933))
    scene.camera=camera
    for name, pos, focus, watts, size, tint in [
      ('Key',(2.8,2.4,4.0),(0,0,1.12),330,3.8,(1.0,.90,.75)),
      ('Fill',(-2.2,2.8,1.8),(0,0,1.05),160,2.9,(.71,.85,1.0)),
      ('Top',(0,-.6,4.4),(0,0,.5),335,2.5,(.63,.88,1.0)),
      ('Rim cool',(1.2,-2.5,2.7),(.6,0,1.3),285,1.5,(.25,.84,1.0)),
      ('Rim amber',(-2.0,-1.7,1.9),(-.7,0,1.2),240,1.6,(1,.46,.18))]:
        data=bpy.data.lights.new(name,'AREA')
        data.energy=watts
        data.color=tint
        data.shape='DISK'
        data.size=size
        link(coll,name,data,pos,focus)
    scene.world=bpy.data.worlds.get('DR | Backdrop') or bpy.data.worlds.new('DR | Backdrop')
    if scene.world.node_tree is None:
        scene.world.use_nodes=True
    bg=scene.world.node_tree.nodes.get('Background')
    bg.inputs['Color'].default_value=(.042,.065,.097,1)
    bg.inputs['Strength'].default_value=.5
    scene.render.engine='CYCLES'
    scene.cycles.samples=10
    scene.cycles.use_denoising=True
    scene.cycles.max_bounces=3
    scene.cycles.device='CPU'
    scene.render.resolution_x=1152
    scene.render.resolution_y=832
    scene.render.resolution_percentage=100
    scene.render.image_settings.file_format='PNG'
    scene.render.film_transparent=False
    scene.view_settings.view_transform='AgX'
    scene.view_settings.look='AgX - Medium High Contrast'
    scene.render.filepath='//lineup.png'
    for area in bpy.context.screen.areas if bpy.context.screen else []:
        if area.type=='VIEW_3D':
            view=area.spaces.active
            view.overlay.show_overlays=False
            view.shading.type='SOLID'
            view.shading.color_type='VERTEX'
            view.shading.light='STUDIO'
            view.shading.show_cavity=True
            view.region_3d.view_distance=3.0
            view.region_3d.view_location=Vector((0,0,1.0))
            view.region_3d.view_rotation=camera.matrix_world.to_quaternion()
            view.region_3d.view_perspective='CAMERA'
            view.region_3d.view_camera_zoom=5
    return scene


def picture(path, samples=8):
    scene=bpy.context.scene
    oldpath=scene.render.filepath
    oldsample=scene.cycles.samples
    scene.render.filepath=str(path)
    scene.cycles.samples=samples
    bpy.ops.render.render(write_still=True)
    scene.render.filepath=oldpath
    scene.cycles.samples=oldsample


def equip():
    for name in ['pulse','scatter','grip']:
        existing=bpy.data.collections.get('Arsenal • '+name)
        if existing:
            for ob in list(existing.objects):
                data=ob.data
                bpy.data.objects.remove(ob,do_unlink=True)
                if data and not data.users: bpy.data.meshes.remove(data)
            bpy.data.collections.remove(existing)
    guns=runpy.run_path(str(SOURCE/'arsenal.py'))['build']()
    for name,owner in [('pulse','Tide'),('scatter','Ember')]:
        gun=guns[name]
        gun.parent=bpy.data.objects[owner+'_Rack']
        gun.location=(0,0,0)
        gun.rotation_euler=(0,0,0)
    grip=guns['grip']
    for collection in grip.users_collection:
        collection.hide_render=True
        collection.hide_viewport=True
    return guns


if __name__ == '__main__':
    # In a clean, headless Blender create an independent studio scene. The
    # startup collection and any open project stay in their original scene.
    if bpy.app.background and not bpy.data.objects.get('Tide'):
        bpy.context.window.scene = bpy.data.scenes.new('Dusk Relay')
        runpy.run_path(str(SOURCE / 'operators.py'))['build']()
    stage()
    equip()
    destination = PROJECT / 'build'
    destination.mkdir(exist_ok=True)
    (destination / '.gdignore').touch()
    picture(destination / 'lineup.png', 16)
