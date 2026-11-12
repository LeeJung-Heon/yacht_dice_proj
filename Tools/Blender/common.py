"""앱 좌표로 조형하고, Blender에서 렌더한 뒤 Y-up 정점을 내보낸다."""
import json
import math
import zipfile
from pathlib import Path
import bpy
import bmesh
from mathutils import Vector, Matrix
from pxr import Usd, UsdGeom, UsdUtils

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "build/blender"
RESOURCES = ROOT / "App/Resources/Snakes3D"
MATERIALS = {}


def xyz(p):
    return Vector((p[0], -p[2], p[1]))


def reset():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    MATERIALS.clear()
    for collection in [bpy.data.meshes,bpy.data.materials,bpy.data.curves,bpy.data.images,bpy.data.cameras,bpy.data.lights]:
        for item in list(collection):
            if item.users == 0:
                collection.remove(item)
    for directory in [BUILD / "previews", RESOURCES]:
        directory.mkdir(parents=True, exist_ok=True)


def maps():
    return json.loads((ROOT / "Tools/Blender/data/snakes-maps.json").read_text())["maps"]


def material(name, color, roughness=0.5, metal=0):
    if name in MATERIALS:
        return MATERIALS[name]
    value = bpy.data.materials.new(name)
    value.use_nodes = True
    rgb = [((color >> shift) & 255)/255 for shift in (16,8,0)]
    linear = [v/12.92 if v <= 0.04045 else ((v+0.055)/1.055)**2.4 for v in rgb]
    bsdf = value.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*linear, 1)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metal
    value.diffuse_color = (*linear,1)
    MATERIALS[name] = value
    return value


def finish(obj, mat, bevel=0, smooth=False):
    obj.data.materials.append(mat)
    if bevel:
        modifier = obj.modifiers.new("빛을 받는 모서리", "BEVEL")
        modifier.width = bevel
        modifier.segments = 2
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    for polygon in obj.data.polygons:
        polygon.use_smooth = smooth
    return obj


def box(name, p, size, mat, bevel=0.04):
    bpy.ops.mesh.primitive_cube_add(size=1, location=xyz(p))
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = (size[0], size[2], size[1])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return finish(obj,mat,min(bevel,min(size)*0.24))


def cylinder(name,p,r,h,mat,segments=16,top=None,bevel=0.015):
    bpy.ops.mesh.primitive_cone_add(vertices=segments, radius1=r, radius2=r if top is None else top, depth=h, location=xyz(p))
    obj = bpy.context.object
    obj.name = name
    return finish(obj,mat,min(bevel,h*0.2),True)


def rod(name,a,b,r,mat,segments=12):
    start,end = xyz(a),xyz(b)
    obj = cylinder(name,(0,0,0),r,(end-start).length,mat,segments,bevel=r*0.22)
    obj.location = (start+end)/2
    obj.rotation_euler = (end-start).to_track_quat("Z","Y").to_euler()
    return obj


def ball(name,p,size,mat,subdivisions=2):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=subdivisions, radius=1, location=xyz(p))
    obj = bpy.context.object
    obj.name = name
    obj.scale = (size[0],size[2],size[1])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return finish(obj,mat,smooth=True)


def mesh(name,vertices,faces,mat,bevel=0):
    data = bpy.data.meshes.new(name)
    data.from_pydata([xyz(v) for v in vertices],[],faces)
    data.update()
    bm=bmesh.new(); bm.from_mesh(data)
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces)); bm.to_mesh(data); bm.free()
    obj = bpy.data.objects.new(name,data)
    bpy.context.collection.objects.link(obj)
    return finish(obj,mat,bevel=bevel)


def tube(name,points,r,mat,sides=8):
    vertices,faces = [],[]
    for i,p in enumerate(points):
        tangent = Vector(points[min(i+1,len(points)-1)])-Vector(points[max(0,i-1)])
        tangent.normalize()
        side = tangent.cross(Vector((0,1,0))).normalized()
        if side.length < 0.1:
            side = Vector((1,0,0))
        normal = side.cross(tangent).normalized()
        for j in range(sides):
            angle = j*2*math.pi/sides
            vertices.append(Vector(p)+r*(math.cos(angle)*side+math.sin(angle)*normal))
    for i in range(len(points)-1):
        for j in range(sides):
            a=i*sides+j; b=i*sides+(j+1)%sides
            faces.append((a,b,b+sides,a+sides))
    faces.extend([tuple(reversed(range(sides))),tuple((len(points)-1)*sides+j for j in range(sides))])
    obj = mesh(name,vertices,faces,mat)
    for p in obj.data.polygons:
        p.use_smooth=True
    return obj


def ring(name,p,r,thickness,mat):
    points = [(p[0]+r*math.cos(i*math.tau/32),p[1],p[2]+r*math.sin(i*math.tau/32)) for i in range(33)]
    return tube(name,points,thickness,mat)


def empty(name,p=(0,0,0)):
    obj = bpy.data.objects.new(name,None)
    bpy.context.collection.objects.link(obj)
    obj.location=xyz(p)
    return obj


def group_new(name,p,previous):
    bpy.context.view_layer.update()
    parent=empty(name,p)
    bpy.context.view_layer.update()
    for obj in list(bpy.context.scene.objects):
        if obj not in previous and obj != parent and obj.parent is None:
            matrix=obj.matrix_world.copy()
            obj.parent=parent
            obj.matrix_world=matrix
    return parent


def join_materials():
    groups={}
    for obj in list(bpy.context.scene.objects):
        if obj.type == "MESH":
            key=(obj.parent.name if obj.parent else "static",obj.data.materials[0].name)
            groups.setdefault(key,[]).append(obj)
    for (parent,mat),objects in sorted(groups.items()):
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active=objects[0]
        if len(objects) > 1:
            bpy.ops.object.join()
        objects[0].name=f"{parent}__{mat}"
        # 연결 노드의 원점과 정적 메시의 원점을 명시적으로 보존한다.
        bpy.context.scene.cursor.location=objects[0].parent.matrix_world.translation if objects[0].parent else (0,0,0)
        bpy.ops.object.origin_set(type="ORIGIN_CURSOR")


def budget():
    result={"staticTriangles":0,"staticDraws":0,"effectTriangles":0,"effectDraws":0}
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH":
            continue
        obj.data.calc_loop_triangles()
        kind="effect" if obj.parent else "static"
        result[kind+"Triangles"]+=len(obj.data.loop_triangles)
        result[kind+"Draws"]+=len(obj.data.materials)
    return result


def preview(name,detail=False):
    scene=bpy.context.scene
    resting_waves=[o for o in scene.objects if o.type == "MESH" and o.parent and o.parent.name.startswith("wave.")]
    for obj in resting_waves: obj.hide_render=True
    tokens=[o for o in scene.objects if o.type == "EMPTY" and o.name.startswith("token.")] if detail else []
    for obj,p in zip(tokens,[(-0.43,0,-0.43),(0.43,0,-0.43),(-0.43,0,0.43),(0.43,0,0.43)]):
        obj.location=xyz(p)
    scene.render.engine="CYCLES"
    scene.cycles.samples=24
    scene.cycles.use_denoising=True
    scene.render.resolution_x=1100
    scene.render.resolution_y=1000
    scene.render.resolution_percentage=100
    scene.world.use_nodes=True
    scene.world.node_tree.nodes["Background"].inputs["Color"].default_value=(0.55,0.58,0.62,1)
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value=0.45
    scene.view_settings.view_transform="AgX"
    lights=[]
    for location,power,size in [((-7,15,8),1900,8),((8,6,-10),1100,7)]:
        data=bpy.data.lights.new("미리보기 조명","AREA"); data.energy=power; data.shape="DISK"; data.size=size
        obj=bpy.data.objects.new("미리보기 조명",data); scene.collection.objects.link(obj); obj.location=xyz(location)
        obj.rotation_euler=(-obj.location).to_track_quat("-Z","Y").to_euler(); lights.append(obj)
    data=bpy.data.cameras.new("미리보기 카메라"); camera=bpy.data.objects.new("미리보기 카메라",data); scene.collection.objects.link(camera)
    scene.camera=camera; data.type="ORTHO"; data.ortho_scale=16.6 if not detail else 3
    data.shift_y=0.03 if not detail else 0
    poses=[("default",(9.5,18,22)),("detail",(-12,11,17))] if not detail else [("default",(2,3,4)),("detail",(-3,2,4))]
    for angle,position in poses:
        camera.location=xyz(position); target=xyz((0,0.4 if not detail else 0,0))
        camera.rotation_euler=(target-camera.location).to_track_quat("-Z","Y").to_euler()
        scene.render.filepath=str(BUILD/"previews"/f"{name}-{angle}.png")
        bpy.ops.render.render(write_still=True)
    for obj in resting_waves: obj.hide_render=False
    for obj in tokens:
        obj.location=(0,0,0)
    for obj in lights+[camera]:
        bpy.data.objects.remove(obj,do_unlink=True)


def export(name,path=None,render=True,detail=False,bake_textures=False):
    join_materials()
    if bake_textures:
        from bake import bake
        bake(name)
    report=budget()
    (BUILD/f"{name}-budget.json").write_text(json.dumps(report,indent=2)+"\n")
    bpy.ops.wm.save_as_mainfile(filepath=str(BUILD/f"{name}.blend"))
    if render:
        preview(name,detail)
    # Z-up Blender 좌표를 정점과 노드 변환에 직접 구워 뿌리 회전을 없앤다.
    convert=Matrix.Rotation(-math.pi/2,4,"X")
    objects=list(bpy.context.scene.objects)
    local={obj:obj.matrix_basis.copy() for obj in objects}
    for obj in objects:
        if obj.type == "MESH":
            obj.data.transform(convert)
        obj.matrix_basis=convert@local[obj]@convert.inverted()
    usd=BUILD/f"{name}.usdc"
    bpy.ops.wm.usd_export(filepath=str(usd), export_materials=True, export_animation=False, export_cameras=False, export_lights=False, export_custom_properties=False, generate_preview_surface=True, convert_orientation=False, overwrite_textures=True)
    stage=Usd.Stage.Open(str(usd))
    UsdGeom.SetStageUpAxis(stage,UsdGeom.Tokens.y)
    UsdGeom.SetStageMetersPerUnit(stage,1)
    for prim in stage.Traverse():
        for prefix in ("lift_","gear_","wave_","token_"):
            if prim.GetName().startswith(prefix) and "__" not in prim.GetName():
                prim.SetDisplayName(prim.GetName().replace("_",".",1))
    stage.GetRootLayer().Save()
    dest=path or RESOURCES/f"{name}.usdz"
    UsdUtils.CreateNewUsdzPackage(str(usd),str(dest))
    if bake_textures:
        # 재생성할 때 이전 UV 아틀라스를 포장하는 회귀를 결과물에서 검사한다.
        with zipfile.ZipFile(dest) as archive:
            for kind in ["color", "normal", "roughness"]:
                filename=f"{name}-{kind}.png"
                source=BUILD/"textures"/name/filename
                if archive.read("textures/"+filename) != source.read_bytes():
                    raise RuntimeError(f"새로 구운 텍스처와 USDZ가 다르다: {filename}")
    print(json.dumps({"asset":str(dest),**report}))


def trough(name,points,width,mat,edge):
    """두께가 있는 열린 U자 단면과 둥근 입술을 곡선에 잇는다."""
    profile=[(-0.34,-0.025),(0.34,-0.025),(0.45,0.025),(0.48,0.15),(0.57,0.15),(0.55,0.01),(0.40,-0.08),(-0.40,-0.08),(-0.55,0.01),(-0.57,0.15),(-0.48,0.15),(-0.45,0.025)]
    vertices,faces,sides=[],[],[]
    n=len(profile)
    for i,p in enumerate(points):
        tangent=Vector(points[min(i+1,len(points)-1)])-Vector(points[max(0,i-1)])
        side=Vector((-tangent.z,0,tangent.x)).normalized(); sides.append(side)
        for lateral,up in profile:
            vertices.append(Vector(p)+side*lateral*width+Vector((0,up,0)))
    for i in range(len(points)-1):
        for j in range(n):
            a=i*n+j;b=i*n+(j+1)%n
            faces.append((a,b,b+n,a+n))
    faces.extend([tuple(reversed(range(n))),tuple((len(points)-1)*n+j for j in range(n))])
    obj=mesh(name,vertices,faces,mat)
    for p in obj.data.polygons:
        p.use_smooth=True
    for sign in [-1,1]:
        tube(name+" 둥근 가장자리",[Vector(p)+side*sign*0.525*width+Vector((0,0.15,0)) for p,side in zip(points,sides)],0.022,edge)
    return obj


def shell(name,points,r,mat,sides=16):
    """양끝이 열린 불투명 관을 안팎 두 겹으로 만든다."""
    vertices,faces=[],[]
    for i,p in enumerate(points):
        tangent=(Vector(points[min(i+1,len(points)-1)])-Vector(points[max(0,i-1)])).normalized()
        side=tangent.cross(Vector((0,1,0))).normalized()
        if side.length<.1: side=Vector((1,0,0))
        normal=side.cross(tangent).normalized()
        for radius in [r,r-.035]:
            for j in range(sides):
                a=j*math.tau/sides
                vertices.append(Vector(p)+radius*(math.cos(a)*side+math.sin(a)*normal))
    stride=sides*2
    for i in range(len(points)-1):
        for layer in [0,1]:
            for j in range(sides):
                a=i*stride+layer*sides+j; b=i*stride+layer*sides+(j+1)%sides
                faces.append((a,b,b+stride,a+stride) if layer==0 else (b,a,a+stride,b+stride))
    for i in [0,len(points)-1]:
        for j in range(sides):
            a=i*stride+j; b=i*stride+(j+1)%sides
            faces.append((a,b,b+sides,a+sides))
    obj=mesh(name,vertices,faces,mat)
    for face in obj.data.polygons: face.use_smooth=True
    return obj
