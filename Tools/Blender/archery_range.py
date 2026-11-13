"""앱의 미터 좌표로 활쏘기 요소를 만든다."""
import math
import random
import archery_detail as detail
import bpy
import common as c
from bake import grain
from archery import palette, geometry


def range_base(venue="dusk"):
    m=palette()
    if venue != 'dusk':
        colors = {'forest': (0x678644,0xA3B475), 'snow': (0xDFEAF0,0xD1E1EA), 'coast': (0x8D9E63,0xD4C39B)}[venue]
        m['grass']=c.material('venue.ground',colors[0])
        m['soil']=c.material('venue.path',colors[1])
    ground=m['grass'].copy(); ground.name='ground.grass'
    grain(ground,550,.3)
    right = 11 if venue == 'coast' else 40
    far = -78 if venue == 'coast' else -105
    c.mesh('ground',[(-40,0,10),(right,0,10),(right,0,far),(-40,0,far)],[(0,1,2,3)],ground)
    path=c.mesh('path',[(-1.15,.001,2),(1.15,.001,2),(1.7,.001,-75),(-1.7,.001,-75)],[(0,1,2,3)],m['soil'])
    for x in [-2.5,2.5]:
        for i in range(140):
            if i%13==0: continue
            c.box('lane.line',(x+(i%3-1)*.008,.002,2-i*.55),(.035+(i%4)*.005,.002,.48),m['line'],0)
    for d in geometry()["distances"]:
        c.box('distance.line',(0,.003,-d),(5,.002,.06),m['line'],0)
        previous=set(bpy.context.scene.objects)
        bpy.ops.object.text_add(location=c.xyz((0,.004,-d+3)))
        text=bpy.context.object;text.data.body=f'{int(d)}';text.data.align_x='CENTER';text.data.size=1.25
        text.data.materials.append(m['line']);bpy.ops.object.convert(target='MESH')
        c.group_new(f'distance.{int(d)}',(0,0,-d),previous)
    for i in range(11): c.box('shooting.deck',(-2.5+i*.5,.016,1.25),(.48,.028,1.4),m['wood'],.006)
    grain(m['grass'],350,.3)
    grain(m['wood'],35,.12,True)
    detail.grass_detail(m)
    detail.soil_surface(path, {"dusk":(88,76,65),"forest":(116,111,73),"snow":(191,210,224),"coast":(178,163,126)}[venue], venue)
    if venue != "snow": detail.cover(venue)
    return m


def background(m):
    rng=random.Random(713)
    for layer,(z,color) in enumerate([(-145,0x62788D),(-120,0x506B80),(-95,0x3C5769)]):
        mat=c.material(f'mountain.{layer}',color)
        for x in range(-100,101,15): c.ball('mountain',(x,0,z),(18,rng.uniform(6,14),12),mat,2)
    for side in [-1,1]:
        for i in range(15):
            if side<0 and i>=11: continue
            previous=set(bpy.context.scene.objects)
            x=side*rng.uniform(7.8,17); z=-8-i*5; h=rng.uniform(3,6)
            if side<0 and i==10: x=-17
            c.cylinder('trunk',(x,h/2,z),.14,h,m['wood'],segments=8)
            for level in range(3):
                c.cylinder('pine',(x,h*.5+level*h*.18,z),h*(.3-level*.055),h*.55,m['pine'],segments=9,top=0,bevel=0)
            if i==10: c.group_new(f'tree.{0 if side<0 else 1}',(x,0,z),previous)
            c.ball('rock',(x+side*1.5,.3,z+1),(1,.65,.7),m['rock'],1)
        for i in range(90):
            x=side*rng.uniform(6.7,20); z=rng.uniform(-75,1)
            c.cylinder('tuft',(x,.12,z),.12,.24,m['grass'],segments=5,top=0,bevel=0)
    for x in [-7,7]:
        for z in [-8,-20,-32,-44,-56,-68]:
            c.box('lantern.post',(x,.55,z),(.12,1.1,.12),m['wood'])
            c.box('lantern',(x,1.18,z),(.32,.3,.32),m['peach'])
            c.cylinder('lantern.cap',(x,1.4,z),.29,.14,m['roof'],segments=4,top=.03)
            data=bpy.data.lights.new('따뜻한 등불','POINT'); data.energy=420; data.color=(1,.44,.2); data.shadow_soft_size=.6
            light=bpy.data.objects.new(data.name,data); bpy.context.collection.objects.link(light); light.location=c.xyz((x,1.3,z))
    detail.pavilion(m)
    detail.neighboring(m)
    detail.pools()
    detail.halo()
    moon=c.material('moon',0xE4E0CA)
    shader=moon.node_tree.nodes.get('Principled BSDF'); shader.inputs['Emission Color'].default_value=shader.inputs['Base Color'].default_value; shader.inputs['Emission Strength'].default_value=1
    c.ball('moon',(18,26,-140),(2.3,2.3,.6),moon,4)
    # 하늘 돔의 가까운 면보다 앞에 별을 두어 불투명 하늘에 가리지 않게 한다.
    for i in range(140):
        x=rng.uniform(-95,95);y=rng.uniform(20,80);r=rng.uniform(.08,.17)
        c.mesh('star',[(x-r,y,-150),(x,y+r,-150),(x+r,y,-150),(x,y-r,-150)],[(0,1,2,3)],moon)


def windsocks(m):
    for i,(x,d) in enumerate((x,d) for d in geometry()["distances"] for x in [-7.8,7.8]):
        p=(x,3,-d)
        c.cylinder('windsock.pole',(x,1.5,-d),.045,3,m['iron'],segments=10)
        previous=set(bpy.context.scene.objects)
        for j in range(5):
            points=[(x+j*.22,3,-d),(x+(j+1)*.22,3,-d)]
            c.tube('sock',points,.16-j*.022,m['peach' if j%2==0 else 'cream'],sides=10)
        c.group_new(f'windsock.{i}',p,previous)


def sky():
    mat=c.material('sky',0x142139)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32,ring_count=16,radius=200,location=c.xyz((0,0,-360)))
    obj=bpy.context.object; obj.name='sky'; obj.data.name='sky'
    c.finish(obj,mat,smooth=True)
    for loop in obj.data.loops:
        height=obj.data.vertices[loop.vertex_index].co.z
        obj.data.uv_layers.active.data[loop.index].uv.y=max(0,min(1,height/90))
    obj.visible_shadow=False; obj.visible_diffuse=False; obj.visible_glossy=False
    shader=mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Emission Color'].default_value=shader.inputs['Base Color'].default_value
    shader.inputs['Emission Strength'].default_value=1
