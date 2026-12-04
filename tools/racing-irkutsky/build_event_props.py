"""Build the hand-modelled Irkutsky Trakt event props with Blender 4.5.
Run: blender -b --python tools/racing-irkutsky/build_event_props.py
World convention for the exported models: +Z nose, +Y up, wheel axles on X.
"""
import math
from pathlib import Path

import bpy
from mathutils import Vector

ASSETS = Path(__file__).resolve().parents[2] / "godot/assets/racing"
EVENTS = ASSETS / "irkutsky/events"


def coords(p):
    x, y, z = p
    return (x, -z, y)


def paint(name, rgb, rough=0.4, metal=0, glow=0):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    b.inputs["Emission Color"].default_value = (*rgb, 1)
    b.inputs["Emission Strength"].default_value = glow
    return m


def start():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def placed(obj, name, mat=None, smooth=False):
    obj.name = name
    if mat:
        obj.data.materials.append(mat)
    if smooth:
        for poly in obj.data.polygons:
            poly.use_smooth = True
    return obj


def hull(name, points, faces, mat, smooth=False):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([coords(p) for p in points], [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    obj.select_set(False)
    return placed(obj, name, mat, smooth)


def box(name, p, size, mat, bevel=0.025):
    bpy.ops.mesh.primitive_cube_add(size=1, location=coords(p))
    obj = bpy.context.object
    obj.scale = (size[0], size[2], size[1])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel:
        b = obj.modifiers.new("Edge radius", "BEVEL")
        b.width = bevel
        b.segments = 2
        obj.modifiers.new("Panel normals", "WEIGHTED_NORMAL")
    return placed(obj, name, mat)


def rounded(name, p, size, mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, location=coords(p))
    obj = bpy.context.object
    obj.scale = (size[0], size[2], size[1])
    return placed(obj, name, mat, True)


def rod(name, a, b, radius, mat, radius2=None, steps=20):
    aa, bb = Vector(coords(a)), Vector(coords(b))
    d = bb - aa
    bpy.ops.mesh.primitive_cone_add(
        vertices=steps, radius1=radius, radius2=radius if radius2 is None else radius2,
        depth=d.length, location=(aa + bb) * 0.5)
    obj = bpy.context.object
    obj.rotation_mode = "QUATERNION"
    obj.rotation_quaternion = d.to_track_quat("Z", "Y")
    return placed(obj, name, mat, True)


def trim(name, points, radius, mat):
    for i, (a, b) in enumerate(zip(points, points[1:])):
        rod(f"{name} {i+1}", a, b, radius, mat, steps=8)


def panel(name, points, mat):
    # Thin overlays need both visible sides at glancing camera angles.
    obj = hull(name, points, [list(range(len(points)))], mat)
    solid = obj.modifiers.new("Panel thickness", "SOLIDIFY")
    solid.thickness = 0.006
    return obj


def pivot(name, p, objects):
    root = bpy.data.objects.new(name, None)
    root.location = coords(p)
    bpy.context.collection.objects.link(root)
    bpy.context.view_layer.update()
    for obj in objects:
        matrix = obj.matrix_world.copy()
        obj.parent = root
        obj.matrix_world = matrix
    return root


def export(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    # Preserve the wheel and broom origins; combine each rigid part separately.
    groups = {}
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH":
            groups.setdefault(obj.parent, []).append(obj)
    for parts in groups.values():
        if len(parts) < 2:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        for obj in parts:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = parts[0]
        bpy.ops.object.convert(target="MESH")
        bpy.ops.object.join()
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB",
                              export_animations=False, export_apply=True)


def van(transit):
    start()
    name = "Marshrutka" if transit else "Mercedes V-Class"
    length = 4.4 if transit else 5.14
    width = 2.0 if transit else 1.93
    height = 2.2 if transit else 1.88
    w, nose = width / 2, length / 2
    axles = (-length * .294, length * .301)
    radius = .344 if transit else .338
    body = paint("Ivory municipal paint" if transit else "Petrol blue metallic",
                 (.78, .68, .47) if transit else (.073, .16, .21), .28, .36)
    dark = paint("Rubber and grilles", (.021, .025, .030), .67)
    edge = paint("Anthracite mouldings", (.045, .052, .061), .38)
    glass = paint("Tinted glazing", (.037, .081, .115), .15, .31)
    chrome = paint("Brushed aluminium", (.49, .55, .60), .24, .8)
    tire = paint("Tyre sidewall", (.014, .016, .018), .78)
    white = paint("LED white", (.78, .88, 1), .2, .15, .9)
    red = paint("Ruby tail lamps", (.62, .017, .024), .24, .1, .7)
    amber = paint("Amber indicators", (.80, .20, .026), .28, .1, .45)
    livery = paint("Route turquoise" if transit else "Chrome window trim", (.028, .30, .32) if transit else (.36, .44, .47), .37, .25)
    belt = height * .60
    # Longitudinal stations specify the visible shoulder, hood, windscreen and rounded roof.
    profiles = [
        (-1.0, .87, .85, height * .80), (-.969, .98, .93, height * .94),
        (-.88, 1, .95, height * .989), (-.71, 1, .95, height), (.18, 1, .95, height),
        (.35, .998, .93, height * .986), (.45, .997, .90, height * .95),
        (.51, .996, .89, height * .885), (.69, .988, .95, height * .642),
        (.81, .977, .95, height * .607), (.94, .94, .90, height * .57),
        (.985, .86, .86, height * .51), (1.0, .75, .77, height * .41),
    ]
    sections = {z * nose: (body_w, roof_w, top) for z, body_w, roof_w, top in profiles}
    keys = sorted(sections)
    def section(z):
        if z in sections:
            return sections[z]
        left, right = next((a,b) for a,b in zip(keys, keys[1:]) if a < z < b)
        f = (z - left) / (right - left)
        return tuple(a + (b-a)*f for a,b in zip(sections[left], sections[right]))

    def surface_at(z, y, clearance):
        mass, topw, top = section(z)
        base = min(top - .03, belt)
        high = max(base + .001, top - .105)
        f = max(0, min(1, (y - base)/(high - base)))
        return w * (mass + (topw - mass) * f) + clearance

    stations = sorted(set(keys + [a + radius * k / 8 for a in axles for k in range(-10, 11)]))
    verts = []
    for z in stations:
        mass, topw, top = section(z)
        fender = min(abs(z - a) for a in axles)
        arch = radius + .056
        lower = max(.26 + .04 * (abs(z) / nose) ** 4,
                    radius + math.sqrt(max(0, arch * arch - fender * fender)) if fender < arch else 0)
        shoulder = min(top - .03, belt)
        c = [(0, top), (.67*topw, top), (.91*topw, top-.026), (topw, top-.105),
             (mass, shoulder), (mass, max(lower+.064, height*.445)), (.95*mass, lower),
             (.81*mass, max(.22, lower-.022))]
        verts += [(x*w, y, z) for x,y in c] + [(-x*w, y, z) for x,y in c[:0:-1]]
    stride = 15
    faces = [list(range(stride))[::-1]]
    for i in range(len(stations)-1):
        for j in range(stride):
            next_j = (j + 1) % stride
            faces.append([i*stride+j, i*stride+next_j, (i+1)*stride+next_j, (i+1)*stride+j])
    faces.append(list(range(len(verts)-stride, len(verts))))
    hull(name + " formed bodywork", verts, faces, body, True)
    for sign in (-1, 1):
        def s(x, y, z):
            return (sign*x*w, y*height, z*nose)
        # Project from the side onto the same stations as the body so curved panels
        # stay just clear of the paint throughout, including at the A and D pillars.
        windows = [(.24,.646,.24,.461,.64,.887),
                   (-.38,.193,-.38,.193,.64,.916),
                   (-.87,-.432,-.837,-.432,.64,.911)]
        for j, (rear, front, rear_top, front_top, bottom, top) in enumerate(windows):
            points = []
            nx, ny = 16, 5
            for yi in range(ny+1):
                fy = yi / ny
                y = height * (bottom + (top - bottom) * fy)
                x0 = rear + (rear_top - rear) * fy
                x1 = front + (front_top - front) * fy
                for xi in range(nx+1):
                    z = nose * (x0 + (x1-x0)*xi/nx)
                    points.append((sign*surface_at(z,y,.018),y,z))
            faces = []
            pitch = nx+1
            for y in range(ny):
                for x in range(nx):
                    i = y*pitch+x
                    face = [i, i+pitch, i+pitch+1, i+1]
                    faces.append(face if sign > 0 else face[::-1])
            glazing = hull(f"Glazing {sign} {j}", points, faces, glass)
            glazing.modifiers.new("Glass returns", "SOLIDIFY").thickness = .004
            outline = [points[x] for x in range(nx+1)]
            outline += [points[y*pitch+nx] for y in range(1,ny+1)]
            outline += [points[ny*pitch+x] for x in range(nx-1,-1,-1)]
            outline += [points[y*pitch] for y in range(ny-1,-1,-1)]
            # Keep fewer vertices on straight portions of each seal.
            trim("Window seal", outline[::2]+[outline[-1]], .010, dark)
        trim("Belt trim", [s(1.002,.610,-.91),s(1.013,.610,.10),s(1.009,.610,.68)], .015, livery)
        for z in (-.43, .205):
            trim("Sliding-door shutline", [s(1.006,.61,z),s(1.003,.39,z),s(.971,.215,z)], .006, edge)
            box("Flush pull", s(1.006,.564,z+.07), (.033,.026,.13), chrome, .009)
        box("Low door protection", s(.991,.254,-.04), (.023,.069,1.81), edge, .012)
        if transit:
            panel("Fleet stripe", [s(1.005,.43,-.89),s(1.005,.43,.70),s(1.005,.501,.70),s(1.005,.501,-.89)], livery)
        box("Mirror stem", s(.98,.65,.56), (.15,.055,.059), edge, .015)
        box("Mirror housing", s(1.063,.693,.58), (.12,.13,.24), body, .025)
        box("Mirror glass", s(1.081,.697,.525), (.093,.097,.022), chrome, .009)
        rod("Tail signature", s(.881,.55,-1.001), s(.881,.738,-.988), .052, red, .040)
        trim("Headlight lower LED", [s(.53,.44,.991),s(.77,.447,.989),s(.93,.512,.947)], .027, white)
        trim("Headlight housing", [s(.57,.489,.982),s(.77,.499,.979),s(.94,.54,.925)], .045, edge)
        trim("Daytime running strip", [s(.57,.512,.982),s(.76,.520,.975),s(.935,.553,.93)], .013, white)
        box("Corner marker", s(.864,.392,.976), (.12,.035,.038), amber, .008)
        for i, a in enumerate(axles):
            parts = []
            x = sign*(w-.125)
            pts = [(0, .087), (.69, .087), (.90, .083), (.99, .063), (1,.041), (1,-.04), (.965,-.085), (.86,-.106),(0,-.106)]
            # Wheels own their origin and roll as a unit (tire, barrel, brake disc, spokes).
            wheel = revolve("Radial tire", [(sign*h+x, rad*radius) for rad,h in pts], 40, tire, axis="x", center=(radius,a))
            parts.append(wheel)
            parts.append(rod("Alloy rim", (x+sign*.076,radius,a),(x+sign*.093,radius,a),radius*.69,chrome))
            parts.append(rod("Inset brake disc", (x+sign*.097,radius,a),(x+sign*.104,radius,a),radius*.53,dark))
            for k in range(10 if not transit else 6):
                ang = math.tau*k/(10 if not transit else 6)
                v = (math.cos(ang),math.sin(ang))
                parts.append(rod("Alloy spoke",(x+sign*.111,radius+v[0]*.05,a+v[1]*.05),
                                 (x+sign*.105,radius+v[0]*radius*.65,a+v[1]*radius*.65),.027,chrome,.019,8))
            parts.append(rod("Hub", (x+sign*.106,radius,a),(x+sign*.123,radius,a),.077,chrome))
            pivot(f"Wheel_{'R' if sign>0 else 'L'}_{i}",(x,radius,a),parts)
    # Windscreen follows the hood-to-roof slope rather than crossing into it.
    screen_points = []
    for i in range(11):
        t = i / 10
        z = nose * (.683 - t * .234)
        _, _, y = section(z)
        width_at = w * (.848 - t * .069)
        screen_points += [(-width_at,y+.012,z),(width_at,y+.012,z)]
    windscreen = hull("Raked laminated windscreen", screen_points,
        [[i*2,i*2+1,i*2+3,i*2+2] for i in range(10)], glass)
    windscreen.modifiers.new("Laminated pane", "SOLIDIFY").thickness = .004
    for x in (-.35,.17):
        rod("Wiper", (x,section(nose*.683)[2]+.025,nose*.683),
            (x+.36,section(nose*.652)[2]+.024,nose*.652),.011,dark,steps=8)
    panel("Rear screen", [(-w*.779,height*.607,-nose-.018),(w*.779,height*.607,-nose-.018),
          (w*.739,height*.778,-nose-.018),(-w*.739,height*.778,-nose-.018)], glass)
    trim("Rear window seal",[(-w*.779,height*.607,-nose-.023),(w*.779,height*.607,-nose-.023),
         (w*.739,height*.778,-nose-.023),(-w*.739,height*.778,-nose-.023),(-w*.779,height*.607,-nose-.023)],.012,dark)
    box("Tailgate handle",(0,height*.565,-nose-.035),(.34,.037,.034),chrome,.009)
    box("Grille recess", (0,height*.421,nose*.988),(width*.53,height*.18,.058),dark,.032)
    for j in range(4 if transit else 3):
        box("Grille blade", (0,height*(.377+j*.037),nose*.998),(width*(.50-j*.022),.025,.036),chrome,.01)
    if not transit:
        for k in range(3):
            ang = math.tau * k / 3
            rod("Three-point emblem",(0,height*.425,nose*1.009),
                (math.sin(ang)*.073,height*.425+math.cos(ang)*.073,nose*1.009),.010,chrome,steps=8)
    box("Lower intake", (0,height*.255,nose*.954),(width*.54,.117,.11),edge,.038)
    box("Rear bumper", (0,height*.211,-nose*.997),(width*.91,.165,.135),edge,.045)
    box("Rear plate", (0,height*.479,-nose-.017),(.39,.095,.032),white,.012)
    box("High stop lamp", (0,height*.856,-nose*.977),(.38,.022,.023),red,.005)
    if transit:
        box("Destination display", (0,height*.929,nose*.461),(.72,.103,.040),edge,.012)
        lettering("Route 12", "12", (0,height*.901,nose*.483),.075,amber)
    export(ASSETS / ("marshrutka.glb" if transit else "mercedes_v_class.glb"))


def lettering(name, value, p, size, mat):
    font = bpy.data.curves.new(name, "FONT")
    font.body = value
    font.align_x = "CENTER"
    font.size = size
    obj = bpy.data.objects.new(name, font)
    bpy.context.collection.objects.link(obj)
    obj.location = coords(p)
    obj.rotation_euler.x = math.pi / 2
    font.materials.append(mat)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.convert(target="MESH")
    bpy.context.object.select_set(False)


def revolve(name, profile, segments, mat, axis="y", center=(0,0)):
    points = []
    for z, rad in profile:
        for j in range(segments):
            theta = math.tau*j/segments
            a, b = rad*math.cos(theta), rad*math.sin(theta)
            points.append((a,z,b) if axis == "y" else (z,center[0]+a,center[1]+b))
    faces = []
    for i in range(len(profile)-1):
        for j in range(segments):
            n = (j+1)%segments
            faces.append([i*segments+j,(i+1)*segments+j,(i+1)*segments+n,i*segments+n])
    return hull(name,points,faces,mat,True)


def cylinder():
    start()
    steel = paint("Blue enamel", (.045,.27,.54), .32, .26)
    ivory = paint("Hydro-test collar", (.85,.86,.72), .55)
    foot = paint("Scuffed foot", (.021,.034,.049), .6, .35)
    brass = paint("Regulator brass", (.54,.28,.052), .30, .69)
    green = paint("Green safety indicator", (.15,.57,.24), .42)
    revolve("Spun steel tank", [(-.723,0),(-.723,.223),(-.696,.269),(-.657,.295),(-.565,.32),
            (.27,.32),(.366,.315),(.445,.286),(.515,.243),(.567,.180),(.604,.119),(.617,.082),(.62,0)], 40, steel)
    revolve("Pressed foot ring", [(-.725,.21),(-.725,.266),(-.704,.281),(-.648,.284),(-.633,.271)], 32, foot)
    revolve("Helium service marking", [(.320,.326),(.367,.323),(.407,.309)], 40, ivory)
    rod("Neck thread", (0,.571,0),(0,.674,0),.089,foot,.066)
    rod("Valve stem",(0,.613,0),(0,.725,0),.054,brass)
    rod("Outlet and cap",(-.018,.667,0),(.137,.667,0),.044,brass,.037,12)
    rod("Indicator lever",(-.09,.711,0),(.066,.711,0),.030,green,.031,10)
    box("Serial plate",(0,.14,.319),(.152,.091,.012),ivory,.011)
    lettering("Helium stamp","He",(0,.115,.328),.063,foot)
    export(EVENTS / "helium.glb")


def worker():
    start()
    vest = paint("Hi-vis orange",(.86,.194,.024),.65,.0,.15)
    wax = paint("Reflective tape",(.73,.80,.71),.35,.25,.29)
    clothes = paint("Blue polycotton",(.045,.078,.099),.78)
    skin = paint("Face and ears",(.58,.318,.188),.71)
    sole = paint("Safety boot rubber",(.037,.035,.031),.8)
    wood = paint("Birch broom shaft",(.38,.226,.103),.59)
    bristle = paint("Broom bristles",(.235,.138,.061),.85)
    for sign in (-1,1):
        x = sign*.17
        rod("Trouser leg",(x,.14,-.018),(x,.87,0),.108,clothes,.135)
        box("Safety boot",(x,.084,.063),(.24,.17,.33),sole,.044)
        box("Ankle tape",(x,.304,-.017),(.216,.056,.207),wax,.017)
    rounded("Winter jacket",(0,1.13,0),(.30,.39,.192),clothes)
    box("Tabard",(0,1.127,.095),(.523,.459,.262),vest,.061)
    for sign in (-1,1):
        box("Reflector strip",(sign*.154,1.173,.232),(.056,.323,.012),wax,.007)
    box("Waist reflector",(0,1.00,.237),(.476,.055,.017),wax,.008)
    rod("Neck",(0,1.38,0),(0,1.54,0),.092,skin)
    rounded("Head",(0,1.592,.014),(.142,.177,.133),skin)
    for sign in (-1,1):
        rounded("Ear",(sign*.131,1.583,.009),(.029,.044,.027),skin)
        rounded("Brow",(sign*.049,1.631,.126),(.031,.01,.012),clothes)
    rounded("Nose",(0,1.585,.130),(.027,.033,.036),skin)
    rounded("Knit cap",(0,1.695,.009),(.153,.104,.138),clothes)
    box("Cap visor",(0,1.642,.111),(.262,.048,.215),clothes,.023)
    rod("Left sleeve",(-.22,1.35,.02),(-.35,1.12,.10),.087,clothes,.074)
    rod("Left forearm",(-.35,1.12,.10),(-.24,1.05,.25),.071,clothes,.064)
    rounded("Left glove",(-.24,1.05,.25),(.064,.061,.071),sole)
    parts = [
        rod("Throwing sleeve",(.23,1.36,.00),(.38,1.17,.085),.085,clothes,.070),
        rod("Throwing forearm",(.38,1.17,.085),(.36,1.11,.30),.069,clothes,.057),
        rounded("Throwing glove",(.36,1.11,.30),(.064,.060,.064),sole),
        rod("Broom shaft",(.43,.23,.37),(.322,1.57,.26),.023,wood),
        box("Brush head",(.43,.21,.369),(.31,.09,.16),wood,.025)
    ]
    for j in range(15):
        x = .30 + .018*j
        parts.append(rod("Bristle bundle",(x,.195,.37),(x+(.43-x)*-.17,.057,.385),
                         .016,bristle,.018,7))
    pivot("Sweep",(.225,1.36,.012),parts)
    export(EVENTS/"janitor.glb")


def litter():
    start()
    dark = paint("Black refuse sack",(.045,.052,.044),.67)
    tag = paint("Ochre tie",(.72,.32,.052),.68)
    angles = 9
    rings = [(-.118,.127),(-.083,.238),(.016,.254),(.10,.183),(.149,.079),(.19,.035)]
    points = [(math.cos(i*math.tau/angles)*r*(1+.13*math.sin(i*3+j)),y,
               math.sin(i*math.tau/angles)*r*.8*(1+.09*math.cos(i+j*3))) for j,(y,r) in enumerate(rings) for i in range(angles)]
    faces = [list(range(angles))[::-1]]
    for j in range(len(rings)-1):
        for i in range(angles):
            n = (i+1)%angles
            faces.append([j*angles+i,j*angles+n,(j+1)*angles+n,(j+1)*angles+i])
    faces.append(list(range(len(points)-angles,len(points))))
    hull("Tied rubbish bag", points, faces, dark, True)
    rod("Tied tape",(-.02,.148,0),(.104,.211,.014),.018,tag,.013)
    export(EVENTS/"bag.glb")
    start()
    label = paint("Recycling blue",(.074,.332,.445),.51,.21)
    foil = paint("Crushed aluminium",(.55,.65,.66),.39,.58)
    revolve("Dented drink tin",[(-.128,0),(-.128,.074),(-.108,.099),(-.068,.10),
                                 (.043,.081),(.106,.098),(.126,.081),(.126,0)],18,label)
    rod("Lid", (0,.118,0),(0,.134,0),.082,foil,steps=18)
    box("Pull tab",(.016,.139,0),(.047,.009,.029),foil,.005)
    box("Folded carton",(-.124,-.026,.075),(.27,.044,.18),
        paint("Cardboard fibres",(.53,.296,.113),.84),.018)
    export(EVENTS/"can.glb")


if __name__ == "__main__":
    van(False)
    van(True)
    cylinder()
    worker()
    litter()

