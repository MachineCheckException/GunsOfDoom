"""Dusk Relay operators. Blender +Y is the barrel axis, +Z is up.
Run inside Blender 5.2. The glTF files contain one vertex-painted mesh per
articulated segment. Godot drives the pivots with the networked pose.
"""
from pathlib import Path
from math import sin, cos, pi, tau, radians, copysign
from mathutils import Vector, Matrix, Euler
import bpy

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
BLACK = '0c121d'
RUBBER = '192330'
FABRIC = '293543'
CANVAS = '374357'
GUN = '344457'
STEEL = '708094'
LIGHT = 'b7c8ca'
WHITE = 'e4e6d9'
BROWN = '624038'
TAN = '96715a'
BRASS = 'f7ad43'
PALE = 'ffebae'
METAL = '526371'
WARM = 'f75228'


def signedpow(x, p):
    return copysign(abs(x) ** p, x)


def rgba(s):
    if isinstance(s, tuple):
        return s
    return tuple(int(s[i:i+2],16)/255 for i in [0,2,4]) + (1.0,)


def matrix(r):
    if r is None: return Matrix.Identity(3)
    if isinstance(r, Matrix): return r
    return Euler(tuple(radians(v) for v in r)).to_matrix()


def paint_material():
    name = 'DR | Cerakote'
    mat = bpy.data.materials.get(name)
    if mat: return mat
    mat = bpy.data.materials.new(name)
    if mat.node_tree is None:
        mat.use_nodes = True
    nodes = mat.node_tree.nodes
    surface = nodes.get('Principled BSDF')
    surface.inputs['Roughness'].default_value = .58
    surface.inputs['Metallic'].default_value = .09
    attrib = nodes.new('ShaderNodeVertexColor')
    attrib.layer_name = 'Paint'
    attrib.location = (-300,275)
    mat.node_tree.links.new(attrib.outputs['Color'],surface.inputs['Base Color'])
    return mat


class Part:
    def __init__(self):
        self.vertices, self.faces, self.colours = [], [], []

    def shape(self, rings, colour, basis=None, offset=(0,0,0)):
        """Closed stack of convex rings, optional paint per level."""
        r, t = matrix(basis), Vector(offset)
        n = len(rings[0])
        base = len(self.vertices)
        paints = colour if isinstance(colour, list) else [colour]
        for ring in rings:
            self.vertices.extend([r @ Vector(v) + t for v in ring])
        self.faces.append(tuple(reversed(range(base,base+n))))
        self.colours.append(paints[0])
        for j in range(len(rings)-1):
            start = base + j * n
            for i in range(n):
                a, b = start+i, start+(i+1)%n
                self.faces.append((a,b,b+n,a+n))
                self.colours.append(paints[min(j,len(paints)-1)])
        self.faces.append(tuple(range(base + (len(rings)-1)*n,base + len(rings)*n)))
        self.colours.append(paints[-1])
        return self

    def loft(self, sections, color, sides=10, p=.82, basis=None, offset=(0,0,0)):
        rings = []
        for x,y,z,a,b in sections:
            ring=[]
            for i in range(sides):
                ang=tau * (i+.5) / sides
                ring.append((x+a*signedpow(cos(ang),p),y+b*signedpow(sin(ang),p),z))
            rings.append(ring)
        self.shape(rings, color,basis,offset)

    def box(self, at, size, color, bevel=.006, rot=None, taper=1.0):
        x,y,z=(v*.5 for v in size)
        w=min(bevel,x*.82,y*.82)
        b=min(w,z*.45)
        def ring(z0,x0,y0,r):
            d=min(x0*.85,y0*.85,r)
            return [(-x0+d,-y0,z0),(x0-d,-y0,z0),(x0,-y0+d,z0),(x0,y0-d,z0),
                    (x0-d,y0,z0),(-x0+d,y0,z0),(-x0,y0-d,z0),(-x0,-y0+d,z0)]
        if w<1e-5:
            rings=[[(-x,-y,j),(x,-y,j),(x,y,j),(-x,y,j)] for j in [-z,z]]
        else:
            rings=[ring(-z,x-b,y-b,w*.56),ring(-z+b,x,y,w),ring(z-b,x*taper,y*taper,w),
                   ring(z,max(.001,x*taper-b),max(.001,y*taper-b),w*.56)]
        self.shape(rings,color,rot,at)

    def panel(self, xy, y, depth, color, slant=0):
        # An armour panel in the x/z plane. Slope lets it follow a curved chest.
        mid=sum(v[1] for v in xy)/len(xy)
        points=list(xy)
        area=sum(a[0]*b[1]-a[1]*b[0] for a,b in zip(points,points[1:]+points[:1]))
        if area>0: points.reverse()
        self.shape([[(u, y + t + (v-mid)*slant, v) for u,v in points] for t in [-depth*.5,depth*.5]],color)

    def shaft(self, a, b, r, color, r2=None, sides=9, bevel=.003):
        a,b=Vector(a),Vector(b)
        direction=b-a
        h=direction.length
        r2=r if r2 is None else r2
        bevel=min(r*.32, r2*.32, h*.35, bevel)
        self.loft([(0,0,0,r-bevel,r-bevel),(0,0,bevel,r,r),(0,0,h-bevel,r2,r2),
                   (0,0,h,r2-bevel,r2-bevel)], color, sides,1.0,
                  direction.to_track_quat('Z','Y').to_matrix(),a)

    def tube(self, points, r, color, sides=7):
        for a,b in zip(points,points[1:]):
            self.shaft(a,b,r,color,sides=sides,bevel=0)

    def band(self, a, b, start, end, r, color, r2=None, sides=9):
        a,b=Vector(a),Vector(b)
        self.shaft(a.lerp(b,start),a.lerp(b,end),r,color,r2,sides,.004)

    def mesh(self, name, origin, parent, coll):
        data = bpy.data.meshes.new(name + '_Mesh')
        # Corner colours preserve the hard paint boundaries on bevels.
        data.from_pydata([v-Vector(origin) for v in self.vertices], [], self.faces)
        data.update()
        data.materials.append(paint_material())
        attr = data.color_attributes.new(name='Paint', type='BYTE_COLOR', domain='CORNER')
        channels=[]
        for face, color in zip(data.polygons,self.colours):
            channels.extend(rgba(color) * face.loop_total)
        attr.data.foreach_set('color_srgb',channels)
        data.color_attributes.active_color_index = 0
        data.color_attributes.render_color_index = 0
        return obj(name, data, origin, parent, coll)


def obj(name, data, loc, parent, collection):
    node=bpy.data.objects.new(name, data)
    collection.objects.link(node)
    if parent:
        node.parent = parent
        node.location = Vector(loc)-Vector(parent['pivot'])
    else:
        node.location = loc
    node['pivot'] = list(loc)
    if not data:
        node.empty_display_size=.02
    return node


class Operator:
    def __init__(self, variant, coll):
        self.coll=coll
        self.name=variant
        self.tide = variant=='Tide'
        self.accent = '10a9ac' if self.tide else 'dc531e'
        self.edge = '60fff2' if self.tide else 'ffc044'
        self.dark = '17606d' if self.tide else '8b351f'
        self.shell = 'd5e0dc' if self.tide else 'ab4528'
        self.coat = '314758' if self.tide else '47353a'
        self.cloth = '203241' if self.tide else '322831'
        self.legs = '263946' if self.tide else '3b3234'
        self.soft = '486072' if self.tide else '695155'
        self.plate = '536979' if self.tide else '665053'
        self.pack = '283e4c' if self.tide else '513b3d'
        self.skin = '1c2a34' if self.tide else '30212a'
        self.root = obj(variant, None, (0,0,0),None,coll)

    def piece(self,name,part,pivot,parent):
        return part.mesh(self.name+'_'+name, pivot, parent,self.coll)

    def waist(self):
        p=Part()
        p.loft([(0,-.013,.813,.117,.086),(0,-.010,.874,.168,.126),
            (0,-.017,.956,.161,.121),(0,-.016,1.037,.147,.105)],self.legs,12)
        p.loft([(0,-.008,.948,.172,.129),(0,-.010,1.032,.176,.129)],BLACK,12)
        p.loft([(0,-.008,.958,.177,.132),(0,-.010,1.018,.179,.131)],self.cloth,12)
        p.box((0,.121,.986),(.111,.036,.068),STEEL,.011)
        p.box((0,.142,.986),(.070,.010,.042),BLACK,.004)
        p.box((0,.149,.986),(.037,.006,.014),self.accent,.002)
        for s in [-1,1]:
            p.box((.083*s,.111,.986),(.023,.026,.072),GUN,.005,(0,0,-s*16))
            p.box((.156*s,-.035,.963),(.082,.129,.135),self.pack,.009,(0,0,s*7))
            p.box((.177*s,-.034,.984),(.051,.131,.078),self.soft,.008,(0,0,s*7))
            p.box((.202*s,-.027,.963),(.014,.028,.058),BLACK,.004)
            p.box((.209*s,-.027,.953),(.007,.026,.015),METAL,.002)
            p.box((.074*s,-.135,.972),(.117,.056,.104),self.pack,.01)
            p.box((.074*s,-.164,.986),(.118,.014,.028),self.dark,.003)
        return self.piece('Hips',p,(0,0,.918),self.root)

    def leg(self,s,parent):
        side='R' if s>0 else 'L'
        x=.106*s
        k=.125*s
        ankle=.137*s
        foot_x=.144*s
        p=Part()
        p.loft([(k,.020,.486,.069,.083),(k,.017,.552,.082,.090),
            (k,.004,.604,.095,.104),(x,-.011,.741,.102,.107),
            (x,-.011,.825,.110,.109),(x,-.008,.917,.086,.093)],self.legs,10)
        p.loft([(k,.008,.634,.095,.107),(k,.007,.672,.101,.111)],RUBBER,10)
        p.loft([(x,-.009,.776,.110,.112),(x,-.009,.811,.113,.115)],RUBBER,10)
        # Thigh pocket with two webbing loops, hard buckle and a clipped tab.
        outer=s*.198
        p.box((outer,-.012,.728),(.072,.148,.178),self.pack,.013,(0,-s*5,0))
        p.box((outer+s*.030,-.007,.770),(.029,.149,.077),self.soft,.006,(0,-s*5,0))
        for t in [-1,1]:
            p.box((outer+s*.041,.033*t-.005,.734),(.014,.019,.087),RUBBER,.004)
            p.box((outer+s*.045,.033*t-.005,.727),(.013,.023,.020),METAL,.004)
        p.box((x,.097,.731),(.104,.025,.146),self.coat,.009,(-6,s*5,0),.88)
        p.box((x,.113,.693),(.085,.012,.014),self.dark,.003,(-6,s*5,0))
        thigh=self.piece(side+'_Thigh',p,(x,0,.918),parent)
        p=Part()
        p.loft([(ankle,-.013,.148,.055,.061),(ankle,-.019,.237,.070,.076),
            (k,-.027,.352,.080,.094),(k,-.012,.437,.079,.090),
            (k,.016,.527,.082,.080),(k,.015,.565,.074,.069)],self.cloth)
        p.loft([(k,-.007,.392,.084,.093),(k,-.004,.426,.089,.092)],RUBBER,10)
        p.box((k,.084,.512),(.148,.089,.157),RUBBER,.024,(7,0,0),.96)
        p.box((k,.124,.516),(.129,.043,.138),self.plate,.018,(7,0,0),.96)
        p.panel([(k-.053,.546),(k+.053,.546),(k+.034,.563),(k-.034,.563)],.146,.008,self.accent)
        p.box((k,.146,.489),(.071,.011,.014),GUN,.003,(7,0,0))
        p.box((ankle,.055,.320),(.094,.045,.202),self.coat,.014,(-4,0,0),1.22)
        p.box((ankle,.076,.336),(.053,.012,.145),self.plate,.005,(-4,0,0))
        p.box((ankle,.085,.369),(.044,.014,.012),self.accent,.002,(-4,0,0))
        for h in [.189,.244]:
            p.loft([(ankle,-.012,h-.014,.078,.082),(ankle,-.012,h+.014,.079,.084)],RUBBER)
        shin=self.piece(side+'_Shin',p,(k,.017,.51),thigh)
        p=Part()
        p.loft([(foot_x,.052,.009,.075,.147),(foot_x,.052,.025,.086,.153),
            (foot_x,.052,.055,.088,.153),(foot_x,.049,.065,.083,.15)],BLACK,12,.51)
        p.loft([(foot_x,.047,.056,.084,.149),(foot_x,.048,.095,.085,.144),
            (ankle,.015,.122,.079,.103),(ankle,-.015,.167,.076,.082),
            (ankle,-.017,.210,.072,.077)],RUBBER,12,.62)
        p.box((foot_x,.153,.083),(.156,.105,.068),GUN,.018,(-8,0,0),.94)
        p.box((ankle,-.061,.12),(.141,.071,.12),BLACK,.013)
        for i in range(3):
            p.box((ankle,.088-i*.017,.12+i*.017),(.105,.014,.010),self.plate,.002,(-24,0,0))
        p.box((ankle,.064,.186),(.114,.022,.031),self.soft,.005)
        p.shaft((ankle+s*.067,-.01,.135),(ankle+s*.085,-.01,.135),.029,METAL,sides=8)
        self.piece(side+'_Boot',p,(ankle,-.014,.102),shin)

    def chest(self, hips):
        p=Part()
        p.loft([(0,-.015,.989,.143,.105),(0,-.013,1.083,.161,.116),
            (0,-.009,1.177,.172,.124),(0,-.005,1.309,.212,.133),
            (0,-.012,1.409,.235,.127),(0,-.022,1.462,.197,.109),
            (0,-.019,1.51,.111,.080)],self.coat,12)
        # Neck seal, layered ballistic vest and edge binding.
        p.loft([(0,0,1.426,.090,.090),(0,0,1.590,.093,.092)],RUBBER,12)
        p.loft([(0,-.008,1.045,.168,.126),(0,-.005,1.169,.184,.136),
            (0,-.004,1.314,.219,.151),(0,-.012,1.40,.201,.137),
            (0,-.010,1.46,.141,.129)],self.cloth,12,.60)
        p.loft([(0,-.004,1.065,.169,.13),(0,-.004,1.185,.186,.141),
                (0,-.004,1.240,.189,.144)],self.pack,12,.57)
        for i in range(3):
            p.box((0,.135+i*.003,1.096+i*.046),(.295,.029,.026),self.soft,.004)
        for s in [-1,1]:
            p.box((s*.139,.078,1.375),(.075,.111,.216),RUBBER,.021,(-9,s*13,0))
            p.box((s*.149,-.008,1.463),(.075,.211,.049),self.plate,.011,(5,s*9,-s*4))
            p.box((s*.148,.083,1.456),(.052,.026,.057),self.accent,.004,(6,s*9,-s*4))
            for z in [1.124,1.186,1.248]:
                p.box((s*.175,.007,z),(.028,.164,.035),self.soft,.006)
                p.box((s*.186,.044,z),(.029,.032,.024),RUBBER,.004)
        shell=[(-.166,1.314),(-.132,1.404),(-.076,1.435),(.076,1.435),(.132,1.404),(.166,1.314),
               (.134,1.231),(.077,1.201),(-.077,1.201),(-.134,1.231)]
        p.panel(shell,.132,.057,self.plate,-.075)
        p.panel([(x*.92,1.314+(z-1.314)*.897) for x,z in shell],.163,.015,self.coat,-.075)
        p.panel([(-.102,1.347),(-.060,1.413),(.060,1.413),(.102,1.347),
                 (.038,1.317),(-.038,1.317)],.173,.019,self.shell,-.075)
        for s in [-1,1]:
            p.panel([(s*.11,1.351),(s*.136,1.385),(s*.162,1.314),(s*.126,1.272),
                     (s*.084,1.295)],.173,.016,self.accent,-.075)
            p.box((s*.071,.175,1.271),(.122,.023,.023),RUBBER,.004,(0,-s*12,0))
            p.box((s*.071,.191,1.271),(.058,.008,.010),self.edge,.002,(0,-s*12,0))
        # The split-chevron insignia is visible at distance and repeats on the pack.
        for s in [-1,1]:
            p.box((s*.021,.187,1.367),(.048,.011,.016),self.dark,.003,(0,-s*28,0))
        for i,x in enumerate([-.109,-.036,.037,.110]):
            p.box((x,.161,1.133),(.068,.063,.149),self.pack,.009,(-6,0,0))
            p.box((x,.179,1.198),(.064,.037,.048),RUBBER,.005,(-6,0,0))
            p.box((x,.196,1.19),(.060,.009,.029),self.soft,.002,(-6,0,0))
            p.box((x,.195,1.123),(.066,.013,.067),self.plate,.003,(-6,0,0))
            p.box((x,.204,1.125),(.026,.006,.056),BLACK,.001,(-6,0,0))
            p.box((x,.209,1.124),(.025,.007,.011),self.accent if i%2 else STEEL,.002,(-6,0,0))
        # Hard-shell backpack, side compressor, captive cable and status slits.
        p.box((0,-.161,1.276),(.308,.113,.382),RUBBER,.026)
        p.box((0,-.192,1.30),(.253,.119,.322),self.pack,.022)
        p.box((0,-.252,1.34),(.215,.039,.198),self.plate,.012)
        p.box((0,-.271,1.364),(.178,.019,.119),self.dark,.007)
        p.box((0,-.283,1.374),(.143,.012,.057),BLACK,.004)
        for i in range(3):
            p.box((-.046+.046*i,-.292,1.374),(.028,.009,.017),self.edge,.002,(0,-19,0))
        p.box((0,-.258,1.183),(.229,.040,.082),BLACK,.008)
        for i in range(5):
            p.box((-.076+i*.038,-.282,1.184),(.017,.014,.047),self.soft,.003,(0,16,0))
        for s in [-1,1]:
            p.box((s*.139,-.223,1.273),(.048,.066,.285),self.plate,.011)
            p.box((s*.139,-.253,1.338),(.050,.014,.089),self.accent,.004)
            p.box((s*.139,-.255,1.256),(.049,.016,.018),self.edge,.003)
        p.shaft((-.167,-.184,1.282),(-.167,-.184,1.460),.025,BLACK)
        p.shaft((-.167,-.184,1.433),(-.185,-.197,1.639),.006,GUN,.004)
        p.shaft((-.185,-.197,1.626),(-.186,-.197,1.655),.007,self.accent)
        p.tube([(.171,-.183,1.20),(.206,-.128,1.154),(.202,-.022,1.119),(.18,.081,1.124)],.011,BLACK)
        # Padded scarf at the base of the helmet.
        p.loft([(0,.003,1.444,.134,.121),(0,-.001,1.48,.151,.137),
          (0,.005,1.526,.134,.118),(0,.006,1.551,.108,.103)],self.dark if self.tide else self.accent,12)
        p.loft([(0,.002,1.475,.147,.13),(0,.011,1.497,.146,.136),
          (0,.012,1.513,.140,.127)],self.accent if self.tide else 'b8421b',12)
        return self.piece('Spine',p,(0,-.011,1.013),hips)

    def helmet(self,spine):
        p=Part()
        p.loft([(0,.019,1.504,.078,.093),(0,.011,1.560,.108,.128),
            (0,.008,1.659,.131,.142),(0,.002,1.736,.127,.144),
            (0,-.007,1.791,.108,.128),(0,-.004,1.817,.063,.081)],RUBBER,12)
        # Faceted shell with a visor lip and a rear battery on the low rim.
        p.loft([(0,-.032,1.596,.120,.117),(0,-.024,1.705,.145,.143),
            (0,-.013,1.757,.139,.147),(0,-.016,1.810,.102,.107),
            (0,-.019,1.834,.065,.067)],self.shell,12)
        p.box((0,-.154,1.676),(.146,.051,.097),self.coat,.014,(4,0,0))
        p.box((0,-.182,1.701),(.099,.009,.019),self.edge,.003)
        p.box((0,-.173,1.626),(.101,.021,.027),GUN,.005)
        for s in [-1,1]:
            p.box((s*.126,-.038,1.684),(.045,.157,.088),self.dark,.012,(-8,0,0))
            p.shaft((s*.114,-.015,1.635),(s*.155,-.015,1.635),.061,BLACK,sides=12)
            p.shaft((s*.154,-.015,1.635),(s*.169,-.015,1.635),.048,self.plate,sides=10)
            p.shaft((s*.168,-.015,1.635),(s*.174,-.015,1.635),.031,self.accent,sides=10)
            p.shaft((s*.174,-.015,1.635),(s*.177,-.015,1.635),.015,GUN,sides=8)
            p.box((s*.118,.039,1.592),(.026,.050,.100),self.plate,.008,(-33,s*9,0))
            p.box((s*.108,.072,1.654),(.041,.045,.086),BLACK,.009,(10,-s*13,-s*15))
            for j in range(3):
                p.box((s*.133,-.067+j*.040,1.731),(.025,.022,.023),BLACK,.003)
        p.box((0,.104,1.607),(.178,.090,.148),BLACK,.026,(-6,0,0),1.10)
        if self.tide:
            # One uninterrupted curved aqua screen and a white jaw guard.
            p.loft([(0,.072,1.632,.109,.111),(0,.071,1.673,.131,.113),
                (0,.061,1.746,.142,.118)],BLACK,12,.65)
            p.loft([(0,.075,1.652,.108,.111),(0,.076,1.679,.123,.114),
                (0,.059,1.724,.132,.125)],['0a5666','107e89'],12,.72)
            p.loft([(0,.078,1.679,.122,.114),(0,.076,1.704,.130,.114)],self.edge,12,.68)
            p.box((-.041,.191,1.699),(.054,.005,.006),'dcfff5',.001)
            p.box((0,.114,1.735),(.268,.166,.031),self.shell,.014,(4,0,0),.91)
            p.box((0,.102,1.756),(.088,.094,.053),self.accent,.012,(10,0,0))
            p.panel([(-.101,1.630),(-.067,1.580),(-.046,1.531),(.046,1.531),(.067,1.58),
                     (.101,1.630),(.067,1.645),(0,1.612),(-.067,1.645)],.153,.038,WHITE)
            for s in [-1,1]:
                p.box((s*.085,.113,1.593),(.049,.084,.085),self.plate,.011,(12,-s*22,s*19))
            p.box((0,.177,1.571),(.080,.028,.052),self.coat,.007)
            for i in [-1,0,1]:
                p.box((i*.018,.192,1.572),(.009,.005,.032),BLACK,.001)
        else:
            # Orange two-piece brow, segmented goggles and circular respirators.
            p.box((0,.116,1.692),(.258,.105,.093),RUBBER,.019)
            for s in [-1,1]:
                p.box((s*.060,.147,1.694),(.119,.077,.081),GUN,.014,(1,-s*6,s*19))
                p.box((s*.060,.172,1.695),(.111,.036,.061),'381e18',.009,(0,-s*6,s*19))
                p.box((s*.059,.189,1.692),(.097,.009,.031),self.edge,.004,(0,-s*8,s*19))
                p.box((s*.069,.186,1.703),(.048,.011,.007),PALE,.002,(0,-s*8,s*19))
                p.box((s*.085,.102,1.742),(.103,.111,.043),self.accent,.014,(3,-s*9,s*8))
                start=Vector((s*.077,.105,1.580))
                end=Vector((s*.121,.160,1.572))
                p.shaft(start,end,.045,self.plate,sides=10)
                p.shaft(end,end+(end-start)*.095,.035,BLACK,sides=10)
                p.shaft(end+(end-start)*.087,end+(end-start)*.175,.024,'a54227',sides=10)
            p.box((0,.151,1.601),(.099,.066,.100),self.plate,.016,(-16,0,0),.65)
            p.box((0,.182,1.599),(.069,.024,.061),BLACK,.011,(-13,0,0))
            for z in range(3):
                p.box((0,.194-(z-1)*.003,1.586+z*.014),(.052,.009,.006),METAL,.002,(-13,0,0))
            p.box((0,-.002,1.799),(.080,.208,.063),BLACK,.017,(0,0,0),.86)
            p.box((0,.018,1.826),(.046,.188,.025),self.accent,.009)
            p.box((0,.131,1.763),(.081,.061,.063),BLACK,.01,(14,0,0))
            p.box((0,.161,1.754),(.039,.012,.013),self.edge,.003)
        return self.piece('Head',p,(0,.002,1.529),spine)

    def arms(self, spine, blade_parts=None):
        p=Part()
        for s in [-1,1]:
            shoulder=Vector((.225*s,.017,1.392))
            elbow=Vector((.282,.096,1.108)) if s==1 else Vector((-.209,.285,1.159))
            wrist=Vector((.153,.234,1.291)) if s==1 else Vector((.054,.546,1.311))
            if blade_parts is not None and s == -1:
                elbow = Vector((-.315, .184, 1.155))
                wrist = Vector((-.214, .383, 1.309))
            p.shaft(shoulder,elbow,.101,self.legs,.077,10,.015)
            p.band(shoulder,elbow,.10,.55,.095,self.coat,.091,10)
            p.band(shoulder,elbow,.47,.588,.097,RUBBER,.093)
            p.band(shoulder,elbow,.685,.734,.083,self.soft,.082)
            p.band(shoulder,elbow,.78,.99,.080,self.cloth,.077)
            # Moulded pauldrons with contrast edge and service chevrons.
            center=shoulder.lerp(elbow,.18)
            p.box(center+Vector((s*.025,0,.012)),(.160,.204,.172),self.dark,.035,(17 if s<0 else 6,-s*16,0),.9)
            p.box(center+Vector((s*.045,0,.021)),(.140,.197,.159),self.shell,.032,(17 if s<0 else 6,-s*16,0),.87)
            p.box(center+Vector((s*.107,-.003,.009)),(.031,.138,.101),self.accent,.009,(17 if s<0 else 6,-s*16,0))
            p.box(center+Vector((s*.125,0,.021)),(.008,.083,.045),self.coat,.003,(17 if s<0 else 6,-s*16,0))
            for n in [-1,1]:
                p.box(center+Vector((s*.132,.018*n,.022)),(.006,.011,.029),self.edge,.002,(-17,-s*15,0))
            p.box(elbow,(.154,.159,.144),RUBBER,.036,(30,0,0))
            p.box(elbow+Vector((.035*s,-.038,-.036)),(.127,.119,.098),self.plate,.026,(28,-s*22,0))
            if blade_parts is not None and s == 1:
                blade_parts['Upper'] = p
                p = Part()
            p.shaft(elbow,wrist,.081,self.coat,.057,10,.013)
            p.band(elbow,wrist,.204,.804,.084,self.cloth,.067)
            p.band(elbow,wrist,.300,.673,.085,self.plate,.071,10)
            p.band(elbow,wrist,.65,.76,.072,self.accent,.069,10)
            p.band(elbow,wrist,.77,.94,.068,RUBBER,.063,10)
            p.band(elbow,wrist,.925,.99,.064,self.soft,.061)
            if s==-1:
                p.box(elbow.lerp(wrist,.587)+Vector((-.043,.029,.039)),(.071,.098,.052),BLACK,.012,(8,-16,-42))
                p.box(elbow.lerp(wrist,.587)+Vector((-.054,.028,.065)),(.047,.063,.008),self.edge,.003,(8,-16,-42))
            if blade_parts is not None:
                if s == -1:
                    # Free hand in guard, fingers curled, thumb over the index.
                    p.shaft(wrist, (-.179,.419,1.359), .058, BLACK, .052, 10, .009)
                    p.box((-.184,.421,1.355), (.088,.101,.092), self.coat, .017, (18,-21,-9))
                    for i in range(4):
                        p.box((-.185+i*.019,.455,1.362-i*.008), (.024,.042,.063), RUBBER, .007, (18,-18,-9))
                    p.box((-.132,.43,1.37), (.030,.065,.044), BLACK, .01, (15,-18,-15))
                    blade_parts['Guard'] = p
                    p = Part()
                else:
                    blade_parts['Sleeve'] = p
                    return
        # Gloves sit against the common trigger and fore-end of both weapons.
        p.shaft((.154,.217,1.272),(.146,.292,1.331),.057,BLACK,.054,10,.012)
        p.box((.158,.287,1.322),(.077,.101,.117),self.coat,.019,(8,-8,0))
        for i in range(3):
            p.box((.128,.33-i*.006,1.321-i*.022),(.071,.041,.020),RUBBER,.008,(-6,0,0))
        p.box((.155,.347,1.36),(.021,.081,.02),RUBBER,.007)
        p.shaft((.053,.545,1.311),(.104,.594,1.338),.055,BLACK,.048,9,.008)
        p.box((.106,.596,1.329),(.098,.093,.076),self.coat,.018)
        p.box((.089,.595,1.376),(.033,.098,.033),BLACK,.01,(0,-8,0))
        for i in range(4):
            p.box((.157,.566+i*.022,1.345),(.044,.020,.064),RUBBER,.007,(4,9,0))
        aim=self.piece('Aim',p,(0,.015,1.399),spine)
        obj(self.name+'_Rack',None,(.125,.30,1.407),aim,self.coll)

    def build(self):
        hips=self.waist()
        self.leg(-1,hips)
        self.leg(1,hips)
        spine=self.chest(hips)
        self.helmet(spine)
        self.arms(spine)
        return self.root


def clear_generated():
    for name in ['Tide | Operator', 'Ember | Operator']:
        coll=bpy.data.collections.get(name)
        if not coll:continue
        for ob in list(coll.objects):
            data=ob.data
            bpy.data.objects.remove(ob,do_unlink=True)
            if data and data.users==0: bpy.data.meshes.remove(data)
        bpy.data.collections.remove(coll)


def build(export_dir=None):
    if bpy.context.mode!='OBJECT':
        raise RuntimeError('Switch to object mode before building operators')
    clear_generated()
    result={}
    if export_dir: Path(export_dir).mkdir(exist_ok=True,parents=True)
    for name in ['Tide','Ember']:
        col=bpy.data.collections.new(name+' | Operator')
        bpy.context.scene.collection.children.link(col)
        root=Operator(name, col).build()
        bpy.context.view_layer.update()
        if export_dir:
            for ob in bpy.context.selected_objects:
                ob.select_set(False)
            for ob in col.objects:
                ob.select_set(True)
            bpy.context.view_layer.objects.active=root
            path=Path(export_dir)/(name.lower()+'.glb')
            status=bpy.ops.export_scene.gltf(filepath=str(path),export_format='GLB',use_selection=True,
                    export_animations=False,export_yup=True,export_materials='EXPORT',
                    export_vertex_color='ACTIVE',export_normals=True,export_texcoords=False, export_extras=False)
            if 'FINISHED' not in status:
                raise RuntimeError('Failed export '+name)
        print(name, len(col.objects), 'parts,',sum(len(f.vertices)-2 for ob in col.objects if ob.type=='MESH' for f in ob.data.polygons),'triangles')
        root.location.x=-.76 if name=='Tide' else .76
        result[name]=root
    return result

if __name__=='__main__':
    # Use the same glTF scene name for headless and interactive exports.
    scene = bpy.context.scene
    original = scene.name
    try:
        if bpy.app.background and original == 'Scene':
            scene.name = 'Dusk Relay'
        build(PROJECT/'art'/'units')
    finally:
        scene.name = original
