"""활쏘기 전용 조명을 굽고 공용 Y-up 변환으로 내보낸다."""
import sys
import math
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import bpy
from pxr import Usd, UsdUtils, Tf
import common as c
import archery_range
import archery_venues
from archery import geometry

args=sys.argv[sys.argv.index('--')+1:]
name=args[0]
venue=name.removeprefix('archery-range-') if name.startswith('archery-range-') else 'dusk'
if name.startswith('archery-range-'): name='archery-range'
folder=c.ROOT/'App/Resources/Archery3D'
folder.mkdir(parents=True,exist_ok=True)


def lighting():
    scene=bpy.context.scene
    scene.world.use_nodes=True
    scene.world.node_tree.nodes['Background'].inputs['Color'].default_value=(.35,.47,.65,1)
    scene.world.node_tree.nodes['Background'].inputs['Strength'].default_value=.7
    data=bpy.data.lights.new('저녁 해','SUN'); data.energy=2.0; data.angle=.18; data.color=(1,.72,.5)
    light=bpy.data.objects.new(data.name,data); scene.collection.objects.link(light); light.rotation_euler=(.45,-.5,-.65)


def bake(name,size,objects=None):
    scene=bpy.context.scene
    meshes=objects if objects is not None else [o for o in scene.objects if o.type=='MESH']
    bpy.ops.object.select_all(action='DESELECT')
    for obj in meshes: obj.select_set(True)
    bpy.context.view_layer.objects.active=meshes[0]
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(75),island_margin=.003)
    bpy.ops.object.mode_set(mode='OBJECT')
    materials={m for obj in meshes for m in obj.data.materials}
    image=bpy.data.images.new(f'archery-{name}',width=size,height=size,alpha=False)
    for mat in materials:
        node=mat.node_tree.nodes.new('ShaderNodeTexImage'); node.image=image; mat.node_tree.nodes.active=node
    scene.render.engine='CYCLES'; scene.cycles.samples=16
    scene.render.bake.margin=3
    bpy.ops.object.bake(type='COMBINED')
    path=c.BUILD/'textures'/f'archery-{name}.png'; path.parent.mkdir(parents=True,exist_ok=True)
    if name.startswith('range-') and name.endswith('-detail') and venue!='dusk': image.scale(512,512)
    image.filepath_raw=str(path); image.file_format='PNG'; image.save()
    mat=bpy.data.materials.new('구운 저녁빛'); mat.use_nodes=True
    nodes=mat.node_tree.nodes; links=mat.node_tree.links
    tex=nodes.new('ShaderNodeTexImage'); tex.image=image
    shader=nodes.get('Principled BSDF'); links.new(tex.outputs['Color'],shader.inputs['Base Color'])
    shader.inputs['Roughness'].default_value=1
    for obj in meshes:
        obj.data.materials.clear(); obj.data.materials.append(mat)
        for face in obj.data.polygons: face.material_index=0


def shadow():
    scene=bpy.context.scene
    meshes=[o for o in scene.objects if o.type=='MESH']
    plane=c.mesh('shadow',[(-3,.002,2),(3,.002,2),(3,.002,-4),(-3,.002,-4)],[(0,1,2,3)],c.material('shadow.surface',0xFFFFFF))
    plane.is_shadow_catcher=True
    for obj in meshes: obj.visible_camera=False
    scene.render.film_transparent=True
    scene.render.resolution_x=256; scene.render.resolution_y=256
    data=bpy.data.cameras.new('접지 그림자'); camera=bpy.data.objects.new(data.name,data); scene.collection.objects.link(camera)
    data.type='ORTHO'; data.ortho_scale=6
    camera.location=c.xyz((0,10,-1)); camera.rotation_euler=(0,0,0); scene.camera=camera
    path=c.BUILD/'textures'/'archery-shadow.png'; scene.render.filepath=str(path)
    scene.render.image_settings.color_mode='RGBA'
    bpy.ops.render.render(write_still=True)
    for obj in meshes: obj.visible_camera=True
    scene.render.film_transparent=False
    bpy.data.objects.remove(camera,do_unlink=True)
    plane.is_shadow_catcher=False
    mat=bpy.data.materials.new('shadow.alpha'); mat.use_nodes=True
    tex=mat.node_tree.nodes.new('ShaderNodeTexImage'); tex.image=bpy.data.images.load(str(path))
    shader=mat.node_tree.nodes.get('Principled BSDF')
    mat.node_tree.links.new(tex.outputs['Color'],shader.inputs['Base Color'])
    mat.node_tree.links.new(tex.outputs['Alpha'],shader.inputs['Alpha'])
    plane.data.materials.clear(); plane.data.materials.append(mat)
    uv=plane.data.uv_layers.new()
    for loop,point in zip(uv.data,[(0,0),(1,0),(1,1),(0,1)]): loop.uv=point


def preview(name):
    scene=bpy.context.scene
    scene.render.engine='CYCLES'; scene.cycles.samples=16; scene.cycles.use_denoising=True
    scene.render.resolution_x=480; scene.render.resolution_y=900; scene.render.resolution_percentage=100
    data=bpy.data.cameras.new('앱 카메라'); camera=bpy.data.objects.new('앱 카메라',data); scene.collection.objects.link(camera); scene.camera=camera
    g=geometry()
    poses=[(f'aim-{i+1}',g['aimEye'],(0,g['targetHeight'],-g['distances'][i]),g['aimFOV']) for i in [0,2]] if name=='range' else [('impact',(0,g['targetHeight'],g['impactBack']),(0,g['targetHeight'],0),g['flightFOV'])] if name=='target' else [('detail',(.8,.6,1.5),(0,0,.4),40)]
    for label,eye,at,fov in poses:
        previous=set(scene.objects)
        if name=='range':
            saved_materials=c.MATERIALS.copy(); c.MATERIALS.clear()
            __import__('archery_target').build()
            c.MATERIALS.clear(); c.MATERIALS.update(saved_materials)
        if name in ['range','target']:
            for i,color in enumerate([0xEEEBDD,0xEEEBDD,0x23313A,0x23313A,0x438DB0,0x438DB0,0xD85D60,0xD85D60,0xF2D56D,0xF2D56D]):
                radius=g['faceRadius']*(10-i)/10
                points=[(radius*math.cos(j*math.tau/64),g['targetHeight']+radius*math.sin(j*math.tau/64),.051+i*.001) for j in range(64)]
                c.mesh('preview.face',points,[tuple(range(64))],c.material(f'preview.ring.{i}',color))
        if name=='range':
            group=c.group_new('preview.target',(0,0,0),previous)
            group.location=c.xyz((0,0,at[2]))
            decor=bpy.data.objects.get('venue_backstop')
            if decor: decor.location=c.xyz((0,0,at[2]))
        for obj in scene.objects:
            if obj.type=='MESH' and obj.parent and obj.parent.name.startswith('flag_pose_'):
                obj.hide_render=obj.parent.name!='flag_pose_4'
        camera.location=c.xyz(eye); camera.rotation_euler=(c.xyz(at)-camera.location).to_track_quat('-Z','Y').to_euler()
        data.sensor_fit='VERTICAL'; data.angle=math.radians(fov)
        scene.render.filepath=str(c.BUILD/'previews'/f'archery-{name}-{venue}-{label}.png'); bpy.ops.render.render(write_still=True)
        if name=='range' and decor: decor.location=c.xyz((0,0,-220))
        for obj in list(scene.objects):
            if obj not in previous: bpy.data.objects.remove(obj,do_unlink=True)
    if name=='range':
        # 대표 경관의 넓은 가로 화각에서도 하늘 돔의 바깥이 드러나지 않게 한다.
        source=next(o for o in scene.objects if o.type=='MESH' and 'sky' in o.name)
        backdrop_material=source.data.materials[0].copy()
        nodes=backdrop_material.node_tree.nodes;links=backdrop_material.node_tree.links
        texture=next(n for n in nodes if n.type=='TEX_IMAGE' and n.image)
        emission=nodes.new('ShaderNodeEmission');links.new(texture.outputs['Color'],emission.inputs[0]);links.new(emission.outputs[0],nodes.get('Material Output').inputs['Surface'])
        backdrop=c.mesh('preview.backdrop',[(-500,-20,-155),(500,-20,-155),(500,500,-155),(-500,500,-155)],[(0,1,2,3)],backdrop_material)
        uv=backdrop.data.uv_layers.new()
        for loop,point in zip(uv.data,[(0,0),(1,0),(1,1),(0,1)]): loop.uv=(point[0],(-20+point[1]*520)/90)
        texture.extension='EXTEND'
        poses={
            'dusk':((-10.5,3,-57),(-10.5,3.8,-65),50),
            'forest':((-10.5,1.65,-43),(-10.5,3.5,-65),60),
            'snow':((14,3,-28),(12,4,-78),52),
            'coast':((8,4,-62),(12,6,-90),48)}
        eye,at,fov=poses[venue]
        if venue=='forest':
            from archery_portrait import forest_canopy
            forest_canopy()
            sun=next(o for o in scene.objects if o.type=='LIGHT' and o.data.type=='SUN')
            sun.data.color=(1,.96,.80);sun.rotation_euler=(.25,-.45,-.6)
        if venue=='snow':
            from archery_portrait import snow_shore
            snow_shore()
            sun=next(o for o in scene.objects if o.type=='LIGHT' and o.data.type=='SUN')
            sun.data.color=(1,.94,.85);sun.rotation_euler=(.25,-.45,-.6)
        camera.location=c.xyz(eye);camera.rotation_euler=(c.xyz(at)-camera.location).to_track_quat('-Z','Y').to_euler();data.angle=math.radians(fov)
        scene.render.image_settings.file_format='JPEG';scene.render.image_settings.quality=85
        scene.render.filepath=str(folder/f'{venue}-portrait.jpg');bpy.ops.render.render(write_still=True)
        scene.render.resolution_x=360;scene.render.resolution_y=240
        if venue=='snow':data.angle=math.radians(42)
        scene.render.filepath=str(folder/f'{venue}-thumb.jpg');bpy.ops.render.render(write_still=True)
        scene.render.resolution_x=480;scene.render.resolution_y=900;scene.render.image_settings.file_format='PNG'
    if name=='range': bpy.data.objects.remove(backdrop,do_unlink=True)
    bpy.data.objects.remove(camera,do_unlink=True)
    for obj in scene.objects:
        if obj.type=='MESH' and obj.parent and obj.parent.name.startswith('flag_pose_'): obj.hide_render=False


def preview_saved_range():
    bpy.ops.wm.open_mainfile(filepath=str(c.BUILD/f'archery-range-{venue}.blend'))
    c.MATERIALS.clear()
    # 이미 구운 장면에는 조명을 다시 더하지 않고 앱의 Unlit 표시를 따른다.
    for mat in bpy.data.materials:
        if not mat.use_nodes:continue
        nodes=mat.node_tree.nodes;links=mat.node_tree.links;shader=nodes.get('Principled BSDF')
        if shader is None or shader.inputs['Alpha'].is_linked or shader.inputs['Alpha'].default_value<1:continue
        emit=nodes.new('ShaderNodeEmission');emit.inputs[0].default_value=shader.inputs['Base Color'].default_value
        if shader.inputs['Base Color'].is_linked:links.new(shader.inputs['Base Color'].links[0].from_socket,emit.inputs[0])
        links.new(emit.outputs[0],nodes.get('Material Output').inputs['Surface'])
    lighting();preview('range')


def preserve_smoke_opacity(output):
    # Blender 5.3이 고정 알파를 1로 내보내므로 원본 재질의 연무 알파를 복원한다.
    usd=c.BUILD/f'archery-{output}.usdc'
    stage=Usd.Stage.Open(str(usd))
    for material in bpy.data.materials:
        if not material.name.startswith('glow.smoke.haze.'):continue
        alpha=material.node_tree.nodes['Principled BSDF'].inputs['Alpha'].default_value
        path=f'/root/_materials/{Tf.MakeValidIdentifier(material.name)}/Principled_BSDF'
        stage.GetPrimAtPath(path).GetAttribute('inputs:opacity').Set(alpha)
    stage.GetRootLayer().Save()
    UsdUtils.CreateNewUsdzPackage(str(usd),str(folder/f'{output}.usdz'))


for item in (['arrow','target','range'] if name=='archery' else [name.removeprefix('archery-')]):
    c.reset()
    if '--preview-only' in args:
        preview_saved_range();continue
    if item=='axis':
        for i,p in enumerate([(0,0,0),(0,1.5,-20),(0,1.5,-60),(8,0,-40)]): c.empty(f'marker_{i}',p)
        c.box('axis',(0,0,0),(.01,.01,.01),c.material('axis',0xffffff),0)
        c.export('archery-axis',path=c.ROOT/'Tools/Blender/data/archery-axis.usdz',render=False)
        continue
    if item=='range':
        m=archery_range.range_base(venue)
        if "--base" not in args:
            if venue == "dusk": archery_range.background(m)
            else: archery_venues.landscape(venue,m)
            archery_range.windsocks(m)
            archery_venues.sky(venue)
    else: __import__(f"archery_{item}").build()
    lighting()
    if item == 'range' and venue != 'dusk':
        sun=next(o for o in bpy.context.scene.objects if o.type=='LIGHT' and o.data.type=='SUN')
        sun.data.color=(1,.94,.8);sun.data.energy=2.5
        sun.rotation_euler=(.3,-.3,-.6) if venue=='forest' else (1.25,-.3,-.6)

    c.join_materials()
    if item=='range' and '--base' not in args:
        triangles=0
        for obj in bpy.context.scene.objects:
            if obj.type=='MESH' and not (obj.parent and obj.parent.name.startswith('windsock.')):
                obj.data.calc_loop_triangles();triangles+=len(obj.data.loop_triangles)
        print(f'{venue}: 정적 삼각형 {triangles}',flush=True)
        assert 90000<=triangles<=150000, f'정적 삼각형 예산을 벗어났다: {triangles}'
    if item!='range' and '--no-render' not in args: preview(item)
    if item=='range':
        meshes=[o for o in bpy.context.scene.objects if o.type=='MESH' and 'sky' not in o.name and 'moon' not in o.name and 'cover' not in o.name and 'glow' not in o.name]
        ground=[o for o in meshes if 'ground.grass' in o.name]
        bake('range-'+venue+'-ground',1024,ground)
        bake('range-'+venue+'-detail',1024,[o for o in meshes if o not in ground])
    else:
        bake(item,1024 if item=='target' else 256,
             [o for o in bpy.context.scene.objects if o.type=='MESH' and 'flag_pose_' not in o.name])
    if item=='target':
        poses=[o for o in bpy.context.scene.objects if o.type=='MESH' and 'flag_pose_' in o.name]
        for obj in poses: obj.hide_render=not obj.name.startswith('flag_pose_4__')
        shadow()
        for obj in poses: obj.hide_render=False
    for obj in list(bpy.context.scene.objects):
        if obj.type=='LIGHT': bpy.data.objects.remove(obj,do_unlink=True)
    output=f'range-{venue}' if item=='range' else item
    c.export(f'archery-{output}',path=folder/f'{output}.usdz',render=False)
    if item=='range' and venue=='snow':preserve_smoke_opacity(output)
    if item=='range': assert (folder/f'{output}.usdz').stat().st_size<=8*1024**2, '사로 파일이 8MiB를 넘는다'
    if item=='range' and '--no-render' not in args: preview_saved_range()
