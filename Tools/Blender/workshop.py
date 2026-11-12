"""호두나무 작업대와 황동 기계 장치를 만든다."""
import math
from mathutils import Vector
import common as c
from bake import grain
from curves import point


def base(board):
    walnut=c.material('workshop.walnut.dark',0x64452E,.66)
    wood=c.material('workshop.walnut.edge',0x8C5D39,.63)
    iron=c.material('workshop.iron',0x354B49,.48,.6)
    brass=c.material('workshop.brass',0xC09955,.3,.72)
    grain(walnut,6,.15,wood=True); grain(wood,7,.15,wood=True)
    c.box('작업대 아래 철틀',(0,-1.19,-.35),(11.6,.22,12.2),iron,.10)
    for i in range(6): c.box('두꺼운 원목 판재',(-4.95+i*1.98,-.67,-.35),(1.94,.92,12.5),walnut if i%2 else wood,.065)
    c.box('작업대 윗판',(0,-.15,-.35),(12.05,.22,12.65),walnut,.09)
    for x in [-4.0,0,4.0]:
        c.box('작은 서랍',(x,-.62,5.94),(3.45,.55,.10),wood,.045)
        c.tube('서랍 황동 손잡이',[(x-.25,-.55,6.02),(x-.25,-.65,6.12),(x+.25,-.65,6.12),(x+.25,-.55,6.02)],.04,brass,8)
    for x in [-5.7,5.7]:
        for z in [-5.9,5.3]:
            c.box('작업대 모서리 철판',(x,-.15,z),(.53,.08,.62),iron,.035)
            for dx in [-.16,.16]:
                for dz in [-.20,.20]: c.cylinder('철판 리벳',(x+dx,-.10,z+dz),.038,.05,brass,10,bevel=.006)
    for sign in [-1,1]:
        c.box('테두리 황동 줄',(sign*5.35,.02,-.20),(.075,.07,10.45),brass,.015)
        c.box('앞뒤 황동 줄',(0,.02,sign*5.28),(10.75,.07,.075),brass,.015)


def cells(board):
    tiles=[c.material('workshop.tile.honey',0xBA9360,.57),c.material('workshop.tile.walnut',0x8F6D46,.62)]
    dark=c.material('workshop.joint.dark',0x4D3C29,.85)
    brass=c.material('workshop.brass',0xC09955,.3,.72)
    belt=c.material('workshop.belt.green',0x46645A,.86)
    steel=c.material('workshop.roller.steel',0xA3B3AD,.28,.7)
    for mat in tiles: grain(mat,7,.12,wood=True)
    for cell in board['cells']:
        n=cell['number']; x,y,z=cell['point']; conveyor=n in board['conveyors']
        c.box('목판 사이 줄눈',(x,y/2-.04,z),(.99,y+.01,.99),dark,.025)
        c.box('평평한 목판',(x,y-.04,z),(.94,.08,.94),belt if conveyor else tiles[(cell['row']+cell['column'])%2],.017+(n%3)*.002)
        if conveyor:
            for dz in [-.46,.46]:
                c.rod('컨베이어 끝 롤러',(x-.40,y-.025,z+dz),(x+.40,y-.025,z+dz),.025,steel,10)
            for dx in [-.46,.46]: c.box('컨베이어 황동 틀',(x+dx,y-.015,z),(.035,.045,.94),brass,.008)
            for i in range(5): c.box('벨트 이음',(x-.30+i*.15,y+.001,z+.37),(.008,.002,.065),dark,.0003)
        if n==board['finish']:
            for dx,dz,sx,sz in [(0,.465,.97,.035),(0,-.465,.97,.035),(.465,0,.035,.9),(-.465,0,.035,.9)]: c.box('도착 칸 테',(x+dx,y-.012,z+dz),(sx,.04,sz),brass,.008)


def ups(board):
    brass=c.material('workshop.brass',0xC09955,.3,.72)
    iron=c.material('workshop.iron',0x354B49,.48,.6)
    steel=c.material('workshop.roller.steel',0xA3B3AD,.28,.7)
    for index,route in enumerate(r for r in board['routes'] if r['up']):
        path=[Vector(point(route['points'],i/40)) for i in range(41)]
        delta=path[-1]-path[0]; side=Vector((-delta.z,0,delta.x)).normalized()
        for sign in [-1,1]:
            c.tube('황동 승강 난간',[p+side*sign*.28 for p in path],.055,brass,10)
            if index in [1,3]: c.tube('승강 보조 레일',[p+side*sign*.28+Vector((0,.20,0)) for p in path],.028,iron,8)
        steps=max(6,int(delta.length*3.5))
        for i in range(steps+1):
            p=Vector(point(route['points'],i/steps))
            c.rod('승강 롤러',p-side*.28,p+side*.28,.055,steel if index%2 else iron,10)
        for p in [path[0],path[-1]]:
            for sign in [-1,1]:
                c.box('승강기 발',p+side*sign*.28-Vector((0,.12,0)),(.19,.10,.20),iron,.03)
                c.cylinder('황동 고정 볼트',p+side*sign*.28-Vector((0,.055,0)),.04,.045,brass,8,bevel=.008)
            c.ring('승강 시작과 끝 황동 테',p-Vector((0,.055,0)),.19,.035,brass)


def downs(board):
    wood=c.material('workshop.chute.wood',0x986844,.58)
    dark=c.material('workshop.chute.dark',0x63462E,.65)
    brass=c.material('workshop.brass',0xC09955,.3,.72)
    iron=c.material('workshop.iron',0x354B49,.48,.6)
    grain(wood,7,.12,wood=True); grain(dark,7,.12,wood=True)
    for index,route in enumerate(r for r in board['routes'] if not r['up']):
        path=[Vector(point(route['points'],i/48)) for i in range(49)]
        width=.72 if index in [0,3] else .54
        c.trough('목재 슈트',path,width,wood if index%2 else dark,brass)
        if index==0: c.tube('두 줄 슈트 가운데',[p+Vector((0,.045,0)) for p in path],.025,brass,8)
        for i in range(6,44,7):
            c.trough('슈트 황동 띠',path[i:i+2],width,brass,brass)
        for progress in [.24,.64]:
            p=Vector(point(route['points'],progress))
            c.rod('슈트 쇠받침',p-Vector((0,.42,0)),p-Vector((0,.1,0)),.07,iron)
            c.box('쇠받침 발',p-Vector((0,.43,0)),(.23,.075,.23),iron,.025)
        for p in [path[0],path[-1]]: c.box('목재 끝 받이',p-Vector((0,.07,0)),(.60,.075,.33),wood,.03)


def gears():
    brass=c.material('workshop.brass',0xC09955,.3,.72)
    steel=c.material('workshop.roller.steel',0xA3B3AD,.28,.7)
    rests=[(-3.5,1.35,-5.3,1.2,20),(-1.5,1,-5.3,.78,14),(.05,1.85,-5.5,1.05,18)]
    for index,(x,y,z,r,teeth) in enumerate(rests):
        previous=set(c.bpy.context.scene.objects); center=Vector((x,y,z))
        outline=[]
        for i in range(teeth):
            for fraction,radius in [(0,.88),(.20,1),(.70,1),(.90,.88)]:
                a=(i+fraction)*math.tau/teeth
                outline.append((math.cos(a)*r*radius,math.sin(a)*r*radius))
        count=len(outline); vertices=[]
        for depth in [-.09,.09]:
            for ring in [0,1]:
                for i,(dx,dy) in enumerate(outline):
                    a=math.atan2(dy,dx); rr=r*.58
                    vertices.append(center+Vector((dx if ring==0 else math.cos(a)*rr,dy if ring==0 else math.sin(a)*rr,depth)))
        faces=[]
        for i in range(count):
            j=(i+1)%count
            faces += [(i,j,count+j,count+i),(2*count+i,3*count+i,3*count+j,2*count+j),(i,2*count+i,2*count+j,j),(count+i,count+j,3*count+j,3*count+i)]
        c.mesh('속이 열린 황동 기어',vertices,faces,brass,.013)
        for i in range(5):
            a=i*math.tau/5
            c.rod('기어 살',center,center+Vector((math.cos(a)*r*.65,math.sin(a)*r*.65,0)),.055,brass,8)
        hub=c.cylinder('기어 축',center,.16,.30,steel,12);hub.rotation_euler.x=math.pi/2
        parent=c.group_new(f'gear.{index}',center,previous)
        parent.rotation_euler.y=-[.12,.33,-.18][index]


def props(board):
    brass=c.material('workshop.brass',0xC09955,.3,.72)
    iron=c.material('workshop.iron',0x354B49,.48,.6)
    steel=c.material('workshop.roller.steel',0xA3B3AD,.28,.7)
    cream=c.material('workshop.clock.ivory',0xE9D8AF,.65)
    copper=c.material('workshop.piston.copper',0xAA6342,.36,.65)
    wood=c.material('workshop.walnut.edge',0x8C5D39,.63)
    # 큰 시계판 아래에 움직이는 세 기어를 드러내고 오른쪽에 피스톤을 세운다.
    center=Vector((-2.1,2.45,-6.0))
    back=c.cylinder('큰 시계태엽 외함',center,1.92,.28,iron,48); back.rotation_euler.x=math.pi/2
    face=c.cylinder('큰 시계판',center+Vector((0,0,.16)),1.70,.07,cream,48); face.rotation_euler.x=math.pi/2
    ring=c.ring('시계 황동 테',(0,0,0),1.79,.075,brass)
    ring.rotation_euler.x=math.pi/2; ring.location=c.xyz(center+Vector((0,0,.23)))
    for i in range(12):
        a=i*math.tau/12
        start=center+Vector((math.sin(a)*1.45,math.cos(a)*1.45,.22))
        end=center+Vector((math.sin(a)*1.59,math.cos(a)*1.59,.22))
        c.rod('시계 눈금',start,end,.035,brass,8)
    c.rod('긴 시곗바늘',center+Vector((0,0,.27)),center+Vector((.54,1.16,.27)),.045,iron,8)
    c.rod('짧은 시곗바늘',center+Vector((0,0,.30)),center+Vector((-.85,.15,.30)),.058,iron,8)
    c.ball('시계 중심 고정',center+Vector((0,0,.33)),(.12,.12,.09),brass,2)
    for x in [-3.7,-.5]: c.rod('시계 받침',(x,.05,-6.05),(x,2.4,-6.05),.13,iron)
    for x,y,z in [(-3.5,1.35,-5.3),(-1.5,1,-5.3),(.05,1.85,-5.5)]:
        c.rod('기어 뒤 축 지주',(x,.05,z-.16),(x,y,z-.16),.095,iron)
    for x,h in [(2.6,3.4),(4.15,2.9)]:
        z=-5.8
        c.cylinder('피스톤 받침',(x,.1,z),.52,.20,iron,20)
        c.cylinder('피스톤 구리 실린더',(x,1.12,z),.43,1.95,copper,20,bevel=.045)
        for y in [.30,1.0,1.95]: c.cylinder('실린더 황동 띠',(x,y,z),.46,.12,brass,20)
        c.cylinder('피스톤 크롬 봉',(x,(2.05+h)/2,z),.16,h-2.05,steel,16)
        c.cylinder('피스톤 윗뚜껑',(x,h,z),.49,.17,iron,20)
        for dx in [-.33,.33]: c.rod('실린더 연결 볼트',(x+dx,.25,z),(x+dx,2.02,z),.035,steel,8)
    c.tube('윗쪽 구리 연결 관',[(2.6,3.48,-5.8),(2.6,3.95,-5.8),(4.15,3.95,-5.8),(4.15,3.0,-5.8)],.105,copper,12)
    for p in [(2.6,3.6,-5.8),(4.15,3.6,-5.8)]: c.cylinder('관 이음',p,.14,.12,brass,16)
    for x,z in [(-5.55,-3.8),(5.55,-2.8)]:
        c.rod('작업등 기둥',(x,.05,z),(x,2.0,z),.06,iron)
        c.rod('작업등 팔',(x,2,z),(x-.3,2.3,z),.06,brass)
        c.cylinder('작업등 갓',(x-.3,2.25,z),.32,.24,iron,16,top=.12)
        c.cylinder('작업등 전구 면',(x-.3,2.11,z),.25,.035,cream,16)
    for x,z in [(-5.55,.0),(5.55,.4)]:
        c.box('도구 함',(x,.30,z),(.62,.5,1.25),iron,.06)
        for dz in [-.38,0,.38]:
            c.box('도구 함 서랍',(x+.33,.32,z+dz),(.045,.30,.31),wood,.02)
            c.rod('서랍 손잡이',(x+.38,.31,z+dz-.06),(x+.38,.31,z+dz+.06),.025,brass,8)
    for x,z in [(-3.2,5.52),(3.2,5.52)]:
        c.box('바이스 받침',(x,.12,z),(.85,.22,.54),iron,.045)
        for dx in [-.26,.26]: c.box('바이스 죔쇠',(x+dx,.35,z),(.15,.34,.55),steel,.03)
        c.rod('바이스 나사',(x-.65,.18,z),(x+.65,.18,z),.045,brass,10)
        c.rod('바이스 손잡이',(x+.65,-.02,z),(x+.65,.39,z),.03,steel,8)
    c.box('앞쪽 도구 받침',(.0,.08,5.48),(1.8,.16,.5),wood,.04)
    c.rod('작은 망치 손잡이',(-.65,.20,5.48),(.05,.20,5.48),.048,wood,10)
    c.box('작은 망치 머리',(.10,.20,5.48),(.20,.18,.38),steel,.035)
    c.ring('앞쪽 둥근 풀리',(.60,.18,5.48),.19,.06,brass)


def build():
    board=next(m for m in c.maps() if m['id']=='workshop')
    base(board)
    cells(board)
    ups(board)
    downs(board)
    props(board)
    gears()
