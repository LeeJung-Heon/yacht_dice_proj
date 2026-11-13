"""활쏘기 전용 조명을 굽고 공용 Y-up 변환으로 내보낸다."""
import sys
import math
import json
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import bpy
import common as c
import archery

args=sys.argv[sys.argv.index('--')+1:]
name=args[0]
folder=c.ROOT/'App/Resources/Archery3D'
folder.mkdir(parents=True,exist_ok=True)


def lighting():
    scene=bpy.context.scene
    scene.world.use_nodes=True
    scene.world.node_tree.nodes['Background'].inputs['Color'].default_value=(.35,.47,.65,1)
    scene.world.node_tree.nodes['Background'].inputs['Strength'].default_value=.7
    data=bpy.data.lights.new('저녁 해','SUN'); data.energy=2.0; data.angle=.18; data.color=(1,.72,.5)
    light=bpy.data.objects.new(data.name,data); scene.collection.objects.link(light); light.rotation_euler=(.45,-.5,-.65)


def bake(name,size):
    scene=bpy.context.scene
    meshes=[o for o in scene.objects if o.type=='MESH']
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
    poses=[('aim-1',(0,1.65,0),(0,1.5,-20),35),('aim-3',(0,1.65,0),(0,1.5,-60),35)] if name=='range' else [('impact',(0,1.5,3.1),(0,1.5,0),40)] if name=='target' else [('detail',(.8,.6,1.5),(0,0,.4),40)]
    for label,eye,at,fov in poses:
        camera.location=c.xyz(eye); camera.rotation_euler=(c.xyz(at)-camera.location).to_track_quat('-Z','Y').to_euler()
        data.sensor_fit='VERTICAL'; data.angle=math.radians(fov)
        scene.render.filepath=str(c.BUILD/'previews'/f'archery-{name}-{label}.png'); bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(camera,do_unlink=True)


for item in (['arrow','target','range'] if name=='archery' else [name.removeprefix('archery-')]):
    c.reset()
    if item=='axis':
        for i,p in enumerate([(0,0,0),(0,1.5,-20),(0,1.5,-60),(8,0,-40)]): c.empty(f'marker_{i}',p)
        c.box('axis',(0,0,0),(.01,.01,.01),c.material('axis',0xffffff),0)
        c.export('archery-axis',path=c.ROOT/'Tools/Blender/data/archery-axis.usdz',render=False)
        continue
    if item=='range':
        m=archery.range_base()
        if "--base" not in args:
            archery.background(m)
            archery.windsocks(m)
    else: getattr(archery,item)()
    lighting()
    c.join_materials()
    if '--no-render' not in args: preview(item)
    bake(item,2048 if item=='range' else 512 if item=='target' else 256)
    if item=='target': shadow()
    for obj in list(bpy.context.scene.objects):
        if obj.type=='LIGHT': bpy.data.objects.remove(obj,do_unlink=True)
    c.export(f'archery-{item}',path=folder/f'{item}.usdz',render=False)
