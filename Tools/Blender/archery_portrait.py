"""대표 그림 전용 숲과 눈 호숫가를 만든다. 경기 자산에는 내보내지 않는다."""
import math
import random
import bpy
from mathutils import Vector
import common as c
import archery_nature as nature


def forest_canopy():
    # 조준용 큰 수관은 숨기고 잎 한 장씩 윤곽을 가진 작은 무리로 채운다.
    for obj in bpy.context.scene.objects:
        if obj.type=='MESH' and any('cover.leaf.' in m.name or m.name=='구운 저녁빛.001' for m in obj.data.materials):
            obj.hide_render=True
    # 지운 소품의 구운 접지 그림자도 대표 그림에서는 새 풀밭으로 덮는다.
    ground=c.material('portrait.ground',0x55723C)
    nodes=ground.node_tree.nodes;links=ground.node_tree.links
    coord=nodes.new('ShaderNodeNewGeometry')
    noise=nodes.new('ShaderNodeTexNoise');noise.inputs['Scale'].default_value=1.8
    links.new(coord.outputs['Position'],noise.inputs['Vector'])
    noise.inputs['Detail'].default_value=3
    ramp=nodes.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].color=(.045,.085,.026,1)
    ramp.color_ramp.elements[1].color=(.16,.23,.08,1)
    links.new(noise.outputs['Fac'],ramp.inputs[0]);links.new(ramp.outputs['Color'],nodes.get('Principled BSDF').inputs['Base Color'])
    for obj in bpy.context.scene.objects:
        if obj.type=='MESH' and obj.name=='static__구운 저녁빛':
            obj.data.materials.clear();obj.data.materials.append(ground)
    forest_floor()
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
    trees=[(-14.8,-49,7.8),(-6.2,-53,9.2),(-16,-61,5.6),(-5,-68,7.4),(-10,-77,6.2)]
    trees += [(x+rng.uniform(-2,2),-86+rng.uniform(-10,8),rng.uniform(5,10)) for x in [-24,-18,-15,-7,1,5]]
    for tree,(x,z,h) in enumerate(trees):
        lean=Vector((rng.uniform(-1,1),0,rng.uniform(-.8,.8)))
        top=Vector((x,h*.91,z))+lean
        trunk=c.cylinder('portrait.trunk',tuple((Vector((x,0,z))+top)/2),h*.025,h*.91,wood,12,top=.035,bevel=0)
        trunk.rotation_euler=c.xyz(top-Vector((x,0,z))).to_track_quat('Z','Y').to_euler()
        for branch in range(11):
            angle=branch*2.4+tree;reach=rng.uniform(1.1,3.2)
            center=Vector((x+math.cos(angle)*reach,h*rng.uniform(.65,1.08),z+math.sin(angle)*reach))+lean
            c.tube('portrait.branch',[(x+lean.x*.5,h*.43,z+lean.z*.5),(x+lean.x*.8,h*.67,z+lean.z*.8),tuple(center)],.055,wood,8)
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


def forest_floor():
    # 경기 장면의 고사리·낙엽·길이가 다른 풀을 대표 카메라 앞에도 배치한다.
    m={key:c.material('portrait.'+key,color) for key,color in [('wood',0x68533C),('pine',0x477337),('rock',0x65715A)]}
    nature.ground_clusters('forest',m)
    rng=random.Random(731)
    # 가까운 풀밭은 짧은 잎을 촘촘히 두고 가장자리에서는 길이를 섞는다.
    for group,color in enumerate([0x4E703A,0x6C873F,0x82964D]):
        vertices=[];faces=[]
        for i in range(1600):
            x=rng.uniform(-18,-3);z=rng.uniform(-75,-43)
            quiet=abs(x+10.5)<1.5 and z>-50
            h=rng.uniform(.025,.07) if quiet else rng.uniform(.05,.22)
            for blade in range(3):
                a=rng.random()*math.tau;dx=math.cos(a);dz=math.sin(a);w=rng.uniform(.012,.028)
                n=len(vertices)
                vertices += [(x-dx*w,.005,z-dz*w),(x+dx*w,.005,z+dz*w),(x+dx*w*.4+.03,h*.65,z+dz*w*.4),(x+.06,h,z+.02)]
                faces.extend([(n,n+1,n+2),(n,n+2,n+3)])
        c.mesh('portrait.short.grass',vertices,faces,c.material(f'portrait.grass.{group}',color))
    for x,z,h in [(-23,-80,8),(-17,-89,10),(-4,-84,9),(3,-78,11),(-10,-96,12)]:
        nature.pine(x,z,h,m,seed=int(-z))
    for x,z,r in [(-14,-48,.7),(-7,-51,.8),(-15,-57,1.1),(-5,-62,.65)]:
        c.ball('portrait.moss.rock',(x,r*.35,z),(r,r*.55,r*.8),m['rock'],2)
        c.ball('portrait.moss.cap',(x,r*.65,z),(r*.8,r*.18,r*.7),m['pine'],2)
    for x,z in [(-14.5,-51),(-7,-54),(-15,-67),(-5,-70),(-19,-77)]:
        for i in range(7):
            obj=c.ball('portrait.shrub',(x+rng.uniform(-.8,.8),rng.uniform(.25,.65),z+rng.uniform(-.6,.6)),(.55,.42,.5),nature.leaf_material(i%3),2)
            uv=obj.data.uv_layers.new()
            for loop in obj.data.loops:
                point=obj.data.vertices[loop.vertex_index].co
                uv.data[loop.index].uv=(point.x+.5,point.z+.5)


def snow_shore():
    # 호숫가 전경과 오두막은 대표 그림에만 더한다. 경기용 사로는 그대로 둔다.
    white=c.material('portrait.snow',0xDFE9F0)
    nodes=white.node_tree.nodes;links=white.node_tree.links
    coord=nodes.new('ShaderNodeNewGeometry');noise=nodes.new('ShaderNodeTexNoise')
    noise.inputs['Scale'].default_value=2.5;noise.inputs['Detail'].default_value=2
    links.new(coord.outputs['Position'],noise.inputs['Vector'])
    bump=nodes.new('ShaderNodeBump');bump.inputs['Strength'].default_value=.22;bump.inputs['Distance'].default_value=.08
    links.new(noise.outputs['Fac'],bump.inputs['Height']);links.new(bump.outputs[0],nodes.get('Principled BSDF').inputs['Normal'])
    # 왼쪽 물가가 오두막까지 이어지고 가운데 앞쪽에는 낮은 눈밭을 둔다.
    shore=[(-10,.13,-20),(40,.13,-20),(40,.13,-42),(22,.13,-43),(16,.13,-45),(12,.13,-49),(10,.13,-59),(10,.13,-72),(-10,.13,-72)]
    c.mesh('portrait.snow.shore',shore,[tuple(range(len(shore)))],white)
    rng=random.Random(319)
    dry=c.material('portrait.dry.grass',0x8A806A);track=c.material('portrait.footprint',0xA2BACB)
    for x,z,r in [(11.6,-36,.8),(16.2,-36,.7),(10.5,-42,1.1),(18,-40,.9),(8,-56,.9),(6,-64,1.4)]:
        c.ball('portrait.snow.drift',(x,.12,z),(r,r*.23,r*1.4),white,3)
        for blade in range(11):
            bx=x+rng.uniform(-r,r);bz=z+rng.uniform(-r,r);h=rng.uniform(.2,.6)
            c.tube('portrait.dry.stem',[(bx,.12,bz),(bx+.06,h*.6,bz),(bx+.12,h,bz+.08)],.012,dry,4)
    for i in range(30):
        z=-35-i*.86;x=12.1-i*.135+math.sin(i*.14)*.2+(i%2)*.22
        c.ball('portrait.footprint',(x,.145,z),(.11,.012,.22),track,2)
    # 기존 오두막 조형과 동일한 통나무·창·지붕·굴뚝을 물가 쪽에 둔다.
    before=set(bpy.context.scene.objects)
    wood=c.material('portrait.cabin.wood',0x665044);cream=c.material('portrait.cabin.frame',0xD5C5A3)
    for i in range(14):
        y=.15+i*.25
        for z in [-40,-44]:c.rod('portrait.cabin.log',(-12.8,y,z),(-7.2,y,z),.14,wood,10)
        for x in [-12.7,-7.3]:c.rod('portrait.cabin.log',(x,y,-39.8),(x,y,-44.2),.14,wood,10)
    c.mesh('portrait.cabin.roof',[(-13.3,3.5,-39),(-10,5.2,-39),(-6.7,3.5,-39),(-13.3,3.5,-45),(-10,5.2,-45),(-6.7,3.5,-45)],[(0,1,4,3),(1,2,5,4)],white)
    c.mesh('portrait.cabin.gable',[(-12.8,3.5,-39.95),(-7.2,3.5,-39.95),(-10,5.0,-39.95)],[(0,1,2)],wood)
    c.box('portrait.cabin.door',(-10,.95,-39.82),(1.05,1.9,.08),wood)
    warm=c.material('portrait.window',0xFFD89B)
    shader=warm.node_tree.nodes.get('Principled BSDF');shader.inputs['Emission Color'].default_value=warm.diffuse_color;shader.inputs['Emission Strength'].default_value=.6
    for x in [-11.8,-8.2]:
        c.box('portrait.window.frame',(x,2,-39.8),(1,.95,.1),cream,.02)
        c.box('portrait.window.light',(x,2,-39.73),(.8,.75,.03),warm,0)
        c.box('portrait.window.cross',(x,2,-39.7),(.05,.8,.02),wood,0)
        c.box('portrait.window.cross',(x,2,-39.7),(.85,.05,.02),wood,0)
    c.box('portrait.chimney',(-8.7,4.9,-42),(.65,1.7,.65),c.material('portrait.chimney',0x687983))
    nature.chimney_smoke()
    for key,mat in c.MATERIALS.items():
        if key.startswith('glow.smoke'):
            shader=mat.node_tree.nodes.get('Principled BSDF')
            shader.inputs['Emission Color'].default_value=(.12,.17,.22,1)
            shader.inputs['Emission Strength'].default_value=.7
            if key.startswith('glow.smoke.haze'):shader.inputs['Alpha'].default_value*=.5
    for obj in set(bpy.context.scene.objects)-before:
        if 'smoke' in obj.name:obj.visible_shadow=False
    for obj in set(bpy.context.scene.objects)-before:obj.location+=c.xyz((17.8,.14,-23))
