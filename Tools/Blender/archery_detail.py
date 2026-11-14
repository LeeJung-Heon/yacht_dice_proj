"""카메라 가까운 지면과 활터 주변에 v2의 형상을 배분한다."""
import math
import random
import struct
import zlib
import bpy
import common as c


def soil_surface(obj, color=(88,76,65), venue="dusk"):
    # 숲·눈은 길 전체에 그림자를 굽고, 나머지는 4m마다 작은 흙 결을 반복한다.
    rng=random.Random(330)
    layers=[(rng.randint(1,4),rng.choice([-1,1])*rng.randint(1,4),rng.random()*math.tau,.035) for _ in range(8)]
    layers += [(rng.randint(9,24),rng.choice([-1,1])*rng.randint(9,24),rng.random()*math.tau,.006) for _ in range(8)]
    size=1024 if venue in ['forest','snow'] else 512
    image=bpy.data.images.new('soil-grain',width=size,height=size,alpha=False)
    pixels=[];palette={};indices=bytearray()
    for y in range(size):
        for x in range(size):
            shade=1+sum(math.sin((a*x+b*y)*math.tau/512+phase)*weight for a,b,phase,weight in layers)
            shade+=rng.gauss(0,.022)
            if venue in ['forest','snow']:
                world_x=x/(size-1)*4-2;distance=y/(size-1)*77-2
                offset=world_x*(.65 if venue=='forest' else 1.8)
                band=min(abs(distance-(z+offset)) for z in [6,14,24,39,56,74])
                shade*=1-(.37 if venue=='forest' else .25)*max(0,1-band/1.3)
                if venue=='forest': shade*=1-.13*max(0,math.sin(world_x*11+distance*3)*math.sin(distance*9))
            if venue in ['forest','snow']: shade=round(shade*128)/128
            pixels.extend([value/255*shade for value in color]+[1])
            if venue in ['forest','snow']:
                rgb=tuple(max(0,min(255,round(value*shade))) for value in color)
                if rgb not in palette:palette[rgb]=len(palette)
                indices.append(palette[rgb])
    image.pixels=pixels
    path=c.BUILD/'textures'/('archery-soil.png' if venue == 'dusk' else f'archery-soil-{venue}.png');path.parent.mkdir(parents=True,exist_ok=True)
    image.filepath_raw=str(path);image.file_format='PNG';image.save()
    if venue in ['forest','snow']:
        # 같은 108개 안팎의 색을 팔레트 PNG에 담아 해상도 손실 없이 용량을 줄인다.
        def chunk(kind,data):
            return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data))
        rows=b''.join(b'\0'+indices[row*size:(row+1)*size] for row in reversed(range(size)))
        encoded=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',size,size,8,3,0,0,0))
        encoded+=chunk(b'PLTE',bytes(v for rgb in palette for v in rgb))+chunk(b'IDAT',zlib.compress(rows,9))+chunk(b'IEND',b'')
        path.write_bytes(encoded)
        bpy.data.images.remove(image);image=bpy.data.images.load(str(path))
    mat=c.material('cover.soil',0xFFFFFF)
    tex=mat.node_tree.nodes.new('ShaderNodeTexImage');tex.image=image;tex.extension='REPEAT'
    mat.node_tree.links.new(tex.outputs['Color'],mat.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
    obj.data.materials.clear();obj.data.materials.append(mat)
    uv=obj.data.uv_layers.new()
    for loop in obj.data.loops:
        point=obj.data.vertices[loop.vertex_index].co
        uv.data[loop.index].uv=((point.x+2)/4,(point.y+2)/77) if venue in ['forest','snow'] else (point.x/4,-point.y/4)


def grass_material(venue="dusk"):
    # 밑동의 그늘과 끝의 노을빛을 작은 공유 색 텍스처에 미리 굽는다.
    image=bpy.data.images.new('grass-shade',width=64,height=64,alpha=False)
    colors=[(0x3D493F,0x8C9176),(0x485044,0x99927C),(0x3B4B45,0x83917F)]
    if venue == "forest": colors=[(0x385B28,0x96B34A),(0x456B2D,0xB0BF62),(0x305B35,0x88B657)]
    if venue == "coast": colors=[(0x596845,0xB7B477),(0x6A754B,0xCBC28B),(0x596F51,0xA8B37B)]
    def rgb(color):
        return [((color>>shift)&255)/255 for shift in (16,8,0)]
    pixels=[]
    for y in range(64):
        t=(y/63)**.8
        for x in range(64):
            low,high=map(rgb,colors[min(2,x*3//64)])
            pixels.extend([a+(b-a)*t for a,b in zip(low,high)]+[1])
    image.pixels=pixels
    path=c.BUILD/'textures'/('archery-grass.png' if venue == 'dusk' else f'archery-grass-{venue}.png');path.parent.mkdir(parents=True,exist_ok=True)
    image.filepath_raw=str(path);image.file_format='PNG';image.save()
    mat=c.material('cover.grass',0xFFFFFF)
    tex=mat.node_tree.nodes.new('ShaderNodeTexImage');tex.image=image
    mat.node_tree.links.new(tex.outputs['Color'],mat.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
    return mat


def cover(venue="dusk"):
    rng=random.Random(7132)
    mat=grass_material(venue)
    for group in range(3):
        vertices=[];faces=[];uvs=[]
        for i in range(3600):
            # 가까운 흙길 경계의 풀 띠와 흰 선 밖 잔디에 잎을 집중한다.
            z=rng.uniform(-30,2) if i<2880 else rng.uniform(-74,-30)
            edge=1.15+(2-z)*.55/77
            band=rng.random()
            distance=(edge+rng.uniform(-.04,.26) if band<.55 else
                      rng.uniform(2.65,6.5) if band<.92 else rng.uniform(6.5,10))
            x=rng.choice([-1,1])*distance
            if venue=='coast' and x>__import__('archery_nature').coast_edge(z)-.2:x=-x
            h=rng.uniform(.055,.085)
            u=(group+.5+rng.uniform(-.2,.2))/3
            for blade in range(3 if venue=='forest' else 4):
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
    # 같은 크기의 네모 대신 크기와 간격이 다른 둥근 자갈을 작은 무리로 둔다.
    clusters=[(rng.uniform(-5.8,5.8),rng.uniform(-72,2)) for _ in range(90)]
    for group,color in enumerate([0x625B50,0x827767,0x514E46]):
        vertices=[];faces=[]
        for i in range(135):
            cx,cz=rng.choice(clusters)
            x=cx+rng.gauss(0,.14);z=cz+rng.gauss(0,.22)
            r=rng.uniform(.012,.038);h=r*rng.uniform(.4,.8)
            angle=rng.random()*math.tau;stretch=rng.uniform(.65,1.3)
            n=len(vertices)
            vertices.append((x,h,z))
            for level,y in [(.72,h*.68),(1,0)]:
                for j in range(8):
                    a=j*math.tau/8;rad=r*level*rng.uniform(.86,1.12)
                    dx=rad*math.cos(a);dz=rad*math.sin(a)*stretch
                    vertices.append((x+dx*math.cos(angle)-dz*math.sin(angle),y,
                                     z+dx*math.sin(angle)+dz*math.cos(angle)))
            vertices.append((x,-.003,z))
            for j in range(8):
                k=(j+1)%8
                faces.extend([(n,n+1+j,n+1+k),(n+1+j,n+9+j,n+9+k,n+1+k),
                              (n+17,n+9+k,n+9+j)])
        c.mesh(f'cover.pebble.{group}',vertices,faces,c.material(f'cover.pebble.{group}',color))
    for group,color in enumerate([0x9B8B6D,0x8C7C88]):
        vertices=[];faces=[]
        for i in range(80):
            x=rng.choice([-1,1])*rng.uniform(1.5,9);z=rng.uniform(-74,1)
            if venue=='coast' and x>__import__('archery_nature').coast_edge(z)-.2:x=-x
            for petal in range(5):
                a=petal*math.tau/5;n=len(vertices)
                vertices.extend([(x,.035,z),(x+.015*math.cos(a),.04,z+.015*math.sin(a)),(x+.015*math.cos(a+.8),.03,z+.015*math.sin(a+.8))]);faces.append((n,n+1,n+2))
        c.mesh(f'cover.flower.{group}',vertices,faces,c.material(f'cover.flower.{group}',color))


def grass_detail(m):
    # 잔디 조형의 표면 결을 월드 크기로 유지한다.
    mat=m['grass']
    nodes=mat.node_tree.nodes;links=mat.node_tree.links;shader=nodes.get('Principled BSDF')
    tex=nodes.new('ShaderNodeTexNoise');tex.inputs['Scale'].default_value=.8
    coord=nodes.new('ShaderNodeTexCoord');links.new(coord.outputs['Object'],tex.inputs['Vector'])
    ramp=nodes.new('ShaderNodeValToRGB')
    base=shader.inputs['Base Color'].default_value[:]
    ramp.color_ramp.elements[0].color=tuple(v*.72 for v in base[:3])+(1,)
    ramp.color_ramp.elements[1].color=tuple(min(1,v*1.28) for v in base[:3])+(1,)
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
