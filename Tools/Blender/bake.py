"""직접 만든 표면 결과 접촉 AO를 하나의 UV 아틀라스에 굽는다."""
from array import array
import math
import bpy
import common as c


def grain(mat, scale=35, strength=0.12, wood=False):
    nodes=mat.node_tree.nodes; links=mat.node_tree.links
    shader=nodes.get('Principled BSDF')
    tex=nodes.new('ShaderNodeTexNoise'); tex.inputs['Scale'].default_value=scale
    tex.inputs['Detail'].default_value=2
    coord=nodes.new('ShaderNodeTexCoord')
    if wood:
        mapping=nodes.new('ShaderNodeVectorMath'); mapping.operation='MULTIPLY'
        mapping.inputs[1].default_value=(1,16,4)
        links.new(coord.outputs['Generated'],mapping.inputs[0]); links.new(mapping.outputs[0],tex.inputs['Vector'])
    else: links.new(coord.outputs['Generated'],tex.inputs['Vector'])
    bump=nodes.new('ShaderNodeBump'); bump.inputs['Strength'].default_value=strength; bump.inputs['Distance'].default_value=0.035
    links.new(tex.outputs['Fac'],bump.inputs['Height']); links.new(bump.outputs['Normal'],shader.inputs['Normal'])
    mix=nodes.new('ShaderNodeMixRGB'); mix.blend_type='MULTIPLY'; mix.inputs[0].default_value=0.16
    mix.inputs[1].default_value=shader.inputs['Base Color'].default_value
    links.new(tex.outputs['Fac'],mix.inputs[2]); links.new(mix.outputs[0],shader.inputs['Base Color'])


def bake(name):
    scene=bpy.context.scene
    objects=[o for o in scene.objects if o.type=='MESH']
    if not objects: return
    bpy.ops.object.select_all(action='DESELECT')
    for obj in objects: obj.select_set(True)
    bpy.context.view_layer.objects.active=objects[0]
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(70),island_margin=0.006)
    bpy.ops.object.mode_set(mode='OBJECT')
    scene.render.engine='CYCLES'; scene.cycles.samples=12
    scene.render.bake.use_clear=True; scene.render.bake.margin=4
    materials=list({m for obj in objects for m in obj.data.materials})
    active={}
    for mat in materials:
        node=mat.node_tree.nodes.new('ShaderNodeTexImage'); active[mat]=node
        mat.node_tree.nodes.active=node
    images={}
    for kind,size in [('color',1024),('ao',1024),('normal',1024),('roughness',512)]:
        image=bpy.data.images.new(f'{name}-{kind}',width=size,height=size,alpha=False,float_buffer=False)
        if kind!='color': image.colorspace_settings.name='Non-Color'
        for node in active.values(): node.image=image
        if kind=='color':
            scene.render.bake.use_pass_direct=False; scene.render.bake.use_pass_indirect=False; scene.render.bake.use_pass_color=True
            # 금속의 반사 비율이 바탕색을 검게 만들지 않도록 색만 따로 굽는다.
            metals={mat:mat.node_tree.nodes.get('Principled BSDF').inputs['Metallic'].default_value for mat in materials}
            try:
                for mat in materials: mat.node_tree.nodes.get('Principled BSDF').inputs['Metallic'].default_value=0
                bpy.ops.object.bake(type='DIFFUSE')
            finally:
                for mat,value in metals.items(): mat.node_tree.nodes.get('Principled BSDF').inputs['Metallic'].default_value=value
        elif kind=='ao':
            # 움직임의 현재 위치가 판에 영구적인 그림자로 구워지지 않게 따로 굽는다.
            groups=[[o for o in objects if o.parent is None],[o for o in objects if o.parent is not None]]
            for index,group in enumerate(g for g in groups if g):
                for obj in objects:
                    obj.hide_render=obj not in group; obj.select_set(obj in group)
                bpy.context.view_layer.objects.active=group[0]
                scene.render.bake.use_clear=index==0
                bpy.ops.object.bake(type='AO')
            for obj in objects: obj.hide_render=False; obj.select_set(True)
            bpy.context.view_layer.objects.active=objects[0]
            scene.render.bake.use_clear=True
        else: bpy.ops.object.bake(type={'normal':'NORMAL','roughness':'ROUGHNESS'}[kind])
        images[kind]=image
    color=array('f',[0.0])*(1024*1024*4); ao=array('f',[0.0])*len(color)
    images['color'].pixels.foreach_get(color); images['ao'].pixels.foreach_get(ao)
    for i in range(0,len(color),4):
        shade=0.58+0.42*max(0,min(1,ao[i]))
        for j in range(3): color[i+j]*=shade
        color[i+3]=1
    images['color'].pixels.foreach_set(color); images['color'].update()
    directory=c.BUILD/'textures'/name; directory.mkdir(parents=True,exist_ok=True)
    for kind in ['color','normal','roughness']:
        image=images[kind]; image.filepath_raw=str(directory/f'{name}-{kind}.png'); image.file_format='PNG'; image.save()
    for mat in materials:
        nodes=mat.node_tree.nodes; links=mat.node_tree.links; shader=nodes.get('Principled BSDF')
        for input_name in ['Base Color','Normal','Roughness']:
            for link in list(shader.inputs[input_name].links): links.remove(link)
        for kind,input_name in [('color','Base Color'),('roughness','Roughness'),('normal','Normal')]:
            tex=nodes.new('ShaderNodeTexImage'); tex.image=images[kind]
            if kind=='normal':
                normal=nodes.new('ShaderNodeNormalMap'); links.new(tex.outputs['Color'],normal.inputs['Color']); links.new(normal.outputs['Normal'],shader.inputs[input_name])
            else: links.new(tex.outputs['Color'],shader.inputs[input_name])
        nodes.remove(active[mat])
    bpy.data.images.remove(images['ao'])
