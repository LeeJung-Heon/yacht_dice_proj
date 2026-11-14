"""공통 사로 바깥에 계절별 풍경을 만들고 하늘을 텍스처로 굽는다."""
import bpy
import common as c

def sky(venue):
    scene=bpy.context.scene
    scene.view_settings.view_transform='Standard'
    scene.view_settings.look='None'
    scene.view_settings.exposure=0;scene.view_settings.gamma=1
    palettes={
        'dusk':[(0,0xCFAD85),(.15,0xB37D79),(.36,0x6C576E),(.65,0x27334E),(1,0x142139)],
        'forest':[(0,0xD6E8C3),(.22,0x9ED3E5),(.6,0x469CD1),(1,0x2564A6)],
        'snow':[(0,0xF6CC91),(.25,0xE8C4CD),(.6,0xAABDD9),(1,0x6C91BD)],
        'coast':[(0,0xF2D1A1),(.22,0xABD9DB),(.65,0x4A9FCC),(1,0x286DAB)]}
    mat=c.material('sky',0xFFFFFF);nodes=mat.node_tree.nodes;links=mat.node_tree.links
    coord=nodes.new('ShaderNodeTexCoord');split=nodes.new('ShaderNodeSeparateXYZ')
    links.new(coord.outputs['UV'],split.inputs[0])
    ramp=nodes.new('ShaderNodeValToRGB')
    for element in list(ramp.color_ramp.elements)[1:]: ramp.color_ramp.elements.remove(element)
    for i,(position,color) in enumerate(palettes[venue]):
        element=ramp.color_ramp.elements[0] if i==0 else ramp.color_ramp.elements.new(position)
        element.position=position;element.color=c.material('sky.color.'+str(color),color).diffuse_color
    links.new(split.outputs['Y'],ramp.inputs[0])
    color=ramp.outputs['Color']
    if venue!='dusk':
        mapping=nodes.new('ShaderNodeVectorMath');mapping.operation='MULTIPLY'
        mapping.inputs[1].default_value=(3,9 if venue=='snow' else 2,1)
        links.new(coord.outputs['UV'],mapping.inputs[0])
        noise=nodes.new('ShaderNodeTexNoise');noise.inputs['Scale'].default_value=3;noise.inputs['Detail'].default_value=4
        links.new(mapping.outputs[0],noise.inputs['Vector'])
        cloud=nodes.new('ShaderNodeValToRGB');cloud.color_ramp.elements[0].position=.51;cloud.color_ramp.elements[1].position=.63
        links.new(noise.outputs['Fac'],cloud.inputs[0])
        mix=nodes.new('ShaderNodeMixRGB');mix.inputs[2].default_value=(.92,.94,.96,1)
        fade=nodes.new('ShaderNodeValToRGB')
        fade.color_ramp.elements[0].position=.7;fade.color_ramp.elements[0].color=(1,1,1,1)
        fade.color_ramp.elements[1].position=.95;fade.color_ramp.elements[1].color=(0,0,0,1)
        links.new(split.outputs['Y'],fade.inputs[0])
        amount=nodes.new('ShaderNodeMath');amount.operation='MULTIPLY'
        links.new(fade.outputs['Color'],amount.inputs[0]);links.new(cloud.outputs['Color'],amount.inputs[1])
        links.new(amount.outputs[0],mix.inputs[0]);links.new(color,mix.inputs[1]);color=mix.outputs[0]
    emit=nodes.new('ShaderNodeEmission');links.new(color,emit.inputs[0]);links.new(emit.outputs[0],nodes.get('Material Output').inputs['Surface'])
    plane=c.mesh('sky.bake',[(-1,0,0),(1,0,0),(1,2,0),(-1,2,0)],[(0,1,2,3)],mat)
    uv=plane.data.uv_layers.new()
    for loop,point in zip(uv.data,[(0,0),(1,0),(1,1),(0,1)]): loop.uv=point
    image=bpy.data.images.new('sky-'+venue,width=256,height=256,alpha=False)
    tex=nodes.new('ShaderNodeTexImage');tex.image=image;nodes.active=tex
    scene.render.engine='CYCLES';scene.cycles.samples=8
    bpy.ops.object.select_all(action='DESELECT');plane.select_set(True);bpy.context.view_layer.objects.active=plane
    bpy.ops.object.bake(type='EMIT')
    path=c.BUILD/'textures'/f'archery-sky-{venue}.png';path.parent.mkdir(parents=True,exist_ok=True)
    image.filepath_raw=str(path);image.file_format='PNG';image.save()
    bpy.data.objects.remove(plane,do_unlink=True)
    shader=nodes.get('Principled BSDF');links.new(tex.outputs['Color'],shader.inputs['Base Color'])
    links.new(tex.outputs['Color'],shader.inputs['Emission Color']);shader.inputs['Emission Strength'].default_value=1
    links.new(shader.outputs[0],nodes.get('Material Output').inputs['Surface'])
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32,ring_count=16,radius=200,location=c.xyz((0,0,-360)))
    obj=bpy.context.object;obj.name='sky';c.finish(obj,mat,smooth=True)
    for loop in obj.data.loops:
        p=obj.data.vertices[loop.vertex_index].co
        obj.data.uv_layers.active.data[loop.index].uv=(max(0,min(1,(p.x+100)/200)),max(0,min(1,p.z/90)))
    obj.visible_shadow=False;obj.visible_diffuse=False;obj.visible_glossy=False


def landscape(venue,m):
    import archery_nature as nature
    {'forest':nature.forest,'snow':nature.snow,'coast':nature.coast}[venue](m)
