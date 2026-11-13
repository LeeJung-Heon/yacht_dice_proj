"""사로 바깥의 식생·퇴적 지면·상징물과 장소별 방어벽을 만든다."""
import math
import random
import bpy
import common as c


def pine(x,z,h,m,snow=False,seed=0):
    rng=random.Random(seed)
    wood=m['wood'];green=c.material('pine.needles',0x234F46 if snow else 0x355D32)
    white=c.material('snow.branch',0xE0EAF1)
    c.cylinder('tree.trunk',(x,h*.45,z),.17,h*.9,wood,8,bevel=0)
    vertices=[];faces=[];caps=[];capfaces=[]
    for level in range(7):
        y=h*(.23+level*.105);radius=h*(.27-level*.028)
        for branch in range(9):
            a=branch*math.tau/9+level*.37
            dx,dz=math.cos(a),math.sin(a);sx,sz=-dz,dx
            end=radius*rng.uniform(.8,1.1);w=end*.33
            points=[(x,y+.5,z),(x+dx*end*.55+sx*w,y+.12,z+dz*end*.55+sz*w),
                    (x+dx*end,y-.32,z+dz*end),(x+dx*end*.55-sx*w,y+.12,z+dz*end*.55-sz*w),
                    (x+dx*end*.45,y-.3,z+dz*end*.45)]
            n=len(vertices);vertices+=points
            faces.extend([(n,n+1,n+2),(n,n+2,n+3),(n+1,n+4,n+2),(n+3,n+2,n+4)])
            if snow:
                n=len(caps);caps += [(p[0],p[1]+.08,p[2]) for p in points[:4]]+[(x+dx*end*.45,y+.38,z+dz*end*.45)]
                capfaces.extend([(n,n+1,n+4),(n+1,n+2,n+4),(n+2,n+3,n+4),(n+3,n,n+4)])
    c.mesh('needles',vertices,faces,green)
    if snow: c.mesh('snow.caps',caps,capfaces,white)


def leaf_material(index):
    name=f'cover.leaf.{index}'
    if name in c.MATERIALS:return c.MATERIALS[name]
    color=[0x4A773C,0x6B9243,0x89AA53][index]
    rgb=[((color>>shift)&255)/255 for shift in [16,8,0]]
    rng=random.Random(414+index);shade=[.65]*4096
    for i in range(130):
        cx,cy=rng.randrange(64),rng.randrange(64);rx,ry=rng.uniform(1.2,2.8),rng.uniform(2.5,5)
        angle=rng.random()*math.tau;light=rng.uniform(.8,1.3)
        for y in range(-6,7):
            for x in range(-6,7):
                u=x*math.cos(angle)+y*math.sin(angle);v=-x*math.sin(angle)+y*math.cos(angle)
                if (u/rx)**2+(v/ry)**2<1:
                    shade[((cy+y)%64)*64+(cx+x)%64]=light+.12*(abs(u)<.25)-v*.025
    image=bpy.data.images.new(name,width=64,height=64,alpha=False)
    image.pixels=[channel for value in shade for channel in [*(v*value for v in rgb),1]]
    path=c.BUILD/'textures'/f'archery-leaves-{index}.png';image.filepath_raw=str(path);image.file_format='PNG';image.save()
    mat=c.material(name,0xFFFFFF);tex=mat.node_tree.nodes.new('ShaderNodeTexImage');tex.image=image
    mat.node_tree.links.new(tex.outputs['Color'],mat.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
    return mat


def broadleaf(x,z,h,m,seed):
    rng=random.Random(seed)
    c.cylinder('tree.trunk',(x,h*.4,z),.24,h*.8,m['wood'],9,bevel=0)
    for i in range(8):
        angle=i*2.4;dx=math.cos(angle)*rng.uniform(.8,2);dz=math.sin(angle)*rng.uniform(.8,2)
        at=(x+dx,h*.7+rng.uniform(-.5,1.6),z+dz)
        c.tube('branch',[(x,h*.4,z),at],.065,m['wood'],6)
        for j in range(2):
            obj=c.ball('leaf.cluster',(at[0]+rng.uniform(-.7,.7),at[1]+rng.uniform(-.3,.8),at[2]+rng.uniform(-.7,.7)),(1.1,.8,1.1),leaf_material(i%3),1)
            uv=obj.data.uv_layers.new()
            for loop in obj.data.loops:
                point=obj.data.vertices[loop.vertex_index].co
                uv.data[loop.index].uv=(point.x*.5+.5,point.z*.5+.5)



def ground_clusters(venue,m):
    rng=random.Random(931)
    snow=venue=='snow';forest=venue=='forest'
    colors=[0xA6BECE,0xD3E0E8,0xDFE8EB] if snow else [0x476535,0x657946,0x889250] if forest else [0xA69A73,0x7F865B,0xC5B98D]
    for i in range(120 if snow else 20):
        x=rng.choice([-1,1])*rng.uniform(8.5,25);z=rng.uniform(-88,1)
        c.ball('snow.drift' if snow else 'ground.bank',(x,-.1,z),(rng.uniform(.6,1.6),rng.uniform(.22,.65),rng.uniform(.8,2.2)),c.material(f'bank.{i%3}',colors[i%3]),2)
    for k in range(3):
        vertices=[];faces=[]
        for i in range(1800 if snow else 1000):
            x=rng.choice([-1,1])*rng.uniform(6.5,24);z=rng.uniform(-86,1)
            h=rng.uniform(.12,.5) if not snow else rng.uniform(.08,.28)
            for j in range(2 if forest else 3):
                a=rng.random()*math.tau;w=.008;lean=.25 if venue=='coast' else .035
                n=len(vertices);vertices += [(x-w*math.cos(a),.005,z-w*math.sin(a)),(x+w*math.cos(a),.005,z+w*math.sin(a)),(x+lean,h,z+.03)]
                faces.append((n,n+1,n+2))
        c.mesh('ground.grass.clumps',vertices,faces,c.material(f'meadow.{k}',[0x719341,0x96A84B,0x496B36][k] if forest else [0x998760,0xB4A67F,0x7B7958][k]))
    if forest:
        for i in range(45):
            x=rng.choice([-1,1])*rng.uniform(7,19);z=rng.uniform(-75,-10)
            for leaf in range(7):
                a=leaf*math.tau/7;end=(x+math.cos(a)*.7,.4,z+math.sin(a)*.7)
                c.tube('fern.stem',[(x,.01,z),(x+math.cos(a)*.3,.6,z+math.sin(a)*.3),end],.012,m['pine'],4)
                for q in range(1,5):
                    t=q/5;bx=x+math.cos(a)*.7*t;bz=z+math.sin(a)*.7*t;n=.2*(1-t)+.05
                    c.mesh('fern.leaf',[(bx,.45,bz),(bx+math.sin(a)*n,.38,bz-math.cos(a)*n),(bx+math.cos(a)*.15,.42,bz+math.sin(a)*.15),(bx-math.sin(a)*n,.38,bz+math.cos(a)*n)],[(0,1,2),(0,2,3)],m['pine'])
        for i in range(350):
            x=rng.choice([-1,1])*rng.uniform(6.5,16);z=rng.uniform(-70,1)
            c.mesh('fallen.leaf',[(x,.008,z),(x+.1,.01,z+.04),(x+.16,.008,z),(x+.08,.01,z-.05)],[(0,1,2,3)],m['wood'])
    if snow:
        for i in range(100):
            z=-i*.7;x=-7.3+math.sin(i*.12)*.3
            c.ball('footprint',(x+(i%2)*.3,.008,z),(.1,.012,.2),c.material('snow.track',0x829DAF),1)
        for x in [8.2,8.6]: c.box('sled.track',(x,.008,-35),(.065,.005,65),c.material('snow.track',0x829DAF),0)


def backstop(venue,m):
    previous=set(bpy.context.scene.objects)
    if venue=='forest':
        c.box('log.backing',(0,1.25,.019),(4.4,2.5,.01),m['wood'],0)
        for i in range(10): c.rod('log.wall',(-2.2,.13+i*.25,-.09),(2.2,.13+i*.25,-.09),.14,m['wood'],12)
        for side in [-1,1]:
            for i in range(3): c.box('straw.bale',(side*2.6,.2+i*.4,-.3),(.65,.38,.6),m['straw'],.08)
    elif venue=='snow':
        snow=c.material('snow.wall',0xDBE6ED)
        for i in range(11): c.ball('wall.snow',(-2+i*.4,2.52,-.08),(.32,.13,.2),snow,2)
    else:
        for i in range(22): c.box('weathered.plank',(-2.1+i*.2,1.25,-.03),(.19,2.46,.1),c.material(f'weathered.{i%3}',[0x777F7B,0x88918A,0x65736F][i%3]),.005)
        for y in [.2,2.25]: c.tube('rope.wall',[(-2.25,y,.032),(0,y-.08,.032),(2.25,y,.032)],.025,m['cream'],6)
    node=c.group_new('venue_backstop',(0,0,0),previous);node.location=c.xyz((0,0,-220))


def sunlight(venue):
    x,y,z={'forest':(-20,35,-140),'snow':(25,21,-140),'coast':(30,29,-140)}[venue]
    mat=c.material('glow.sun',0xFFF5D9)
    shader=mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Emission Color'].default_value=mat.diffuse_color;shader.inputs['Emission Strength'].default_value=1
    c.mesh('sun',[(x+1.6*math.cos(j*math.tau/48),y+1.6*math.sin(j*math.tau/48),z+.02) for j in range(48)],[tuple(range(48))],mat)
    image=bpy.data.images.new('sun-glow',width=64,height=64,alpha=True);pixels=[]
    for row in range(64):
        for col in range(64):
            radius=math.hypot((col-31.5)/31.5,(row-31.5)/31.5)
            pixels.extend((1,.88,.62,max(0,1-radius)**2*.4))
    image.pixels=pixels;path=c.BUILD/'textures'/f'archery-sunglow-{venue}.png'
    image.filepath_raw=str(path);image.file_format='PNG';image.save()
    mat=c.material('glow.sun.halo',0xFFFFFF);nodes=mat.node_tree.nodes;links=mat.node_tree.links
    tex=nodes.new('ShaderNodeTexImage');tex.image=image;shader=nodes.get('Principled BSDF')
    links.new(tex.outputs['Color'],shader.inputs['Base Color']);links.new(tex.outputs['Alpha'],shader.inputs['Alpha'])
    obj=c.mesh('sun.halo',[(x-7,y-7,z),(x+7,y-7,z),(x+7,y+7,z),(x-7,y+7,z)],[(0,1,2,3)],mat)
    uv=obj.data.uv_layers.new()
    for loop,point in zip(uv.data,[(0,0),(1,0),(1,1),(0,1)]):loop.uv=point


def forest(m):
    rng=random.Random(881)
    for layer in range(3):
        ridge=c.material(f'forest.ridge.{layer}',[0x9BBCC4,0x719F9C,0x4E7A63][layer])
        vertices=[];faces=[]
        for i in range(101):
            x=-150+i*3;h=10-layer*2.4+2*math.sin(x*.055+layer)+1.5*math.cos(x*.12)
            vertices += [(x,-1,-150+layer*15),(x,h,-150+layer*15)]
            if i: faces.append((2*i-2,2*i,2*i+1,2*i-1))
            for j in range(3):
                xx=x+j+rng.uniform(-.4,.4);top=h+rng.uniform(.15,.8)
                c.mesh('ridge.treetop',[(xx-.7,h-.5,-149+layer*15),(xx,top,-149+layer*15),(xx+.7,h-.5,-149+layer*15)],[(0,1,2)],ridge)
        c.mesh('wooded.ridge',vertices,faces,ridge)
    for side in [-1,1]:
        for i in range(14):
            x=side*rng.uniform(10,17);z=-4-i*6;h=rng.uniform(7,11)
            if i%3: broadleaf(x,z,h,m,i+30*(side+1))
            else: pine(x,z,h,m,seed=i)
    for i in range(38): pine(-39+i*2.1,-92+rng.uniform(-5,5),rng.uniform(5,9),m,seed=i+200)
    ground_clusters('forest',m);sunlight('forest')
    water=c.material('cover.creek.water',0x6EAAB3);shine=c.material('cover.creek.glint',0xD9EEE0)
    # 오른쪽 개울은 1R 과녁 옆으로 드러나는 중경에 둔다.
    for i in range(28):
        z=-24-i*2.5;x=7.2+math.sin(i*.24)*.6
        nx=7.2+math.sin((i+1)*.24)*.6
        c.mesh('creek',[(x,.08,z),(x+3,.08,z),(nx+3,.08,z-2.5),(nx,.08,z-2.5)],[(0,1,2,3)],water)
        for side in [0,3.3]:
            c.ball('moss.rock',(x+side,.01 if side==0 else .15,z),(rng.uniform(.3,.7),.04 if side==0 else .35,.65),m['rock'],1)
        for j in range(4):
            xx=x+rng.uniform(.3,2.7);zz=z-rng.uniform(0,2.5)
            c.mesh('creek.spark',[(xx,.092,zz),(xx+.3,.092,zz),(xx+.23,.092,zz-.05)],[(0,1,2)],shine)
    for z in [-38,-44]:
        for i in range(9):c.rod('log.platform',(-11,.18,z+i*.3),(-7,.18,z+i*.3),.16,m['wood'],10)
        for x in [-10.3,-7.7]:c.box('bench.leg',(x,.4,z-1),(.25,.8,.5),m['wood'])
        c.box('bench.seat',(-9,.85,z-1),(3.6,.18,.75),m['wood'])
        c.box('bench.back',(-9,1.25,z-1.3),(3.6,.5,.12),m['wood'])
    for i in range(14):
        x=-rng.uniform(7,14);z=rng.uniform(-60,-20)
        c.ball('mossy.stone',(x,.4,z),(1,.65,.8),m['rock'],2)
        c.ball('moss.cap',(x,.7,z),(.8,.2,.65),m['pine'],1)
    backstop('forest',m)
