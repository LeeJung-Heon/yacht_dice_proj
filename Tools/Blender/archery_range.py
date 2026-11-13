"""앱의 미터 좌표로 활쏘기 요소를 만든다."""
import math
import random
import bpy
import common as c
from bake import grain
from archery import palette, geometry


def range_base():
    m=palette()
    ground=m['grass'].copy(); ground.name='ground.grass'
    grain(ground,550,.3)
    c.mesh('ground',[(-40,0,10),(40,0,10),(40,0,-105),(-40,0,-105)],[(0,1,2,3)],ground)
    c.mesh('path',[(-1.15,.001,2),(1.15,.001,2),(1.7,.001,-75),(-1.7,.001,-75)],[(0,1,2,3)],m['soil'])
    for x in [-2.5,2.5]: c.box('lane.line',(x,.002,-35),(.045,.002,74),m['line'],0)
    for d in geometry()["distances"]:
        c.box('distance.line',(0,.003,-d),(5,.002,.06),m['line'],0)
        for x in [-6.8,6.8]:
            c.box('marker.post',(x,.45,-d),(.09,.9,.09),m['wood'])
            c.box('marker',(x,1,-d),(.85,.38,.1),m['cream'])
            bpy.ops.object.text_add(location=c.xyz((x,1,-d+.065)))
            text=bpy.context.object; text.data.body=f'{int(d)} m'; text.data.align_x='CENTER'; text.data.align_y='CENTER'; text.data.size=.26
            text.rotation_euler.x=math.pi/2
            text.data.materials.append(m['roof']); bpy.ops.object.convert(target='MESH')
    for i in range(11): c.box('shooting.deck',(-2.5+i*.5,.016,1.25),(.48,.028,1.4),m['wood'],.006)
    grain(m['grass'],350,.3)
    grain(m['soil'],200,.15)
    grain(m['wood'],35,.12,True)
    return m


def background(m):
    rng=random.Random(713)
    for layer,(z,color) in enumerate([(-145,0x62788D),(-120,0x506B80),(-95,0x3C5769)]):
        mat=c.material(f'mountain.{layer}',color)
        for x in range(-100,101,15): c.ball('mountain',(x,0,z),(18,rng.uniform(6,14),12),mat,1)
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
            data=bpy.data.lights.new('따뜻한 등불','POINT'); data.energy=95; data.color=(1,.44,.2); data.shadow_soft_size=.6
            light=bpy.data.objects.new(data.name,data); bpy.context.collection.objects.link(light); light.location=c.xyz((x,1.3,z))
    c.ball('pavilion.hill',(-12,0,-82),(4.5,2.1,6),m['grass'],2)
    c.box('pavilion.deck',(-12,2,-82),(5,.25,4),m['wood'])
    for x in [-14,-10]:
        for z in [-83.5,-80.5]: c.box('pavilion.post',(x,3.3,z),(.18,2.6,.18),m['wood'])
    c.mesh('pavilion.roof',[(-15,4.4,-84.5),(-9,4.4,-84.5),(-9,4.4,-79.5),(-15,4.4,-79.5),(-12,5.7,-82)],[(0,1,4),(1,2,4),(2,3,4),(3,0,4),(3,2,1,0)],m['roof'])
    c.ball('pavilion.lamp',(-12,4,-82),(.22,.35,.22),m['peach'])
    moon=c.material('moon',0xE4E0CA)
    shader=moon.node_tree.nodes.get('Principled BSDF'); shader.inputs['Emission Color'].default_value=shader.inputs['Base Color'].default_value; shader.inputs['Emission Strength'].default_value=1
    c.ball('moon',(18,26,-140),(2.3,2.3,.6),moon,2)
    for i in range(65):
        c.ball('star',(rng.uniform(-95,95),rng.uniform(20,80),-170),(.08,.08,.04),moon,1)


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
    obj.visible_shadow=False; obj.visible_diffuse=False; obj.visible_glossy=False
    shader=mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Emission Color'].default_value=shader.inputs['Base Color'].default_value
    shader.inputs['Emission Strength'].default_value=1
