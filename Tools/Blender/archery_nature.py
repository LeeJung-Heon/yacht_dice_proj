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
        if venue=='coast' and x>coast_edge(z)-.4:x=-x
        c.ball('snow.drift' if snow else 'ground.bank',(x,-.1,z),(rng.uniform(.6,1.6),rng.uniform(.22,.65),rng.uniform(.8,2.2)),c.material(f'bank.{i%3}',colors[i%3]),2)
    for k in range(3):
        vertices=[];faces=[]
        for i in range(1800 if snow else 1000):
            x=rng.choice([-1,1])*rng.uniform(6.5,24);z=rng.uniform(-86,1)
            if snow and x>7 and z<-25:x+=24
            if venue=='coast' and x>coast_edge(z)-.4:x=-x
            h=rng.uniform(.12,.5) if not snow else rng.uniform(.08,.28)
            for j in range(2 if forest or snow else 3):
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
    x,y,z={'forest':(-20,35,-140),'snow':(25,24,-140),'coast':(22,27,-140)}[venue]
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


def smoke_core():
    # 얇은 연속 곡면으로 연기의 중심을 남기고, 가장자리는 투명도 지도로 푼다.
    vertices=[];faces=[]
    for i in range(29):
        t=i/28;x=-8.8+.65*math.sin(t*7);y=5.65+t*5.8
        width=(.07+.20*t)*math.sin(math.pi*(.08+.92*t))
        vertices.extend([(x-width,y,-41.98),(x+width,y,-41.98)])
        if i:faces.append((2*i-2,2*i,2*i+1,2*i-1))
    c.mesh('smoke.wisp',vertices,faces,c.material('cover.smoke.core',0x8C9CAB))


def chimney_smoke():
    smoke_core()
    image=bpy.data.images.new('chimney-smoke',width=64,height=256,alpha=False);image.colorspace_settings.name='Non-Color';pixels=[]
    for row in range(256):
        t=row/255;center=.40+.18*math.sin(t*7);width=.055+.18*t
        for col in range(64):
            u=col/63;cloud=math.exp(-((u-center)/width)**2*2)
            alpha=cloud*(.45+.12*math.sin(t*24+u*13))*min(1,t*14)*max(0,1-t)**.5
            pixels.extend((alpha,alpha,alpha,1))
    image.pixels=pixels;path=c.BUILD/'textures'/'archery-smoke-snow.png'
    image.filepath_raw=str(path);image.file_format='PNG';image.save()
    mat=c.material('glow.smoke',0x7A8C9C);nodes=mat.node_tree.nodes;links=mat.node_tree.links
    tex=nodes.new('ShaderNodeTexImage');tex.image=image;shader=nodes.get('Principled BSDF')
    links.new(tex.outputs['Color'],shader.inputs['Alpha'])
    obj=c.mesh('chimney.smoke',[(-10.4,5.5,-42),(-6.4,5.5,-42),(-6.4,12,-42),(-10.4,12,-42)],[(0,1,2,3)],mat)
    uv=obj.data.uv_layers.new()
    for loop,point in zip(uv.data,[(0,0),(1,0),(1,1),(0,1)]):loop.uv=point


def mountain_surface(name,vertices,faces,layer,upper,x,width,height):
    material_name='cover.snow.mountains'
    if material_name not in c.MATERIALS:
        palette=[[0xAEC5D8,0x86A6BF,0x6385A5],[0xE4ECF3,0xD8E5F0,0xCBDDEB]]
        image=bpy.data.images.new('mountain-ridges',width=128,height=128,alpha=False);pixels=[]
        for row in range(128):
            top=row//64;v=(row%64)/63
            for col in range(128):
                band=min(2,col//43);u=(col%43)/42
                shade=.90+(.045 if top else .10)*math.sin(u*30+v*5)+.035*math.sin(u*67-v*8)+v*.05
                color=palette[top][band]
                pixels.extend([((color>>shift)&255)/255*shade for shift in [16,8,0]]+[1])
        image.pixels=pixels;path=c.BUILD/'textures'/'archery-snow-ridges.png'
        image.filepath_raw=str(path);image.file_format='PNG';image.save()
        mat=c.material(material_name,0xFFFFFF);tex=mat.node_tree.nodes.new('ShaderNodeTexImage');tex.image=image
        mat.node_tree.links.new(tex.outputs['Color'],mat.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
    obj=c.mesh(name,vertices,faces,c.MATERIALS[material_name]);uv=obj.data.uv_layers.new()
    for loop in obj.data.loops:
        p=obj.data.vertices[loop.vertex_index].co;u=max(0,min(1,(p.x-x+width)/(width*2)));v=max(0,min(1,p.z/height))
        uv.data[loop.index].uv=((layer*43+1+u*39)/128,(64*upper+1+v*61)/128)


def snow(m):
    rng=random.Random(218)
    white=c.material('snow.branch',0xE0EAF1)
    for layer in range(3):
        z=-152+layer*16
        for i,x in enumerate(range(-140,141,28)):
            h=[27,39,25,43,30,35,26,40,32,24,29][i]*(1-layer*.12)*.8
            x+=layer*8+rng.uniform(-6,6);w=rng.uniform(16,23)
            tip=(x+rng.uniform(-3,3),h,z-5);left=(x-w,0,z);right=(x+w,0,z);ridge=(x+3,h*.48,z+6)
            mountain_surface('mountain.face',[left,tip,right,ridge],[(0,3,1),(1,3,2),(2,3,0)],layer,0,x,w,h)
            def along(a,b,t):return tuple(v+(q-v)*t for v,q in zip(a,b))
            l=along(tip,left,.42);r=along(tip,right,.42);front=along(tip,ridge,.82)
            mountain_surface('snow.peak',[(p[0],p[1],p[2]+.04) for p in [tip,l,front,r]],[(0,1,2),(0,2,3)],layer,1,x,w,h)
            for base in [left,right]:
                a=along(tip,base,.38);b=along(tip,ridge,.9)
                mountain_surface('snow.slope',[(a[0]-.3,a[1],a[2]+.025),(a[0]+.3,a[1],a[2]+.025),(b[0],b[1],b[2]+.025)],[(0,1,2)],layer,1,x,w,h)
    c.mesh('snow.distance',[(-160,-.01,-100),(160,-.01,-100),(160,-.01,-165),(-160,-.01,-165)],[(0,1,2,3)],white)
    for side in [-1,1]:
        for i in range(24):
            z=-5-i*3.7;x=side*rng.uniform(10.8,19)
            if side<0 and -72<z<-28:x-=7
            if side>0 and z<-24:x+=18
            pine(x,z,rng.uniform(7,12),m,snow=True,seed=i+50*(side+1))
    ground_clusters('snow',m);sunlight('snow')
    # 눈 알갱이는 조준 카메라에 가까운 흰 평면에 얕은 결을 준다.
    for k,color in enumerate([0xCFDFEA,0xE7EBEC,0xB8CFDF]):
        vertices=[];faces=[]
        for i in range(1000):
            x=rng.choice([-1,1])*rng.uniform(1.8,6.4);z=rng.uniform(-34,1);r=rng.uniform(.025,.075)
            n=len(vertices);vertices += [(x-r,0,z-r),(x+r,0,z-r),(x,0,z+r),(x,.02,z)]
            faces += [(n,n+1,n+3),(n+1,n+2,n+3),(n+2,n,n+3),(n+2,n+1,n)]
        c.mesh('snow.crust',vertices,faces,c.material(f'cover.crust.{k}',color))
    ice=c.material('cover.lake.ice',0x78ADC8);crack=c.material('cover.lake.crack',0xC9DFEB)
    c.mesh('frozen.lake',[(7.6,.08,-25),(27,.08,-25),(36,.08,-105),(7,.08,-105),(6.8,.08,-60)],[(0,1,2,3,4)],ice)
    for i in range(45):
        z=-26-i*1.75
        c.ball('lake.near.snow',(7.1,.01,z),(.32,.045,.7),white,2)
        c.ball('lake.far.snow',(29,.1,z),(rng.uniform(1,2),.55,1.5),white,2)
    for i in range(100):
        x=rng.uniform(8,27);z=rng.uniform(-100,-28)
        c.tube('ice.crack',[(x,.09,z),(x+.5,.09,z-.7),(x+.2,.09,z-1.2),(x+1.1,.09,z-2)],.013,crack,4)
    for side in [-1,1]:
        for z in range(0,-75,-4):
            c.box('fence.post',(side*7,.6,z),(.15,1.2,.15),m['wood'])
            c.box('fence.rail',(side*7,.8,z-2),(.12,.15,4),m['wood'])
            c.ball('post.snow',(side*7,1.25,z),(.22,.12,.23),white,2)
    cabin_before=set(bpy.context.scene.objects)
    for i in range(14):
        y=.15+i*.25
        for z in [-40,-44]:c.rod('cabin.log',(-12.8,y,z),(-7.2,y,z),.14,m['wood'],10)
        for x in [-12.7,-7.3]:c.rod('cabin.log',(x,y,-39.8),(x,y,-44.2),.14,m['wood'],10)
    c.mesh('cabin.roof',[(-13.3,3.5,-39),(-10,5.2,-39),(-6.7,3.5,-39),(-13.3,3.5,-45),(-10,5.2,-45),(-6.7,3.5,-45)],[(0,1,4,3),(1,2,5,4)],white)
    c.box('cabin.door',(-10,.95,-39.82),(1.05,1.9,.08),c.material('cabin.door',0x463B34))
    warm=c.material('glow.window',0xFFD89B)
    for x in [-11.8,-8.2]:
        c.box('window.frame',(x,2,-39.8),(1,.95,.1),m['cream'],.02)
        c.box('window.light',(x,2,-39.73),(.8,.75,.03),warm,0)
        c.box('window.cross',(x,2,-39.7),(.05,.8,.02),m['wood'],0)
        c.box('window.cross',(x,2,-39.7),(.85,.05,.02),m['wood'],0)
    c.box('chimney',(-8.7,4.9,-42),(.65,1.7,.65),m['rock'])
    chimney_smoke()
    for obj in set(bpy.context.scene.objects)-cabin_before:obj.location.y+=16
    backstop('snow',m)


def coast_edge(z):
    if z>-20:return 8.8+(z+20)/30*2.2
    return 7.1+1.7*abs(math.cos(math.pi*(z+20)/20))


def coast(m):
    rng=random.Random(572)
    sea=c.material('cover.sea',0xFFFFFF)
    image=bpy.data.images.new('coast-water',width=256,height=256,alpha=False);pixels=[]
    for row in range(256):
        t=row/255
        for col in range(256):
            u=col/255
            wave=math.sin(t*470+math.sin(u*90)*2)*.045+math.sin(t*950+u*60)*.018
            reflection=math.exp(-((u-.085)/(.018+.025*(1-t)))**2)*max(0,math.sin(t*740+u*50))*.19
            pixels.extend((.20+wave+reflection,.55-t*.12+wave+reflection,.60-t*.02+wave+reflection,1))
    image.pixels=pixels;path=c.BUILD/'textures'/'archery-sea-coast.png'
    image.filepath_raw=str(path);image.file_format='PNG';image.save()
    tex=sea.node_tree.nodes.new('ShaderNodeTexImage');tex.image=image;tex.extension='EXTEND'
    sea.node_tree.links.new(tex.outputs['Color'],sea.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
    def water_height(z):return .08+max(0,-z-78)/102*1.12
    def water(name,points):
        obj=c.mesh(name,[(x,water_height(z),z) for x,z in points],[tuple(range(len(points)))],sea)
        uv=obj.data.uv_layers.new()
        for loop in obj.data.loops:
            point=obj.data.vertices[loop.vertex_index].co
            uv.data[loop.index].uv=(point.x/210,(point.y+10)/190)
    water('sea.near',[(coast_edge(10)+.05,10),(210,10),(210,-78)]+[(coast_edge(z)+.05,z) for z in [-78,-75,-70,-65,-60,-55,-50,-45,-40,-35,-30,-25,-20,-10,0]])
    water('sea.horizon',[(-210,-78),(210,-78),(210,-180),(-210,-180)])
    foam=c.material('cover.sea.foam',0xE6F3E5);glint=c.material('cover.sea.glint',0xC5E1CB)
    rock=c.material('coast.rock',0x877E6C)
    for i in range(32):
        z=4-i*2.6;x=coast_edge(z)
        c.ball('shore.cliff',(x+.65,-1.15,z),(1.15,1.2,1.8),rock,2)
        for band in range(3):
            vertices=[];faces=[]
            for j in range(9):
                zz=z-j*.35;xx=coast_edge(zz)+.8+band*.65+.15*math.sin(j*.9+i)
                y=water_height(zz)+.18+(.08 if band==0 else 0)
                n=len(vertices);vertices.extend([(xx,y,zz),(xx+.12+band*.06,y,zz)])
                if j:faces.append((n-2,n,n+1,n-1))
            c.mesh('breaking.foam',vertices,faces,foam)
    for z in [-35,-46,-58,-72,-88,-108]:
        vertices=[];faces=[]
        for j in range(80):
            x=coast_edge(z)+.25+j*.3;y=water_height(z)+.12+.06*math.sin(j*.7+z)
            n=len(vertices);vertices.extend([(x,y,z),(x,y+.10,z)])
            if j:faces.append((n-2,n,n+1,n-1))
        c.mesh('wave.crest',vertices,faces,foam)
    for i in range(500):
        z=rng.uniform(-135,-20);x=rng.uniform(max(9,coast_edge(z)+1),65);y=water_height(z)+.02
        w=rng.uniform(.2,.8)
        c.mesh('sea.sparkle',[(x,y,z),(x+w,y,z),(x+w*.65,y,z-.07)],[(0,1,2)],glint)
    for i in range(80):
        z=rng.uniform(-76,1);x=-rng.uniform(7.5,25) if i<60 else coast_edge(z)-.45
        size=(rng.uniform(.5,1.2),rng.uniform(.3,.8),rng.uniform(.6,1.3))
        c.ball('shore.boulder',(x,.12,z),size if i<60 else (.3,.3,.6),rock,2)
    ground_clusters('coast',m)
    for i in range(140):
        z=rng.uniform(-75,0);x=-rng.uniform(7,20) if i%2 else max(6.6,coast_edge(z)-.9)
        h=rng.uniform(.65,1.5);lean=rng.uniform(.45,.8)
        points=[(x,0,z),(x+lean*.3,h*.55,z+.05),(x+lean,h,z+.12)]
        c.tube('bent.reed',points,.018,m['wood'],4)
        c.tube('reed.head',[(x+lean,h,z+.12),(x+lean+.15,h+.24,z+.15)],.055,m['cream'],5)
        for side in [-1,1]:
            c.mesh('reed.leaf',[(x+lean*.2,h*.4,z),(x+lean*.6+side*.1,h*.8,z+.1),(x+lean+side*.2,h*.6,z+.2)],[(0,1,2)],m['grass'])
    # 수평선의 낮은 곶과 섬은 산맥과 다른 실루엣을 이룬다.
    for i,(x,z,w,h) in enumerate([(-58,-133,37,6),(-27,-145,17,3),(38,-144,13,2.5),(73,-155,25,4)]):
        color=c.material(f'cover.cape.{i%2}',0x7DA5AD if i%2 else 0x668B91)
        c.mesh('distant.cape',[(x-w,1,z),(x-w*.55,h*.6,z),(x-w*.2,h,z),(x+w*.3,h*.72,z),(x+w,1,z)],[(0,1,2,3,4)],color)
    white=c.material('cover.lighthouse.white',0xE7E5CD)
    red=c.material('cover.lighthouse.coral',0xC76F52)
    dark=c.material('cover.lighthouse.dark',0x415B64)
    c.ball('lighthouse.island',(12,-.2,-90),(5,1,5),rock,2)
    c.cylinder('lighthouse',(12,5,-90),1.4,10,white,20,top=.9,bevel=0)
    c.cylinder('lighthouse.band',(12,8,-90),1.08,1.2,red,20,top=1.02,bevel=0)
    c.cylinder('lighthouse.lantern',(12,10.35,-90),.85,.7,dark,16,bevel=0)
    c.cylinder('lighthouse.roof',(12,11,-90),1.65,.6,dark,16,top=0,bevel=0)
    c.cylinder('lighthouse.balcony',(12,9.9,-90),1.5,.14,white,20,bevel=0)
    for y in [2.5,5.5]:c.box('lighthouse.window',(12,y,-88.72),(.35,.7,.08),dark,0)
    for side in [-1,1]:
        for z in [-8,-52]:
            c.cylinder('bunting.post',(side*9,1.5,z),.07,3,m['wood'],8,bevel=0)
            if side>0:c.ball('post.rock',(9,-.12,z),(1.5,.3,1.7),rock,2)
        c.tube('bunting.rope',[(side*9,3,-8),(side*9,2.7,-30),(side*9,3,-52)],.025,m['wood'],6)
        previous=set(bpy.context.scene.objects)
        for i in range(20):
            z=-9-i*2;y=3-.3*math.sin((i+1)/22*math.pi)
            c.mesh('bunting',[(side*9,y,z),(side*9,y,z-.7),(side*9+.3,y-.6,z-.35)],[(0,1,2)],m['cream' if i%2 else 'peach'])
        c.group_new(f'bunting.{0 if side<0 else 1}',(side*9,3,-30),previous)
    sunlight('coast');backstop('coast',m)
