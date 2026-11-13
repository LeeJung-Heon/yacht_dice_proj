"""카메라 가까운 지면과 활터 주변에 v2의 형상을 배분한다."""
import math
import random
import bpy
import common as c


def grass_material():
    # 밑동의 그늘과 끝의 노을빛을 작은 공유 색 텍스처에 미리 굽는다.
    image=bpy.data.images.new('grass-shade',width=64,height=64,alpha=False)
    colors=[(0x333E37,0x696C58),(0x3C4339,0x79735F),(0x353F3C,0x656A5E)]
    def rgb(color):
        return [((color>>shift)&255)/255 for shift in (16,8,0)]
    pixels=[]
    for y in range(64):
        t=(y/63)**.8
        for x in range(64):
            low,high=map(rgb,colors[min(2,x*3//64)])
            pixels.extend([a+(b-a)*t for a,b in zip(low,high)]+[1])
    image.pixels=pixels
    path=c.BUILD/'textures'/'archery-grass.png';path.parent.mkdir(parents=True,exist_ok=True)
    image.filepath_raw=str(path);image.file_format='PNG';image.save()
    mat=c.material('cover.grass',0xFFFFFF)
    tex=mat.node_tree.nodes.new('ShaderNodeTexImage');tex.image=image
    mat.node_tree.links.new(tex.outputs['Color'],mat.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
    return mat


def cover():
    rng=random.Random(7132)
    mat=grass_material()
    for group in range(3):
        vertices=[];faces=[];uvs=[]
        for i in range(2800):
            # 중앙은 비우고 흙길 가장자리에서 바깥 잔디로 갈수록 밀도를 높인다.
            while True:
                distance=rng.uniform(1.08,10)
                if rng.random()<min(1,(distance-1)/1.5)**2: break
            x=rng.choice([-1,1])*distance
            z=rng.uniform(-30,2) if i<1800 else rng.uniform(-74,-30)
            h=rng.uniform(.035,.085)
            u=(group+.5+rng.uniform(-.2,.2))/3
            for blade in range(6):
                a=rng.random()*math.tau;w=rng.uniform(.003,.008)
                bx=x+rng.uniform(-.018,.018);bz=z+rng.uniform(-.018,.018)
                dx=math.cos(a)*w;dz=math.sin(a)*w;lean=rng.uniform(.005,.025)
                n=len(vertices)
                vertices.extend([(bx-dx,0,bz-dz),(bx+dx,0,bz+dz),
                                 (bx-math.sin(a)*lean,h*rng.uniform(.65,1),bz+math.cos(a)*lean)])
                faces.append((n,n+1,n+2))
                uvs.extend([(u,.02),(u,.02),(u,rng.uniform(.7,.98))])
        obj=c.mesh(f'cover.grass.{group}',vertices,faces,mat)
        uv=obj.data.uv_layers.new()
        for loop in obj.data.loops: uv.data[loop.index].uv=uvs[loop.vertex_index]
    for group,color in enumerate([0x57524A,0x686055,0x4C4A43]):
        vertices=[];faces=[]
        for i in range(90):
            x=rng.uniform(-5.8,5.8);z=rng.uniform(-72,2);r=rng.uniform(.008,.022)
            n=len(vertices);vertices.extend([(x-r,0,z-r),(x+r,0,z-r),(x,0,z+r),(x,rng.uniform(.005,.018),z)])
            faces.extend([(n,n+1,n+3),(n+1,n+2,n+3),(n+2,n,n+3),(n+2,n+1,n)])
        c.mesh(f'cover.pebble.{group}',vertices,faces,c.material(f'cover.pebble.{group}',color))
    for group,color in enumerate([0x9B8B6D,0x8C7C88]):
        vertices=[];faces=[]
        for i in range(80):
            x=rng.choice([-1,1])*rng.uniform(1.5,9);z=rng.uniform(-74,1)
            for petal in range(5):
                a=petal*math.tau/5;n=len(vertices)
                vertices.extend([(x,.035,z),(x+.015*math.cos(a),.04,z+.015*math.sin(a)),(x+.015*math.cos(a+.8),.03,z+.015*math.sin(a+.8))]);faces.append((n,n+1,n+2))
        c.mesh(f'cover.flower.{group}',vertices,faces,c.material(f'cover.flower.{group}',color))


def soil_detail(m):
    rng=random.Random(330)
    for i in range(95):
        x=rng.uniform(-.6,.6);z=-i*.7
        for side in [-1,1]:
            c.box('footprint',(x+side*.14,.003,z+side*.17),(.1,.002,.25),c.material('cover.footprint',0x4A443B),.001)
    # 월드 크기의 잡음을 사용해 길이만큼 늘어나는 표면 결을 피한다.
    for mat in [m['soil'],m['grass']]:
        nodes=mat.node_tree.nodes;links=mat.node_tree.links;shader=nodes.get('Principled BSDF')
        tex=nodes.new('ShaderNodeTexNoise');tex.inputs['Scale'].default_value=32
        coord=nodes.new('ShaderNodeTexCoord');links.new(coord.outputs['Object'],tex.inputs['Vector'])
        ramp=nodes.new('ShaderNodeValToRGB')
        base=shader.inputs['Base Color'].default_value[:]
        ramp.color_ramp.elements[0].color=tuple(v*.48 for v in base[:3])+(1,)
        ramp.color_ramp.elements[1].color=tuple(min(1,v*1.65) for v in base[:3])+(1,)
        links.new(tex.outputs['Fac'],ramp.inputs[0]);links.new(ramp.outputs[0],shader.inputs['Base Color'])


def neighboring(m):
    for x,z in [(-10,-47),(10,-63),(-10,-82)]:
        c.box('neighbor.wall',(x,1.2,z-.15),(4.1,2.4,.2),m['wood'])
        for dx in [-2.1,2.1]: c.box('neighbor.post',(x+dx,1.3,z-.2),(.12,2.6,.12),m['wood'])
        for radius,depth,key in [(.68,0,'straw'),(.56,.06,'cream'),(.36,.07,'roof'),(.18,.08,'peach')]:
            disc=c.cylinder('neighbor.target',(x,1.5,z+depth),radius,.06,m[key],segments=48,bevel=0)
            disc.rotation_euler.x=math.pi/2
        for dx in [-2.4,2.4]: c.box('neighbor.line',(x+dx,.003,z/2),(.045,.002,-z),m['line'],0)


def pavilion(m):
    x,z=-10.5,-65
    c.ball('pavilion.hill',(x,0,z),(3.5,1.3,5),m['grass'],3)
    c.box('pavilion.deck',(x,1.3,z),(5.2,.2,4.6),m['wood'])
    for dx in [-2.1,2.1]:
        for dz in [-1.8,1.8]:
            c.cylinder('pavilion.column',(x+dx,2.85,z+dz),.11,3,m['wood'],segments=16)
    for dz in [-1.8,1.8]:
        c.rod('pavilion.rail',(x-2.1,2,z+dz),(x+2.1,2,z+dz),.045,m['wood'])
    for side in [-1,1]:
        vertices=[];faces=[]
        for i in range(25):
            u=i/24
            for j in range(17):
                v=j/16
                vertices.append((x+side*u*3,4.9-1.3*u+.8*u**5+.12*abs(v-.5)*2,z+(v-.5)*5.8))
        for i in range(24):
            for j in range(16):
                n=i*17+j;faces.append((n,n+1,n+18,n+17))
        c.mesh('pavilion.curved.roof',vertices,faces,m['roof'])
        for j in range(17):
            c.tube('pavilion.roof.rib',[(x+side*u*3,4.93-1.3*u+.8*u**5,z+(j/16-.5)*5.8) for u in [i/12 for i in range(13)]],.024,m['iron'],6)
    for dx in [-1.5,1.5]:
        c.ball('pavilion.lantern',(x+dx,3.65,z+1),(.18,.3,.18),m['peach'],2)
        light(x+dx,3.5,z+1,280)


def light(x,y,z,power):
    data=bpy.data.lights.new('따뜻한 빛','POINT');data.energy=power;data.color=(1,.48,.19);data.shadow_soft_size=.5
    obj=bpy.data.objects.new(data.name,data);bpy.context.collection.objects.link(obj);obj.location=c.xyz((x,y,z))


def pools():
    for ring in range(5):
        # 조명 굽기 위에 낮은 대비의 넓은 빛 띠를 더해 폰에서도 빛 웅덩이가 읽히게 한다.
        mat=c.material(f'cover.light.{ring}',[0x4D5748,0x625F48,0x79704E,0x958157,0xB59965][ring])
        for x in [-7,7]:
            for z in [-8,-20,-32,-44,-56,-68]:
                r=1.8-ring*.29
                c.mesh('pool',[(x+r*math.cos(i*math.tau/48),.004+ring*.0001,z+r*math.sin(i*math.tau/48)) for i in range(48)],[tuple(range(48))],mat)


def halo():
    image=bpy.data.images.new('moon-glow',width=64,height=64,alpha=True)
    pixels=[]
    for y in range(64):
        for x in range(64):
            r=math.hypot((x-31.5)/31.5,(y-31.5)/31.5)
            pixels.extend((.72,.72,.64,max(0,1-r)**2*.18))
    image.pixels=pixels
    path=c.BUILD/'textures'/'archery-glow.png';path.parent.mkdir(parents=True,exist_ok=True)
    image.filepath_raw=str(path);image.file_format='PNG';image.save()
    mat=c.material('glow',0xFFFFFF);nodes=mat.node_tree.nodes;links=mat.node_tree.links
    tex=nodes.new('ShaderNodeTexImage');tex.image=image;shader=nodes.get('Principled BSDF')
    links.new(tex.outputs['Color'],shader.inputs['Base Color']);links.new(tex.outputs['Alpha'],shader.inputs['Alpha'])
    plane=c.mesh('glow',[(13,21,-141),(23,21,-141),(23,31,-141),(13,31,-141)],[(0,1,2,3)],mat)
    uv=plane.data.uv_layers.new()
    for loop,p in zip(uv.data,[(0,0),(1,0),(1,1),(0,1)]): loop.uv=p
