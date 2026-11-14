"""대표 그림에만 쓰는 가까운 숲 수관을 만든다. 경기 자산에는 내보내지 않는다."""
import math
import random
import bpy
from mathutils import Vector
import common as c


def forest_canopy():
    # 조준용 큰 수관은 숨기고 잎 한 장씩 윤곽을 가진 작은 무리로 채운다.
    for obj in bpy.context.scene.objects:
        if obj.type=='MESH' and any('cover.leaf.' in m.name or m.name=='구운 저녁빛.001' for m in obj.data.materials):
            obj.hide_render=True
    # 지운 소품의 구운 접지 그림자도 대표 그림에서는 새 풀밭으로 덮는다.
    ground=c.material('portrait.ground',0x55723C)
    nodes=ground.node_tree.nodes;links=ground.node_tree.links
    noise=nodes.new('ShaderNodeTexNoise');noise.inputs['Scale'].default_value=1.8
    noise.inputs['Detail'].default_value=3
    ramp=nodes.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].color=(.045,.085,.026,1)
    ramp.color_ramp.elements[1].color=(.16,.23,.08,1)
    links.new(noise.outputs['Fac'],ramp.inputs[0]);links.new(ramp.outputs['Color'],nodes.get('Principled BSDF').inputs['Base Color'])
    for obj in bpy.context.scene.objects:
        if obj.type=='MESH' and obj.name=='static__구운 저녁빛':
            obj.data.materials.clear();obj.data.materials.append(ground)
    rng=random.Random(7301)
    materials=[]
    for index,color in enumerate([0x31572B,0x4D7937,0x7D9F48,0xA7BC63]):
        mat=c.material(f'portrait.leaf.{index}',color)
        nodes=mat.node_tree.nodes;links=mat.node_tree.links
        image=bpy.data.images.new(f'portrait-leaf-{index}',width=64,height=128,alpha=False)
        rgb=mat.diffuse_color[:3];pixels=[]
        for row in range(128):
            v=row/127
            for col in range(64):
                u=col/63;vein=abs(u-.5)<.014 or abs(((v-abs(u-.5)*.55)*9)%1-.5)<.035
                shade=.78+.20*math.sin(v*math.pi)+(.22 if vein else 0)+rng.uniform(-.04,.04)
                pixels.extend([*(channel*shade for channel in rgb),1])
        image.colorspace_settings.name='Non-Color';image.pixels=pixels
        tex=nodes.new('ShaderNodeTexImage');tex.image=image
        shader=nodes.get('Principled BSDF');links.new(tex.outputs['Color'],shader.inputs['Base Color'])
        shader.inputs['Roughness'].default_value=.85
        shader.inputs['Emission Strength'].default_value=.22
        links.new(tex.outputs['Color'],shader.inputs['Emission Color'])
        materials.append(mat)
    wood=c.material('portrait.branch',0x504C32)
    batches=[([],[],[]) for _ in materials]
    for layer,color in enumerate([0x7A9A7D,0x567859]):
        vertices=[];faces=[];z=-125+layer*18
        for i in range(161):
            x=-70+i*.75;h=6+math.sin(x*.8)*1.1+math.sin(x*2.3)*.45
            vertices.extend([(x,-.1,z),(x,h,z)])
            if i:faces.append((2*i-2,2*i,2*i+1,2*i-1))
        c.mesh('portrait.distant.canopy',vertices,faces,c.material(f'portrait.distance.{layer}',color))
    trees=[(-14,-50,6.3),(-7,-53,6.7),(-14,-59,7.4),(-6,-65,7.8),(-11,-72,9)]
    trees += [(x+rng.uniform(-1,1),-82+rng.uniform(-7,4),rng.uniform(7.5,10)) for x in range(-25,7,4)]
    for tree,(x,z,h) in enumerate(trees):
        c.cylinder('portrait.trunk',(x,h*.475,z),.17,h*.95,wood,12,top=.035,bevel=0)
        for branch in range(8):
            angle=branch*2.4+tree;reach=rng.uniform(1.2,3)
            center=Vector((x+math.cos(angle)*reach,h+rng.uniform(-1,1),z+math.sin(angle)*reach))
            c.tube('portrait.branch',[(x,h*.55,z),(x,h*.83,z),tuple(center)],.055,wood,8)
            for leaf in range(330 if tree<5 else 130):
                at=center+Vector((rng.uniform(-1.4,1.4),rng.uniform(-.6,.6),rng.uniform(-1.3,1.3)))
                a=rng.random()*math.tau
                along=Vector((math.cos(a),rng.uniform(-.65,.65),math.sin(a))).normalized()
                side=along.cross(Vector((0,1,0))).normalized()
                length=rng.uniform(.12,.27);width=length*rng.uniform(.32,.52)
                vertices,faces,uvs=batches[rng.choices(range(4),[3,5,4,1])[0]]
                n=len(vertices);vertices.append(tuple(at+Vector((0,.025,0))));uvs.append((.5,.5))
                for j in range(8):
                    a=j*math.tau/8
                    vertices.append(tuple(at+along*(math.cos(a)*length)+side*(math.sin(a)*width)))
                    uvs.append((.5+.5*math.sin(a),.5+.5*math.cos(a)))
                faces.extend((n,n+1+j,n+1+(j+1)%8) for j in range(8))
    for mat,(vertices,faces,uvs) in zip(materials,batches):
        obj=c.mesh('portrait.leaves',vertices,faces,mat);uv=obj.data.uv_layers.new()
        for loop in obj.data.loops:uv.data[loop.index].uv=uvs[loop.vertex_index]
    # 수관의 틈으로 내려오는 빛은 가장자리가 풀린 낮은 불투명도 띠로 둔다.
    image=bpy.data.images.new('portrait-light',width=64,height=128,alpha=True);pixels=[]
    for row in range(128):
        v=row/127
        for col in range(64):
            u=col/63;alpha=math.sin(math.pi*u)**2*math.sin(math.pi*v)**.5*.13
            pixels.extend((.87,.94,.60,alpha))
    image.pixels=pixels
    mat=c.material('portrait.light',0xFFFFFF);nodes=mat.node_tree.nodes;links=mat.node_tree.links
    tex=nodes.new('ShaderNodeTexImage');tex.image=image;shader=nodes.get('Principled BSDF')
    links.new(tex.outputs['Color'],shader.inputs['Base Color']);links.new(tex.outputs['Alpha'],shader.inputs['Alpha'])
    for offset in [0,1.3]:
        obj=c.mesh('portrait.sunshaft',[(-8+offset,9,-54),(-7.7+offset,9,-54),(-12+offset,.2,-57),(-13.5+offset,.2,-57)],[(0,1,2,3)],mat)
        uv=obj.data.uv_layers.new()
        for loop,point in zip(uv.data,[(0,1),(1,1),(1,0),(0,0)]):loop.uv=point
