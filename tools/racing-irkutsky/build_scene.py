"""Build the authored Irkutsky Trakt scenery. Run with Blender -b -P and -- root."""
import bpy
import json
import math
import random
import sys
from pathlib import Path
from mathutils import Vector
from mathutils.geometry import tessellate_polygon

root = Path(sys.argv[sys.argv.index("--") + 1])
geo = json.loads((root / "docs/vacuum_racing/irkutsky_trakt/data/playable_odbl.json").read_text(encoding="utf-8"))
source = root / ".irkutsky-review/source"
target = root / "godot/assets/racing/irkutsky"
target.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
rng = random.Random(67305)


def rgb(code):
    vals = [int(code[i:i+2],16)/255 for i in [0,2,4]]
    return tuple(v/12.92 if v<.04045 else ((v+.055)/1.055)**2.4 for v in vals)


def material(name, color, rough=.78, metal=0, emit=0, panel=False):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*rgb(color),1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = (*rgb(color),1)
        b.inputs["Emission Strength"].default_value = emit
    if panel:
        tex = m.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(str(source/"concrete_panels_nor_gl_1k.jpg"), check_existing=True)
        tex.image.colorspace_settings.name = "Non-Color"
        normal = m.node_tree.nodes.new("ShaderNodeNormalMap")
        normal.inputs["Strength"].default_value = .26
        m.node_tree.links.new(tex.outputs["Color"], normal.inputs["Color"])
        m.node_tree.links.new(normal.outputs["Normal"], b.inputs["Normal"])
    return m


plaster = material("Ivory ceramic panels", "d3c7ac", panel=True)
pale = material("Retrocity white concrete", "dde2e4", panel=True)
panel = material("Weathered precast", "aeaaa1", panel=True)
oxblood = material("Lastochka red ceramic", "994341", panel=True)
slate = material("Retrocity slate", "364c61", panel=True)
base = material("Foundation concrete", "858783")
rail = material("Coated steel", "3e4850", .48, .42)
trim = material("Aluminium frames", "c4c6bf", .43,.18)
glass = [material("Glass "+str(i), c,.29,.31) for i,c in enumerate(["385368","516979","718694","304754"])]
warm = material("Occupied windows", "dcc394",.52,0,.33)
roof = material("Roof membrane", "484a47")
bark = [material("Scots pine bark "+str(i),c) for i,c in enumerate(["694f39","936749"])]
def scanned_surface(name, file, cutout=False):
    m = material(name, "ffffff", .89)
    shader = m.node_tree.nodes.get("Principled BSDF")
    tex = m.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(str(source/file), check_existing=True)
    m.node_tree.links.new(tex.outputs["Color"], shader.inputs["Base Color"])
    if cutout:
        m.use_backface_culling = False
        # The threshold node makes the glTF exporter encode MASK, with two-sided needles.
        cutoff = m.node_tree.nodes.new("ShaderNodeMath")
        cutoff.operation = "GREATER_THAN"
        cutoff.inputs[1].default_value = .38
        m.node_tree.links.new(tex.outputs["Alpha"], cutoff.inputs[0])
        m.node_tree.links.new(cutoff.outputs[0], shader.inputs["Alpha"])
    return m

bark_scan = scanned_surface("CC0 Pine bark", "pine_bark.jpg")
needles = scanned_surface("CC0 Pine needles", "pine_twigs.png", True)
plane_white = material("L-410 ivory enamel","ede9db",.38,.22)
plane_green = material("L-410 sage lower fuselage","90a79d",.42,.19)
plane_red = material("L-410 burgundy stripe","803539",.45,.12)
black = material("Rubber and propellers","242b31",.66,.08)
yellow = material("Blade safety tips","dab968",.62)


class Mesh:
    def __init__(self, transform=lambda p:p):
        self.vertices=[]; self.faces=[]; self.mats=[]; self.uv=[]
        self.transform=transform

    def face(self,points,mat,uv=None):
        # Author in Godot east/up/south coordinates; Blender uses Z-up.
        items=[self.transform(p) for p in points]
        idx=len(self.vertices)
        self.vertices.extend([(p[0],-p[2],p[1]) for p in items])
        self.faces.append(tuple(range(idx,idx+len(points))))
        self.mats.append(mat)
        self.uv.append(uv or [(0,0),(1,0),(1,1),(0,1)][:len(points)])

    def build(self,name):
        mesh=bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices,[],self.faces)
        mesh.update()
        materials=list(dict.fromkeys(self.mats))
        for m in materials: mesh.materials.append(m)
        uvs=mesh.uv_layers.new()
        for p,m,uv in zip(mesh.polygons,self.mats,self.uv):
            p.material_index=materials.index(m)
            for loop, co in zip(p.loop_indices, uv): uvs.data[loop].uv=co
        ob=bpy.data.objects.new(name,mesh)
        bpy.context.collection.objects.link(ob)
        return ob


def box(mesh,x,y,z,w,h,d,m):
    points=[(x+u*w/2,y+v*h/2,z+t*d/2) for u,v,t in [
        (-1,-1,-1),(1,-1,-1),(1,1,-1),(-1,1,-1),
        (-1,-1,1),(1,-1,1),(1,1,1),(-1,1,1)]]
    for f in [(0,3,2,1),(4,5,6,7),(0,4,7,3),(1,2,6,5),(3,7,6,2),(0,1,5,4)]:
        mesh.face([points[i] for i in f],m)


def tube(mesh, a, b, r0, r1, mat, sides=8):
    a,b=Vector(a),Vector(b)
    axis=(b-a).normalized()
    u=axis.cross(Vector((1,0,0)) if abs(axis.x)<.91 else Vector((0,0,1))).normalized()
    v=axis.cross(u)
    rings=[[tuple(c+r*(math.cos(k*math.tau/sides)*u+math.sin(k*math.tau/sides)*v)) for k in range(sides)] for c,r in [(a,r0),(b,r1)]]
    for k in range(sides):
        j=(k+1)%sides
        mesh.face([rings[0][k],rings[0][j],rings[1][j],rings[1][k]],mat)
    for k in range(1,sides-1):
        mesh.face([rings[0][k+1],rings[0][k],rings[0][0]],mat)
        mesh.face([rings[1][0],rings[1][k],rings[1][k+1]],mat)


def architecture(row):
    cx=sum(p[0] for p in row["contour"])/len(row["contour"])
    cz=sum(p[1] for p in row["contour"])/len(row["contour"])
    outline=[(x-cx,z-cz) for x,z in row["contour"]]
    if sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(outline,outline[1:]+outline[:1]))<0:
        outline.reverse()
    mesh=Mesh()
    floors=row["levels"]
    h=floors*(3.04 if floors>=5 else 3.25)+.85
    retro=row["address"]=="193А"
    swallow=row["address"] in ["194Г","216"]
    wall=pale if retro else plaster if swallow else panel
    accent=slate if retro else oxblood if swallow else plaster
    for side,(a,b) in enumerate(zip(outline,outline[1:]+outline[:1])):
        dx,dz=b[0]-a[0],b[1]-a[1]
        length=math.hypot(dx,dz)
        if length<.08: continue
        tx,tz=dx/length,dz/length
        nx,nz=tz,-tx
        def at(u,y,depth): return (a[0]+u*tx+depth*nx,y,a[1]+u*tz+depth*nz)
        def panel_face(u,y,w,high,depth,mat):
            mesh.face([at(u,y+high,depth),at(u+w,y+high,depth),at(u+w,y,depth),at(u,y,depth)],mat,
                      [(u/3,(y+high)/3),((u+w)/3,(y+high)/3),((u+w)/3,y/3),(u/3,y/3)])
        def trim_box(u,y,w,high,depth,mat,offset=0):
            x0,x1=u-w/2,u+w/2
            y0,y1=y-high/2,y+high/2
            p=[at(x,j,d+offset) for d in [0,depth] for j in [y0,y1] for x in [x0,x1]]
            for f in [[4,5,7,6],[0,4,6,2],[5,1,3,7],[6,7,3,2],[0,1,5,4]]:
                mesh.face([p[i] for i in reversed(f)],mat)
        panel_face(0,0,length,h,0,wall)
        panel_face(0,0,length,1.08,.015,base)
        panel_face(0,h-.68,length,.68,.018,accent)
        if length<2.1: continue
        count=max(1,round(length/(2.35 if retro else 2.85)))
        step=length/count
        if row["detail"] or row["address"] in ["194","204"]:
            for f in range(1,floors+1):
                y=1.86+(f-1)*(h-.85)/floors
                if f>1: panel_face(0,y-1.32,length,.055,.021,base)
                for k in range(count):
                    u=(k+.5)*step
                    bay=k%5
                    dark=bay in (0,1) if retro else bay in (1,2) if swallow else bay==2
                    if dark: panel_face(u-step/2+.03,y-1.31,step-.06,2.77,.028,accent)
                    width=step*(.86 if dark else .56)
                    high=1.68 if dark else 1.35
                    finish=warm if rng.random()<.062 else rng.choice(glass)
                    panel_face(u-(width+.15)/2,y-(high+.14)/2,width+.15,high+.14,.148,trim)
                    panel_face(u-width/2,y-high/2,width,high,.176,finish)
                    if width>.75: panel_face(u+.066,y-high/2,.055,high,.19,trim)
                    if row["detail"] and f%4==2 and k%3==2 and not dark:
                        trim_box(u+step*.25,y-.48,.41,.32,.24,base,.17)
                        panel_face(u+step*.25-.16,y-.60,.32,.24,.425,rail)
                    trim_box(u,y-high/2-.06,width+.22,.094,.23,trim,.045)
                    if dark and f>1 and not retro and bay==2:
                        trim_box(u,y-.89,width+.36,.15,.86,accent,.07)
                        panel_face(u-width*.5,y-.81,width,.65,.95,glass[0])
                        trim_box(u,y-.17,width+.04,.07,.07,rail,.96)
                if swallow and f in [1,8]:
                    panel_face(0,y-1.40,length,.48,.034,oxblood)
            for k in range(1,count,5):
                u=(k+.5)*step
                trim_box(u,1.33,min(1.48,step*.82),2.6,.30,rail,.045)
                trim_box(u,2.8,min(2.4,step),.16,1.1,accent,.08)
                trim_box(u,0.12,min(2.2,step),.24,1.30,base,.04)
                trim_box(u,1.38,.8,1.69,.06,glass[0],.35)
            for u in [0.23,length-.23]:
                trim_box(u,h*.51,.085,h-.79,.18,rail,.035)
        else:
            for k in range(count):
                panel_face((k+.16)*step,1.33,step*.67,h-2.7,.025,wall if k%3 else accent)
            for f in range(1,floors):
                panel_face(0,f*(h-.85)/floors,length,.12,.034,base)
        # An original graphic in the local palette, on the narrow terminal wall.
        if retro and len(outline)>3 and side==min(range(len(outline)), key=lambda i:(outline[i][0]+outline[(i+1)%len(outline)][0])/2):
            for i,(l,r,lo,hi) in enumerate([(0,.58,.07,.68),(.3,1,.22,.91),(.03,.93,.57,.97),(.1,.68,.02,.28)]):
                mat=[slate,material("Mineral blue","4c7b91"),material("Ochre tile","d7a65a"),trim][i]
                mesh.face([at(length*l,h*(hi-.14),.27),at(length*r,h*hi,.27),at(length*r,h*(lo+.14),.27),at(length*l,h*lo,.27)],mat)
    roof_points=[Vector((x,h,z)) for x,z in reversed(outline)]
    for triangle in tessellate_polygon([roof_points]):
        mesh.face([tuple(roof_points[i]) for i in triangle],roof)
    if floors>=5:
        for i in [-1,0,1]:
            box(mesh,i*2.7,h+.32,0,1.16,.63,1.07,base)
            box(mesh,i*2.7,h+.67,0,1.40,.13,1.32,roof)
    ob=mesh.build("Irkutsky_"+str(row["id"]))
    ob.location=(cx,-cz,0)


for row in geo["buildings"]:
    architecture(row)


def aircraft():
    mesh=Mesh()
    # Ring stations (nose to tail) and a high mounted wing with nacelles.
    ring_data=[(-7.23,1.01,.07),(-6.9,1.02,.52),(-6.28,1.1,.90),(-5.4,1.15,1.21),
               (-4.65,1.15,1.32),(-3.7,1.16,1.32),(2.65,1.14,1.28),(3.75,1.17,1.19),(4.5,1.25,1.04),(5.8,1.38,.59),(7,1.49,.18),(7.16,1.5,.04)]
    rings=[[(x,y+math.sin(k*math.tau/40)*r,z) for k in range(40)
            for z in [math.cos(k*math.tau/40)*r*.85]] for x,y,r in ring_data]
    for i,(a,b) in enumerate(zip(rings,rings[1:])):
        for j in range(40):
            k=(j+1)%40
            mat=plane_white if j<20 else plane_green
            if j in [20,39]: mat=plane_red
            if i in [2,3] and j in [4,5,6,7,8,11,12,13,14,15]: mat=glass[3]
            mesh.face([a[j],b[j],b[k],a[k]],mat)
    for side in [-1,1]:
        for i in range(9):
            x=-3.9+i*.83
            z=side*1.105
            box(mesh,x,1.41,z,.53,.62,.06,plane_red)
            box(mesh,x,1.41,z+side*.038,.44,.501,.04,glass[i%4])
            box(mesh,x,1.692,z+side*.037,.49,.032,.041,plane_white)
        for x,w,z0,z1,top in [(-.82,3.54,.72,9.78,2.42),(5.3,1.9,0,3.1,2.39)]:
            p=[(x-w/2,top,side*z0),(x+w/2,top,side*z0),(x+w*.57,top+.07,side*z1),(x-w*.25,top+.11,side*z1)]
            q=[(x,y-.23,z) for x,y,z in p]
            mesh.face(p if side<0 else list(reversed(p)),plane_white)
            mesh.face(q if side>0 else list(reversed(q)),plane_green)
            for j in range(4): mesh.face([p[j],q[j],q[(j+1)%4],p[(j+1)%4]],plane_white)
        z=side*3.23
        tube(mesh,(-3.2,2.14,z),(-.32,2.16,z),.46,.56,plane_white,16)
        tube(mesh,(-.32,2.16,z),(1.6,2.18,z),.56,.27,plane_white,16)
        tube(mesh,(-3.63,2.14,z),(-3.20,2.14,z),.08,.22,plane_red,18)
        tube(mesh,(-3.16,2.14,z),(-3.13,2.14,z),.455,.46,rail,20)
        for k in range(3):
            a=k*math.tau/3+.28
            end=(-3.44,2.14+math.sin(a)*1.33,z+math.cos(a)*1.33)
            inner=(-3.44,2.14+math.sin(a)*1.10,z+math.cos(a)*1.10)
            tube(mesh,(-3.42,2.14,z),inner,.11,.09,black,7)
            tube(mesh,inner,end,.091,.055,yellow,7)
        tube(mesh,(-1.3,1.94,z+side*.46),(-.98,1.87,z+side*.66),.12,.09,rail,10)
        box(mesh,-1.7,2.54,side*9.42,.34,.10,.27,plane_red if side<0 else glass[0])
        tube(mesh,(.1,.55,side*.73),(.25,-.68,side*1.41),.09,.08,rail,8)
        tube(mesh,(.25,-.70,side*1.34),(.25,-.70,side*1.63),.39,.39,black,16)
        box(mesh,.25,-.98,side*1.5,1.04,.21,.69,base)
    for z in [-.11,.11]:
        fin=[(3.7,1.95,z),(5.32,4.52,z),(6.51,4.73,z),(6.18,1.82,z)]
        stripe=[(4.9,3.80,z*1.02),(5.44,4.45,z*1.02),(6.47,4.57,z*1.02),(6.39,3.98,z*1.02)]
        mesh.face(fin if z<0 else fin[::-1],plane_white)
        mesh.face(stripe if z<0 else stripe[::-1],plane_red)
    tube(mesh,(1.27,2.25,0),(1.32,2.96,0),.035,.025,rail,6)
    tube(mesh,(-5.3,.40,0),(-5.31,-.71,0),.09,.09,rail)
    tube(mesh,(-5.31,-.76,-.13),(-5.31,-.76,.13),.27,.27,black,16)
    box(mesh,-5.27,-1,0,.85,.18,.58,base)
    ob=mesh.build("L410_RA67305")
    ob.location=(geo["plane"][0],-geo["plane"][1],1.16)
    ob.rotation_euler.z=math.radians(112)
    return ob


aircraft()


def contains(x,z,poly):
    inside=False
    for a,b in zip(poly,poly[1:]+poly[:1]):
        if (a[1]>z)!=(b[1]>z) and x<(b[0]-a[0])*(z-a[1])/(b[1]-a[1])+a[0]:
            inside=not inside
    return inside


def clearance(x,z):
    best=1e15
    for line,closed in [(geo["pts"],True),(geo["shortcut"],False)]:
        for a,b in zip(line,line[1:]+(line[:1] if closed else [])):
            dx,dz=b[0]-a[0],b[1]-a[1]
            u=max(0,min(1,((x-a[0])*dx+(z-a[1])*dz)/(dx*dx+dz*dz)))
            best=min(best,(x-a[0]-u*dx)**2+(z-a[1]-u*dz)**2)
    return best


def pine(mesh,x,z,h):
    tube(mesh,(x,0,z),(x+.16,h*.51,z-.11),h*.016,h*.009,bark_scan,9)
    tube(mesh,(x+.16,h*.51,z-.11),(x+.27,h*.99,z-.17),h*.009,h*.001,bark_scan,7)
    for level in range(10):
        f=level/9
        y=h*(.51+f*.42)
        for n in range(4 if level<8 else 3):
            a=n*math.tau/4+level*1.17+rng.uniform(-.31,.31)
            r=h*(.205-.155*f)*rng.uniform(.69,1.14)
            toe=Vector((x+.18,y,z-.13))
            direction=Vector((math.cos(a),rng.uniform(.06,.32),math.sin(a)))
            tip=toe+direction*r
            if level<4:
                tube(mesh,toe,toe.lerp(tip,.86),.083-.058*f,.014,bark_scan,4)
            for j in range(1 if level>5 else 2):
                start=toe.lerp(tip,.30+.29*j)
                end=toe.lerp(tip,.82+.25*j)+Vector((0,.24+.19*j,0))
                transverse=Vector((-math.sin(a),0,math.cos(a)))*r*(.43-.12*j)
                for angle_index in range(2 if j==0 else 1):
                    wing=transverse if angle_index==0 else transverse*.53+Vector((0,r*.39,0))
                    bend=start.lerp(end,.53)+Vector((0,.19,0))
                    mesh.face([tuple(start-wing*.46),tuple(start+wing*.46),tuple(bend+wing),tuple(bend-wing)],
                              needles,[(.008,.55),(.223,.55),(.223,.79),(.008,.79)])
                    mesh.face([tuple(bend-wing),tuple(bend+wing),tuple(end+wing*.3),tuple(end-wing*.3)],
                              needles,[(.008,.79),(.223,.79),(.223,.99),(.008,.99)])


forest_groups={}
for xi in range(264,1041,9):
    for zi in range(-552,-155,9):
        x,z=xi+rng.uniform(-3.9,3.9),zi+rng.uniform(-3.9,3.9)
        d=clearance(x,z)
        if d<(12 if x<790 else 10)**2 or d>94**2 or (x-geo["plane"][0])**2+(z-geo["plane"][1])**2<25**2:
            continue
        if d>58**2 and (xi//9+zi//9)%2: continue
        park=x>780 and z<-182
        if not park and not any(contains(x,z,p) for p in geo["forest"]): continue
        if any(contains(x,z,b["contour"]) for b in geo["buildings"]): continue
        cell=(int(x//72)*72,int(z//72)*72)
        if cell not in forest_groups: forest_groups[cell]=Mesh()
        pine(forest_groups[cell],x-cell[0],z-cell[1],rng.uniform(8.7,22))
for (x,z),mesh in forest_groups.items():
    obj=mesh.build("Forest_%d_%d"%(x,z))
    obj.location=(x,-z,0)

def parking_car(x,z,yaw,col):
    obmesh=Mesh()
    # Longitudinal stations give the car curved shoulders, wheel arches and a separate cabin.
    stations=[(-2.20,.69,.38,.61),(-1.88,.84,.29,.80),(-1.12,.87,.27,.87),
              (-.48,.88,.25,1.01),(.69,.88,.25,1.02),(1.60,.84,.29,.87),(2.09,.73,.35,.68)]
    rings=[[(s,y,u*width) for u,y in [(-.75,low-.04),(-1,low+.11),(-1,top-.10),
                                     (-.84,top),(.84,top),(1,top-.10),(1,low+.11),(.75,low-.04)]]
           for s,width,low,top in stations]
    for i,(a,b) in enumerate(zip(rings,rings[1:])):
        for j in range(7):
            obmesh.face([a[j],a[j+1],b[j+1],b[j]],col)
    obmesh.face(rings[0],col)
    obmesh.face(rings[-1][::-1],col)
    lower=[(-1.12,.89,-.71),(1.27,.91,-.70),(1.27,.91,.70),(-1.12,.89,.71)]
    upper=[(-.54,1.39,-.61),(.69,1.40,-.61),(.69,1.40,.61),(-.54,1.39,.61)]
    obmesh.face(upper[::-1],col)
    for i in range(4):
        j=(i+1)%4
        obmesh.face([lower[j],lower[i],upper[i],upper[j]],glass[3])
    for side in [-1,1]:
        for offset in [-1.40,1.33]:
            tube(obmesh,(offset,.35,side*.73),(offset,.35,side*.91),.32,.32,black,13)
            tube(obmesh,(offset,.35,side*.915),(offset,.35,side*.94),.17,.17,trim,10)
        box(obmesh,-2.16,.64,side*.53,.11,.14,.27,pale)
        box(obmesh,2.06,.65,side*.59,.1,.13,.22,plane_red)
        box(obmesh,.10,1.14,side*.688,.09,.43,.043,rail)
    ob=obmesh.build("Parked car")
    ob.location=(x,-z,0)
    ob.rotation_euler.z=math.radians(yaw)

car_paints={"slate":slate,"cream":plaster,"red":oxblood,"silver":trim}
for x,z,angle,tone in geo["parking"]:
    parking_car(x,z,angle,car_paints[tone])


def drift_courtyards():
    # The long garage row and fenced sports court echo the mixed brick and panel
    # courtyards at the Irkutsky Trakt housing blocks. Keep all scenery beyond the kerb.
    apricot = material("Drift courtyard ochre brick", "a16c55", .88)
    burnt = material("Drift courtyard kiln variations", "845743", .89)
    joint = material("Drift courtyard grey grout", "b2a49b", .93)
    teal = material("Garage enamel", "406a67", .60, .18)
    red_bay = material("Red maintenance door", "884941", .59, .12)
    hedge = material("Low courtyard shrubs", "4f6243", .89)
    court = material("Weathered blue rubber court", "4d6470", .94)
    paving = material("Courtyard concrete", "a09a89", .94)
    paint_line = material("Chalk line", "e2d4b8", .86)
    net = material("Sports fence wire", "79817d", .68, .43)
    garage = Mesh()
    gx,gz = 310,-218
    box(garage,gx,.015,gz,24,.10,10.6,paving)
    box(garage,gx,1.30,gz-1.42,21.5,2.60,5.6,joint)
    box(garage,gx,2.67,gz-1.40,22.0,.22,6.12,roof)
    box(garage,gx,2.61,gz+1.50,22.0,.31,.11,rail)
    for bay in range(6):
        x=gx+(bay-2.5)*3.50
        box(garage,x,1.11,gz+1.44,2.87,2.18,.081,teal if bay%3 else red_bay)
        box(garage,x,2.21,gz+1.50,3.14,.11,.14,base)
        box(garage,x,2.43,gz+1.49,1.43,.17,.13,glass[3])
        for seam in range(-4,5):
            box(garage,x+seam*.31,1.11,gz+1.51,.023,2.05,.029,rail)
        box(garage,x-.23,1.10,gz+1.55,.29,.066,.094,trim)
        for row in range(9):
            y=.16+row*.27
            for col in range(3):
                px=x+1.47+col*.15-(.07 if row%2 else 0)
                box(garage,px,y,gz+1.45,.132,.24,.046,burnt if (row+col+bay)%5==0 else apricot)
    for end in (-1,1):
        for row in range(9):
            for col in range(10):
                pz=gz-3.90+col*.54+(.13 if row%2 else 0)
                box(garage,gx+end*10.77,.16+row*.27,pz,.052,.245,.512,apricot if (row+col)%4 else burnt)
    box(garage,gx-11.04,.7,gz+3.16,1.45,1.41,1.36,rail)
    box(garage,gx-11.04,1.44,gz+3.16,1.62,.13,1.52,teal)
    garage.build("Tomsk courtyard garage row")

    sports = Mesh()
    cx,cz=361,-145
    box(sports,cx,.048,cz,31,.10,17,paving)
    box(sports,cx,.113,cz,26.8,.073,13.8,court)
    for dx in (-12.6,0,12.6):
        box(sports,cx+dx,.153,cz,.095,.006,12.0,paint_line)
    for dz in (-6.0,6.0):
        box(sports,cx,.153,cz+dz,25.25,.006,.094,paint_line)
    for side in (-1,1):
        for offset in range(-3,4):
            px=cx+offset*4.2
            box(sports,px,1.23,cz+side*7.0,.087,2.46,.088,rail)
        for y in (.16,1.25,2.36):
            box(sports,cx,y,cz+side*7.0,25.23,.037,.036,rail)
        for offset in range(-41,42):
            box(sports,cx+offset*.30,1.22,cz+side*7.0,.011,2.25,.014,net)
        for y in range(1,11):
            box(sports,cx,y*.22,cz+side*7.0,25.22,.012,.014,net)
        gx2=cx+side*11.7
        box(sports,gx2,1.30,cz-1.25,.085,2.6,.09,paint_line)
        box(sports,gx2,1.30,cz+1.25,.085,2.6,.09,paint_line)
        box(sports,gx2,2.57,cz,.088,.09,2.55,paint_line)
        box(sports,cx+side*8.6,.52,cz+9.1,3.65,.17,.72,roof)
        box(sports,cx+side*8.6,.87,cz+9.36,3.65,.37,.11,teal)
        for dx in (-1.36,1.36):
            box(sports,cx+side*8.6+dx,.26,cz+9.1,.10,.53,.58,rail)
    sports.build("Courtyard sports cage")

    # A setback between the older panel slabs and this local road makes a quiet
    # courtyard edge: entrances, planted walkways and the shortcut's inner garden.
    for cx2,cz2,depth,length,floors in [(203,-213,13,39,5),(218,-162,39,13,5),(176,-191,15,37,8)]:
        corners=[(cx2-depth/2,cz2-length/2),(cx2+depth/2,cz2-length/2),
                 (cx2+depth/2,cz2+length/2),(cx2-depth/2,cz2+length/2)]
        if all(clearance(x,z)>9 for x,z in corners):
            architecture({"id":f"west_panel_{cx2}", "levels":floors, "address":"", "detail":True, "contour":corners})
    court_edge=Mesh()
    box(court_edge,218,.019,-210,3.8,.12,37,paving)
    box(court_edge,232,.015,-186,25.0,.10,2.1,paving)
    box(court_edge,273,.025,-212,12.0,.10,6.4,paving)
    for x,z,reverse in [(218,-219,False),(217,-200,False),(271,-210,True),(278,-212,True)]:
        box(court_edge,x,.47,z,2.21,.17,.63,teal)
        box(court_edge,x,.79,z+(-.255 if reverse else .255),2.21,.30,.087,teal)
        for offset in (-.79,.79):
            box(court_edge,x+offset,.23,z,.11,.44,.49,rail)
    for x,z in [(213,-238),(219,-187),(231,-187),(268,-217),(281,-214)]:
        tube(court_edge,(x,.04,z),(x,4.12,z),.082,.054,rail)
        tube(court_edge,(x,3.93,z),(x+1.01,4.16,z),.044,.035,rail)
        box(court_edge,x+1.05,4.15,z,.48,.089,.25,warm)
    for x,z in [(236,-184),(227,-177),(213,-196),(269,-217),(279,-218)]:
        box(court_edge,x,.11,z,4.6,.24,1.51,apricot)
        box(court_edge,x,.22,z,4.2,.093,1.21,hedge)
    court_edge.build("Panel courtyards: entries, sidewalks and planted islands")

    green = Mesh()
    for x,z,h in [(338,-149,6.8),(350,-134,6.5),(369,-133,7.8),(385,-146,6.9),
                  (312,-211,6.6),(320,-207,7.8),(326,-209,6.9),(288,-171,5.2),(297,-163,6.2),(279,-175,5.3),
                  (221,-229,7.6),(224,-213,9.0),(218,-198,7.2),(227,-190,6.9),
                  (234,-182,6.5),(211,-177,8.1),(274,-217,5.6),(283,-217,6.8),(267,-214,5.7)]:
        if clearance(x,z)<3.0:
            continue
        pine(green,x,z,h)
        for i in range(8):
            a=math.tau*i/8
            radius=1.0+rng.random()*.8
            dx,dz=math.cos(a)*radius,math.sin(a)*radius
            if clearance(x+dx,z+dz)>3.0:
                tube(green,(x+dx,0,z+dz),(x+dx*.84,.50+rng.random()*.25,z+dz*.86),.24,.04,hedge,5)
    green.build("Drift courtyards planted edges")


drift_courtyards()

# Imported CC0 bench at the monument court; preserve the real model materials.
before=set(bpy.context.scene.objects)
bpy.ops.import_scene.gltf(filepath=str(source/"bench/bench.gltf"))
added=set(bpy.context.scene.objects)-before
for ob in added:
    if ob.parent not in added:
        ob.location.x+=geo["plane"][0]-10.5
        ob.location.y+=-geo["plane"][1]+7.5

bpy.ops.file.pack_all()
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str((root/"tools/racing-irkutsky/irkutsky.blend").resolve()),compress=True)
bpy.ops.export_scene.gltf(filepath=str((target/"district.glb").resolve()),
                         export_format="GLB", export_extras=False, export_yup=True)
print("Generated",len(geo["buildings"]),"buildings and",len(forest_groups),"forest cells.")
