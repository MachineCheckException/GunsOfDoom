"""Build only Dusk Relay's VIPER and PIKE using the original enamel workflow.

Run with Blender in background and factory startup. The origin, trigger and hand
stop match grip.glb. Blender's +Y becomes -Z in Godot. A rigid receiver,
removable magazine and reciprocating bolt are exported for each new weapon.
"""
from pathlib import Path
from math import cos, sin, tau
import sys

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from arsenal import (
    Part, paint_material, stock_and_handle, BONE, BRASS, DARK, DEEP, GUN,
    GOLD, ICE, INK, IVORY, RUBBER, SILVER, STEEL, TEAL,
)

PETROL = "104853"
JADE = "149e9f"
MINT = "44ffda"
CERAMIC = "f1e7c8"
OCHRE = "cb8926"
AMBER = "ffd341"
GLASS = "114654"


def magazine(compact):
    m = Part()
    color = JADE if compact else OCHRE
    stripe = MINT if compact else AMBER
    # Short forward-swept cell stack vs broad straight precision cassette.
    angle = 14 if compact else 3
    x = 36 if compact else 54
    y = 142 if compact else 147
    depth = 55 if compact else 88
    bottom = -216 if compact else -157
    drift = 17 if compact else 2
    length = -bottom - 35
    m.box((0, y, -37-length*.5), (x, depth, length), STEEL, 6, (angle, 0, 0))
    m.box((0, y+drift, bottom+9), (x+5, depth+4, 17), RUBBER, 4, (angle, 0, 0))
    m.box((0, y+drift-1, bottom+20), (x+3, depth+3, 5), stripe, 1, (angle, 0, 0))
    for side in (-1, 1):
        xt = side * (x * .5 + 1)
        m.box((xt, y, -119 if compact else -93), (4, depth-14, length-48), DARK, 1, (angle, 0, 0))
        for index in (-1, 0, 1):
            m.box((xt + side * 2, y + index * (depth*.22), -120 if compact else -95),
                  (3, 6, length-58), color if index == 0 else INK, 1, (angle, 0, 0))
        for step in range(3):
            m.box((xt + side * 4, y-3+step*(5 if compact else 1), -88-20*step),
                  (2, 4, 8), stripe if step < 2 else BRASS, 0, (angle, 0, 0))
    # Feed lips and a pair of exposed cells visible when the pack is out.
    for side in (-1, 1):
        m.box((side * (x * .5 - 2), y-drift, -43), (4, depth-4, 18), INK, 1)
        m.axle(side * 7, y-drift-depth*.38, -36, depth*.65, 6.7, BRASS)
        m.axle(side * 7, y-drift+depth*.27, -36, 11, 6.7, CERAMIC, taper=.3)
    return m


def viper():
    m, slide = Part(), Part()
    # Collapsed rail stock and swept trigger grip.
    for side in (-1, 1):
        m.axle(side * 26, -151, -10, 152, 8, GUN)
        m.box((side * 27, -142, -12), (21, 21, 46), PETROL, 4)
        m.fastener(side * 38, -142, -12)
    m.box((0, -157, -31), (69, 24, 108), RUBBER, 6, (5, 0, 0))
    m.box((0, -146, 10), (68, 28, 17), JADE, 4)
    for i in range(5):
        m.box((0, -166-i, 6-i*16), (55, 6, 6), INK)
    m.plate(0, 33, [(-42,-17), (20,-40), (-19,-144), (-60,-151)], DARK)
    m.box((0,-26,-100), (38,47,105), RUBBER, 7, (-15,0,0))
    m.box((0,-41,-151), (46,57,15), PETROL, 4, (-15,0,0))
    for i in range(5):
        m.box((0,-14-5*i,-59-i*19), (40,47,5), STEEL, 2, (-15,0,0))
    m.span((0,3,-86), (0,69,-86), 14,9,STEEL)
    m.span((0,67,-86), (0,87,-35), 16,10,STEEL)
    m.span((0,19,-38), (0,24,-69), 11,8,GUN)
    m.span((0,24,-69), (0,37,-73), 10,7,TEAL)
    # A deep blue chassis with a scalloped turquoise ceramic spine.
    m.shell([(-117,0,54,49,10), (-92,0,84,86,14), (26,-3,89,101,15),
             (174,0,80,87,14), (222,0,69,68,12)], DARK)
    m.box((0,123,-46), (59,81,39), PETROL, 6, (10,0,0))
    m.box((0,127,-62), (62,79,11), JADE, 3, (10,0,0))
    m.shell([(-103,22,55,33,8),(-76,24,94,58,14),(52,28,95,54,11),
             (135,21,81,53,14),(204,20,78,43,12)], PETROL)
    for sign in (-1,1):
        x = sign*47
        m.plate(x, 6, [(-80,28),(-55,47),(48,49),(39,29),(-49,26),(-74,7)], JADE)
        m.plate(x+3*sign, 3, [(-74,26),(-54,40),(29,42),(14,35),(-50,34)], MINT)
        m.plate(x, 8, [(-65,8),(-5,9),(20,-23),(-57,-23)], RUBBER)
        for i in range(3):
            m.box((x+5*sign,-41+12*i,-5), (3,6,24), STEEL, 1, (21,0,0))
        m.box((x,78,10), (6,109,23), INK, 2)
        m.box((x+sign*3,80,10), (2,97,5), GUN)
        m.fastener(x+3*sign,-65,-9)
        m.fastener(x+3*sign,101,-22)
        m.plate(sign*41, 5, [(137,38),(190,37),(187,-11),(152,-34),(141,-11)], JADE)
        for i in range(3):
            m.box((sign*45,150+i*13,13), (3,6,24), PETROL, 1, (-22,0,0))
    # A luminous split chevron and offset receiver release beside the sight.
    m.box((0,-89,28), (77,37,57), STEEL, 6, (-15,0,0))
    m.box((0,-107,34), (66,10,44), JADE, 3, (-15,0,0))
    m.box((0,-113,36), (49,6,32), INK, 2, (-15,0,0))
    for d in (-1,1):
        m.box((d*8,-117,37), (6,4,19), MINT, 1, (-15,d*45,0))
        m.box((d*31,-108,35), (5,6,21), BONE, 1, (-15,0,0))
    slide.box((-52,103,10),(10,32,19),GUN,3)
    slide.rod((-49,103,10),(-78,103,13),7,STEEL)
    slide.box((-77,103,12),(18,28,25),JADE,4)
    for i in range(3):
        slide.box((-86,94+i*8,12),(3,4,16),INK,1)
    slide.box((-77,89,13),(10,3,7),MINT)
    # Open optical hood. The aperture is real negative space.
    m.box((0,19,49), (65,88,18), RUBBER,4)
    for d in (-1,1):
        m.span((d*34,-4,53),(d*25,-4,91),11,32,GUN,3)
        m.span((d*34,16,53),(d*25,16,91),11,15,JADE,2)
        m.box((d*29,-20,72),(4,3,17),ICE,0,(0,-d*13,0))
    m.box((0,-3,93), (59,33,9), STEEL,3)
    m.box((0,-21,93), (36,3,4), TEAL,1)
    m.box((0,-19,58), (14,4,5), AMBER,1)
    for i in range(6):
        m.box((0,59+i*18,48),(36,9,7),STEEL,2)
    # Forward cage, finger stop and very short compensator.
    m.axle(0,185,2,237,24,INK,sides=12)
    m.shell([(186,0,69,72,13),(214,0,77,76,15),(345,0,73,71,14),(374,1,65,56,11)],PETROL)
    m.box((0,290,-45),(61,159,61), RUBBER,8)
    for i in range(7):
        m.box((0,231+i*20,-55),(67,9,44),DARK,3)
    m.box((0,372,-26),(75,21,112),JADE,6)
    m.box((0,299,33),(55,159,13),JADE,5)
    for d in (-1,1):
        m.box((d*36,284,4),(8,138,33),JADE,3)
        for i in range(6):
            m.box((d*40,227+i*22,5),(5,13,24),INK,2,(-20,0,0))
            m.box((d*42,229+i*22,3),(2,8,7),TEAL)
    m.box((0,361,47),(30,14,32),DARK,3)
    m.box((0,361,68),(8,12,16),MINT,2)
    for y, length, radius, colour in [(374,12,34,STEEL),(386,7,35,TEAL),(393,42,33,RUBBER),
                                      (430,11,34,GUN),(441,4,31,DARK),(445,1,17,INK)]:
        m.axle(0,y,2,length,radius,colour,sides=12)
    for d in (-1,1):
        for y in (401,413,425):
            m.box((d*31,y,2),(6,6,20),STEEL,1)
    return [('ViperFrame',m),('ViperMagazine',magazine(True)),('ViperBolt',slide)]


def optic(m):
    # Twin split rings and a large faceted amber objective with an inset lens.
    for y in (49,190):
        m.box((0,y,58),(51,31,31),STEEL,4)
        m.box((0,y,60),(64,21,15),GUN,3)
        for d in (-1,1):
            m.fastener(d*32,y,60,5)
    for y,length,radius,colour in [
        (-32,12,45,RUBBER),(-21,32,43,DARK),(7,8,44,AMBER),(15,12,41,GUN),
        (25,204,28,STEEL),(35,30,34,INK),(40,20,35,BONE),(75,28,30,GUN),
        (116,44,36,DARK),(176,30,34,INK),(181,20,35,BONE),(210,21,31,AMBER),
        (270,36,47,CERAMIC),(301,14,48,OCHRE),(314,12,47,RUBBER)]:
        m.axle(0,y,99,length,radius,colour,sides=20)
    m.axle(0,228,99,44,30,IVORY,sides=20,taper=1.56)
    m.axle(0,325,99,3,39,GLASS,sides=20)
    m.axle(0,327,99,2,34,DEEP,sides=20)
    for i in range(20):
        angle=i*tau/20
        x,z=cos(angle),sin(angle)
        m.axle(x*43,-18,99+z*43,19,3,STEEL,sides=6)
        if i%2==0:
            m.axle(x*46,280,99+z*46,16,2.4,GUN,sides=6)
    for radius,y,color in [(38,-34,GUN),(35,-35,INK),(31,-36,GLASS),(24,-37,"143848")]:
        m.axle(0,y,99,3,radius,color,sides=20)
    # Crosshairs engraved into the dark objective and blue glass highlights.
    for side in (-1,1):
        m.box((side*17,-38,99),(21,1.3,1.6),GOLD)
        m.box((0,-38,99+side*17),(1.6,1.3,21),GOLD)
        m.box((side*15,-38,99),(1.6,1.4,8),BRASS)
    m.axle(0,-39,99,2,2.7,AMBER,sides=8)
    for x,z,w in [(-14,117,13),(-21,109,8)]:
        m.box((x,-38,z),(w,2,3),"60a6a6",0,(0,-34,0))
    # Elevation and windage drums.
    m.rod((0,139,123),(0,139,147),20,DARK,16)
    m.rod((0,139,141),(0,139,149),21,GOLD,16)
    m.rod((0,139,149),(0,139,156),19,GUN,16)
    m.box((0,139,156),(3,22,1.5),INK)
    for sign in (-1,1):
        m.rod((sign*27,139,99),(sign*44,139,99),19,DARK,14)
        m.rod((sign*41,139,99),(sign*46,139,99),19,OCHRE,14)
        m.rod((sign*46,139,99),(sign*49,139,99),17,GUN,14)
        m.fastener(sign*49,139,99,8)


def pike():
    m, bolt = Part(), Part()
    stock_and_handle(m, AMBER, CERAMIC)
    m.shell([(-84,-4,63,61,10),(-58,0,84,89,12),(178,0,81,93,13),(231,1,69,71,10)],DARK)
    m.box((0,144,-43),(65,106,38),STEEL,6)
    m.box((0,144,-59),(67,103,11),OCHRE,3)
    m.shell([(-77,18,65,46,9),(-57,18,90,58,12),(174,19,83,56,14),(220,17,70,44,11)],CERAMIC)
    m.box((0,-79,19),(66,41,46),STEEL,5)
    m.box((0,-103,21),(62,14,33),OCHRE,3)
    for d in (-1,1):
        m.box((d*43,62,7),(9,192,42),IVORY,4)
        m.plate(d*48,6,[(-35,15),(103,15),(92,-8),(-34,-8)],DARK)
        m.plate(d*51,4,[(-26,12),(98,12),(90,-3),(-26,-3)],INK)
        m.box((d*47,134,7),(7,66,33),OCHRE,3)
        for i in range(4):
            m.box((d*51,111+i*15,9),(3,8,24),RUBBER,1,(-20,0,0))
        m.fastener(d*49,-22,23)
        m.fastener(d*48,67,23)
        m.fastener(d*48,178,4)
        m.box((d*17,-111,23),(13,5,7),AMBER,1)
    bolt.box((-53,66,5),(8,57,16),GUN,2)
    bolt.rod((-53,71,5),(-90,54,-8),8,STEEL)
    bolt.rod((-87,56,-7),(-104,50,-13),15,DARK,sides=12)
    bolt.rod((-104,50,-13),(-113,47,-16),14,AMBER,sides=12)
    bolt.rod((-113,47,-16),(-120,45,-18),12,RUBBER,sides=12)
    m.box((0,134,42),(49,339,15),DARK,4)
    for i in range(15):
        m.box((0,-18+i*19,49),(46,10,7),GUN,1)
    optic(m)
    m.axle(0,203,5,719,21,INK,sides=12)
    m.box((0,304,-44),(62,178,57),RUBBER,7)
    for i in range(7):
        m.box((0,237+i*21,-51),(66,10,47),STEEL,3)
    m.shell([(204,4,69,65,12),(239,5,79,79,12),(464,6,75,74,13),(532,5,60,54,10)],DARK)
    m.box((0,368,35),(57,272,18),CERAMIC,5)
    for d in (-1,1):
        m.plate(d*39,8,[(223,-8),(239,30),(473,28),(500,6),(440,-18),(242,-18)],CERAMIC)
        m.box((d*43,355,11),(4,211,19),INK,1)
        for i in range(9):
            m.box((d*45,263+23*i,11),(4,10,18),GUN,1,(-18,0,0))
        m.box((d*40,369,-12),(6,178,8),OCHRE,2)
        # Recessed folded outriggers.
        m.rod((d*26,446,-24),(d*29,664,-34),8,STEEL,8)
        m.rod((d*28,654,-33),(d*28,690,-34),11,RUBBER,8)
        m.fastener(d*42,460,-24,8)
    for y,length,radius,colour in [
        (511,38,34,GUN),(535,11,35,AMBER),(546,110,25,STEEL),(655,26,26,BONE),
        (679,13,27,OCHRE),(694,101,20,GUN),(793,44,22,DARK),(828,9,26,GOLD),
        (835,108,32,STEEL),(940,10,32,DARK),(948,5,23,INK)]:
        m.axle(0,y,5,length,radius,colour,sides=12)
    for d in (-1,1):
        for i in range(4):
            m.box((d*31,851+24*i,5),(6,12,26),INK,1,(-20,0,0))
    return [('PikeFrame',m),('PikeMagazine',magazine(False)),('PikeBolt',bolt)]


def build(export_dir):
    material = paint_material()
    target = Path(export_dir)
    target.mkdir(exist_ok=True, parents=True)
    for name, pieces in [('viper',viper()),('pike',pike())]:
        collection = bpy.data.collections.new("Loadout " + name)
        bpy.context.scene.collection.children.link(collection)
        root = bpy.data.objects.new("Rig_" + name,None)
        collection.objects.link(root)
        bpy.ops.object.select_all(action="DESELECT")
        root.select_set(True)
        for label, part in pieces:
            model = part.object(label,collection,root,material)
            model.select_set(True)
        bpy.context.view_layer.objects.active = root
        bpy.context.view_layer.update()
        status = bpy.ops.export_scene.gltf(
            filepath=str(target / (name + ".glb")),
            export_format="GLB", use_selection=True, export_yup=True,
            export_vertex_color="ACTIVE", export_animations=False,
            export_texcoords=False, export_tangents=False,
            export_cameras=False, export_lights=False,
        )
        if "FINISHED" not in status:
            raise RuntimeError(f"Export failed for {name}")
        print(f"Built {name} with {sum(len(m.faces) for _,m in pieces)} faces")


if __name__ == "__main__":
    build(HERE.parent / "art" / "arsenal")
