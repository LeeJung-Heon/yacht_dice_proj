"""과녁 옆 깃대와 무풍·약풍·강풍의 천 자세를 만든다."""
import math
import bpy
import common as c


def build(m):
    x,z=2.65,.32
    c.cylinder('flag.base',(x,.055,z),.17,.11,m['iron'],segments=24,bevel=.012)
    c.cylinder('flag.pole',(x,.99,z),.026,1.86,m['wood'],segments=16,bevel=.004)
    c.ball('flag.finial',(x,1.95,z),(.045,.045,.045),m['iron'],2)
    # 모든 자세가 주름 음영과 씨실 결을 구운 같은 작은 색 텍스처를 쓴다.
    image=bpy.data.images.new('flag-cloth',width=64,height=64,alpha=False)
    pixels=[]
    for v in range(64):
        for u in range(64):
            shade=.86+.10*math.sin(u/63*math.tau*2)+.035*math.cos(v/63*math.pi)+.012*((u+v)%2)
            pixels.extend([value/255*shade for value in (247,159,121)]+[1])
    image.pixels=pixels
    path=c.BUILD/'textures'/'archery-flag.png';path.parent.mkdir(parents=True,exist_ok=True)
    image.filepath_raw=str(path);image.file_format='PNG';image.save()
    mat=c.material('flag.cloth',0xFFFFFF)
    tex=mat.node_tree.nodes.new('ShaderNodeTexImage');tex.image=image
    mat.node_tree.links.new(tex.outputs['Color'],mat.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
    for strength in range(3):
        for frame in range(4):
            phase=frame*math.tau/4
            previous=set(bpy.context.scene.objects)
            vertices=[];faces=[];uvs=[]
            for i in range(13):
                u=i/12
                for j in range(5):
                    v=j/4
                    reach=[.12,.49,.66][strength]
                    sag=[.53,.23,.035][strength]
                    wave=math.sin(u*math.tau*1.4-phase+v*.5)*u*[.012,.055,.075][strength]
                    vertices.append((x+u*reach,1.85-v*.32-u*sag+wave*.2,z+wave))
                    uvs.append((u,v))
            for i in range(12):
                for j in range(4):
                    a=i*5+j;faces.append((a,a+5,a+6,a+1))
            obj=c.mesh('flag.cloth',vertices,faces,mat)
            uv=obj.data.uv_layers.new()
            for loop in obj.data.loops: uv.data[loop.index].uv=uvs[loop.vertex_index]
            c.group_new(f'flag_pose_{strength*4+frame}',(x,1.85,z),previous)
