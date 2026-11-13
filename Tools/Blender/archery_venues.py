"""공통 사로 바깥에 계절별 풍경을 만들고 하늘을 텍스처로 굽는다."""
import math
import random
import bpy
import common as c

COLORS={
 'dusk':(0xE6A47C,0x172A4A), 'forest':(0xD8EBD0,0x428FC9),
 'snow':(0xF5D6AE,0x84B4DA), 'coast':(0xD9EEE9,0x4096B8)}


def sky(venue):
    low,high=COLORS[venue]
    mat=c.material('sky',low)
    nodes=mat.node_tree.nodes;links=mat.node_tree.links
    coord=nodes.new('ShaderNodeTexCoord');split=nodes.new('ShaderNodeSeparateXYZ')
    links.new(coord.outputs['UV'],split.inputs[0])
    ramp=nodes.new('ShaderNodeValToRGB')
    for element,color in zip(ramp.color_ramp.elements,[low,high]):
        element.color=c.material('sky.color.'+str(color),color).diffuse_color
    ramp.color_ramp.elements[0].position=.48; ramp.color_ramp.elements[1].position=.65
    links.new(split.outputs['Y'],ramp.inputs[0])
    noise=nodes.new('ShaderNodeTexNoise');noise.inputs['Scale'].default_value=8;noise.inputs['Detail'].default_value=3
    links.new(coord.outputs['Generated'],noise.inputs['Vector'])
    cloud=nodes.new('ShaderNodeValToRGB');cloud.color_ramp.elements[0].position=.53;cloud.color_ramp.elements[1].position=.72
    links.new(noise.outputs['Fac'],cloud.inputs[0])
    mix=nodes.new('ShaderNodeMixRGB');mix.inputs[2].default_value=(.78,.84,.87,1)
    links.new(cloud.outputs['Color'],mix.inputs[0]);links.new(ramp.outputs['Color'],mix.inputs[1])
    emit=nodes.new('ShaderNodeEmission');links.new(mix.outputs[0],emit.inputs[0]);links.new(emit.outputs[0],nodes.get('Material Output').inputs['Surface'])
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32,ring_count=16,radius=200,location=c.xyz((0,0,-360)))
    obj=bpy.context.object;obj.name='sky';c.finish(obj,mat, smooth=True)
    image=bpy.data.images.new('sky-'+venue,width=256,height=128,alpha=False)
    tex=nodes.new('ShaderNodeTexImage');tex.image=image;nodes.active=tex
    bpy.context.scene.render.engine='CYCLES';bpy.context.scene.cycles.samples=8
    bpy.ops.object.select_all(action='DESELECT');obj.select_set(True);bpy.context.view_layer.objects.active=obj
    bpy.ops.object.bake(type='EMIT')
    path=c.BUILD/'textures'/f'archery-sky-{venue}.png';path.parent.mkdir(parents=True,exist_ok=True)
    image.filepath_raw=str(path);image.file_format='PNG';image.save()
    shader=nodes.get('Principled BSDF');links.new(tex.outputs['Color'],shader.inputs['Base Color'])
    links.new(tex.outputs['Color'],shader.inputs['Emission Color']);shader.inputs['Emission Strength'].default_value=1
    links.new(shader.outputs[0],nodes.get('Material Output').inputs['Surface'])
    obj.visible_shadow=False;obj.visible_diffuse=False;obj.visible_glossy=False


def landscape(venue,m):
    rng=random.Random(713)
    snow=venue=='snow'; forest=venue=='forest'
    foliage=c.material('venue.foliage',0xDDEBF2 if snow else 0x4F7937)
    leaf=c.material('venue.leaf',0x88A954)
    rock=c.material('venue.rock',0xABC4D6 if snow else 0x718068 if forest else 0x867F6D)
    water=c.material('venue.water',0xAECFDC if snow else 0x438D8A if forest else 0x26999F)
    for layer in range(3):
        ridge=c.material(f'venue.ridge.{layer}',[0xB7CFDA,0x8AA9B7,0x637E83][layer] if not snow else [0xE0ECF3,0xC6DAE8,0xA0BED4][layer])
        for x in range(-100,101,20):
            if venue=='coast' and x>-30: continue
            c.ball('ridge',(x,2,-150+layer*18),(22,rng.uniform(8,20),16),ridge,2)
    if venue=='coast':
        c.mesh('sea.horizon',[(-200,-.2,-78),(210,-.2,-78),(210,1.4,-170),(-200,1.4,-170)],[(0,1,2,3)],water)
        c.mesh('sea',[(12,-.2,8),(210,-.2,8),(210,-.2,-180),(12,-.2,-180)],[(0,1,2,3)],water)
        for i in range(24):
            z=-i*6
            c.ball('cliff',(14,-2,z),(3,3,5),rock,2)
            for j in range(5):
                x=rng.uniform(8,12);zz=z+rng.uniform(-2,2)
                c.rod('reed',(x,0,zz),(x+.3,1.3,zz),.025,m['wood'],6)
                c.cylinder('reed.head',(x+.3,1.35,zz),.08,.4,m['cream'],6)
        c.cylinder('lighthouse',(12,5,-90),1.4,10,m['cream'],16,top=.9)
        c.cylinder('lighthouse.band',(12,8.5,-90),1.1,1,m['peach'],16)
        c.cylinder('lighthouse.cap',(12,11,-90),1.8,1,m['roof'],16,top=0)
        for side in [-1,1]:
            c.rod('bunting.rope',(side*9,3,-8),(side*9,3,-52),.025,m['wood'],6)
            previous=set(bpy.context.scene.objects)
            for i in range(20):
                z=-9-i*2
                c.mesh('bunting',[(side*9,3,z),(side*9,3,z-.7),(side*9+.3,2.4,z-.35)],[(0,1,2)],m['cream' if i%2 else 'peach'])
            c.group_new(f'bunting.{0 if side<0 else 1}',(side*9,3,-30),previous)
    else:
        c.mesh('water',[(18,.003,-35),(26,.003,-35),(36,.003,-100),(13,.003,-100)],[(0,1,2,3)],water)
        for side in [-1,1]:
            for i in range(22):
                x=side*rng.uniform(11 if forest else 9,20);z=2-i*4;h=rng.uniform(7,12)
                c.cylinder('trunk',(x,h/2,z),.23,h,m['wood'],8)
                if forest and i%2:
                    for j in range(3): c.ball('canopy',(x+(j-1)*1.5,h-j*.5,z),(2.7,2.1,2.6),leaf if j==1 else foliage,2)
                else:
                    for level in range(4): c.cylinder('pine',(x,h*.45+level*h*.15,z),2.8-level*.5,h*.5,foliage,9,top=0,bevel=0)
                c.ball('moss.rock',(x,.3,z+1),(1,.6,.7),rock,2)
        if snow:
            for side in [-1,1]:
                for z in range(0,-75,-4):
                    c.box('fence.post',(side*7,.6,z),(.15,1.2,.15),m['wood'])
                    c.box('fence.rail',(side*7,.8,z-2),(.12,.15,4),m['wood'])
            c.box('cabin',(-12,2,-68),(6,4,5),m['wood'])
            c.mesh('cabin.roof',[(-16,4,-64),(-12,6,-64),(-8,4,-64),(-16,4,-72),(-12,6,-72),(-8,4,-72)],[(0,1,4,3),(1,2,5,4)],foliage)
            c.box('chimney',(-13,6,-69),(.7,3,.7),rock)
            smoke=c.material('venue.smoke',0xCEDAE0)
            for i in range(6): c.ball('smoke',(-13+i*.3,7+i*.8,-69),( .35+i*.1,.6,.4+i*.1),smoke,2)
        else:
            for z in [0,-2,-4]: c.rod('log',(-10,.4,z),(-7,.4,z),.4,m['wood'],12)
