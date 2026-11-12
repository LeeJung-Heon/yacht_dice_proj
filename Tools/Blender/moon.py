"""잘라 낸 달 지층과 분화구를 탐사 기지로 만든다."""
import math
import random
from mathutils import Vector
import common as c
from bake import grain
from curves import point


def crater(p,r,rock,dark):
    p=Vector(p); vertices=[]; sides=24
    for radius,height in [(r*1.22,.002),(r,.20*r),(r*.65,.075*r),(r*.40,.009)]:
        for i in range(sides):
            a=i*math.tau/sides
            vertices.append(p+Vector((radius*math.cos(a),height,radius*math.sin(a))))
    faces=[]
    for k in range(3):
        for i in range(sides):
            j=(i+1)%sides; faces.append((k*sides+i,k*sides+j,(k+1)*sides+j,(k+1)*sides+i))
    c.mesh('분화구 테와 안쪽',vertices,faces,rock)
    c.cylinder('분화구 그늘',p+Vector((0,.007,0)),r*.40,.012,dark,24,bevel=.002)


def base(board):
    deep=c.material('moon.strata.deep',0x3C4651,.96)
    rock=c.material('moon.regolith',0x798389,.95)
    pale=c.material('moon.rock.pale',0xA4ABAA,.9)
    dark=c.material('moon.crater.dark',0x424F59,.96)
    grain(rock,28,.24); grain(pale,34,.20)
    rng=random.Random(341)
    outline=[]
    for side in range(4):
        a=side*math.pi/2
        for i in range(12):
            x=-5.95+i*.99; z=-5.95-rng.uniform(0,.28)
            outline.append((x*math.cos(a)-z*math.sin(a),x*math.sin(a)+z*math.cos(a)-.25))
    count=len(outline)
    for bottom,top,scale,mat in [(-1.25,-.6,.98,deep),(-.68,-.035,1,rock),(-.10,.015,1.01,pale)]:
        vertices=[(x*scale,y,z*scale) for y in [bottom,top] for x,z in outline]
        faces=[tuple(reversed(range(count))),tuple(range(count,2*count))]
        faces += [(i,(i+1)%count,(i+1)%count+count,i+count) for i in range(count)]
        c.mesh('부서진 달 지층',vertices,faces,mat,.035)
    for side in [-1,1]:
        for i in range(15):
            z=-5.7+i*.8
            c.ball('외곽 각진 암석',(side*5.92,-.5+rng.uniform(-.3,.15),z),(.2+rng.random()*.13,.24,.29),rock if i%2 else pale,1)
    for x,z,r in [(-5.5,-3.5,.32),(-5.6,-1,.38),(-5.45,2.8,.40),(5.5,-3.7,.30),(-3.8,5.5,.31),(-1.1,5.5,.36),(3.3,5.4,.42)]: crater((x,.02,z),r,rock,dark)
    for i in range(18):
        x=-5.5+i*.62
        c.ball('앞 단면 자갈',(x,-.75+rng.uniform(-.2,.2),5.80),(.09,.07,.075),pale,1)


def cells(board):
    tiles=[c.material('moon.tile.silver',0xBCC1BC,.9),c.material('moon.tile.bluegray',0x9DA8AA,.93)]
    grout=c.material('moon.joint.dark',0x657077,.97)
    craterstone=c.material('moon.crater.stone',0x899699,.94)
    dark=c.material('moon.crater.dark',0x424F59,.96)
    gold=c.material('moon.finish.gold',0xD8B469,.28,.65)
    for mat in tiles: grain(mat,33,.20)
    for cell in board['cells']:
        n=cell['number']; x,y,z=cell['point']
        c.box('달 판석의 옆면',(x,y/2-.035,z),(.99,y+.015,.99),grout,.035)
        c.box('달 판석 윗면',(x,y-.045,z),(.94,.09,.94),tiles[(cell['row']+cell['column'])%2],.018+(n%3)*.003)
        if n in board['craters']:
            # 반지름 0.18인 네 말 받침을 비우고 칸 구석에 분화구를 새긴다.
            crater((x+.39,y+.002,z+.39),.045,craterstone,dark)
        if n==board['finish']:
            for dx,dz,sx,sz in [(0,.465,.97,.035),(0,-.465,.97,.035),(.465,0,.035,.9),(-.465,0,.035,.9)]: c.box('도착 칸 테',(x+dx,y-.012,z+dz),(sx,.04,sz),gold,.008)


def ups(board):
    gold=c.material('moon.guide.gold',0xD8B469,.28,.65)
    blue=c.material('moon.guide.pale',0xB8E3E0,.3,.35)
    dark=c.material('moon.pad.dark',0x4A5964,.7,.3)
    for index,route in enumerate(r for r in board['routes'] if r['up']):
        path=[Vector(point(route['points'],i/48)) for i in range(49)]
        delta=path[-1]-path[0]; side=Vector((-delta.z,0,delta.x)).normalized()
        c.tube('금빛 추진 유도선',[p-side*.18 for p in path],.032,gold,8)
        if index%2:
            for i in range(0,46,4): c.tube('끊어진 추진 유도선',[p+side*.18 for p in path[i:i+3]],.037,blue,8)
        else: c.tube('옅은 추진 유도선',[p+side*.18 for p in path],.032,blue,8)
        if index in [1,4]:
            p=Vector(point(route['points'],.52))
            c.tube('추진 경로 원형 문',[p+side*(.30*math.cos(i*math.tau/32))+Vector((0,.31+.30*math.sin(i*math.tau/32),0)) for i in range(33)],.025,blue,8)
        for p in [path[0],path[-1]]:
            pad=p+Vector((.15,-.15,.33))
            c.cylinder('발사 받침',pad,.17,.0404,dark,16)
            # 말 받침과 겹치는 표식은 칸 윗면에서 1mm 안에 있는 평면으로 새긴다.
            ring=[pad+Vector((r*math.cos(i*math.tau/32),.0206,r*math.sin(i*math.tau/32))) for r in [.13,.16] for i in range(32)]
            c.mesh('발사 받침 금속 띠',ring,[(i,(i+1)%32,(i+1)%32+32,i+32) for i in range(32)],gold)
            for dx in [-.09,.09]: c.box('발사 받침 표식',pad+Vector((dx,.0208,0)),(.025,.0002,.14),blue,.00003)


def downs(board):
    stone=c.material('moon.gully.stone',0x77848B,.9)
    pale=c.material('moon.gully.rim',0xABB6B4,.88)
    dark=c.material('moon.crater.dark',0x424F59,.96)
    grain(stone,27,.23)
    for index,route in enumerate(r for r in board['routes'] if not r['up']):
        path=[Vector(point(route['points'],i/48)) for i in range(49)]
        width=.76 if index==2 else .62 if index==4 else .53
        c.trough('회색 침식 골짜기',path,width,stone,pale)
        delta=path[-1]-path[0]; side=Vector((-delta.z,0,delta.x)).normalized()
        for i in range(7,44,9):
            c.ball('골짜기 옆 부서진 돌',path[i]+side*(width/2+.04)+Vector((0,-.07,0)),(.11,.09,.13),pale,1)
        for progress in [.26,.66]:
            p=Vector(point(route['points'],progress))
            c.cylinder('골짜기 바위 받침',p-Vector((0,.26,0)),.16,.36,stone,5,top=.10,bevel=.03)
        crater(path[0]-Vector((0,.045,0)),.20,pale,dark)


def props(board):
    white=c.material('moon.lander.white',0xDFE1D6,.45,.18)
    foil=c.material('moon.foil.gold',0xC9A25A,.36,.75)
    steel=c.material('moon.hardware.steel',0x9EAEB2,.29,.8)
    dark=c.material('moon.hardware.dark',0x354957,.62,.35)
    glass=c.material('moon.window.blue',0x294E69,.18,.48)
    solar=c.material('moon.solar.blue',0x244D70,.28,.45)
    rock=c.material('moon.regolith',0x798389,.95)
    grain(foil,13,.3)
    # 큰 착륙선은 다리·선실·안테나까지 분리된 윤곽을 만든다.
    center=Vector((-3.2,0,-5.8))
    c.cylinder('착륙선 하부',center+Vector((0,1.03,0)),.74,.85,foil,8,top=.61,bevel=.06)
    c.box('착륙선 선실',center+Vector((0,1.98,0)),(1.08,1.12,.99),white,.13)
    c.box('착륙선 정면 창',center+Vector((0,2.08,.515)),(.68,.36,.05),glass,.07)
    c.box('착륙선 뒷문',center+Vector((0,1.92,-.51)),(.61,.76,.05),dark,.06)
    c.cylinder('착륙선 지붕',center+Vector((0,2.61,0)),.60,.22,white,8,top=.43,bevel=.04)
    for dx in [-1,1]:
        for dz in [-1,1]:
            a=center+Vector((dx*.46,1.3,dz*.43)); b=center+Vector((dx*1.02,.12,dz*.88))
            c.rod('착륙 다리',a,b,.065,foil,12)
            c.rod('착륙 다리 보강',center+Vector((dx*.20,.65,dz*.20)),b,.034,steel,8)
            c.cylinder('착륙선 발판',b,.23,.09,foil,16)
    for y in [.45,.67,.89,1.11,1.33]: c.rod('선실 사다리',center+Vector((-.26,y,.60)),center+Vector((.26,y,.60)),.026,steel,8)
    c.rod('착륙선 안테나',center+Vector((.26,2.65,0)),center+Vector((.26,3.40,0)),.027,steel,8)
    c.ball('안테나 끝',center+Vector((.26,3.43,0)),(.09,.09,.09),white,2)
    dish=c.cylinder('통신 접시',center+Vector((-.27,2.93,.04)),.36,.13,white,24,top=.12)
    dish.rotation_euler.x=.48
    for x in [-1.15,.25]:
        y=1.32; z=-5.88; tilt=.38
        c.rod('태양전지 지지대',(x,.08,z),(x,y,z),.065,steel)
        panel=c.box('태양전지 틀',(x,y,z),(1.14,.09,1.32),white,.035); panel.rotation_euler.x=tilt
        for col in range(3):
            for row in range(4):
                dx=(col-1)*.34; dz=(row-1.5)*.29
                p=(x+dx,y-dz*math.sin(tilt)+.06*math.cos(tilt),z+dz*math.cos(tilt)+.06*math.sin(tilt))
                cell=c.box('태양전지 셀',p,(.31,.025,.26),solar,.006);cell.rotation_euler.x=tilt
    # 발사 철탑을 판 뒤 오른쪽에 두어 앞쪽 칸을 가리지 않는다.
    x=3.05; z=-5.85
    c.cylinder('로켓 발사 받침',(x,.12,z),.88,.24,dark,24,bevel=.045)
    c.cylinder('로켓 엔진',(x,.63,z),.28,.48,foil,20,top=.19,bevel=.025)
    c.cylinder('로켓 동체',(x,2.14,z),.35,2.55,white,24,bevel=.04)
    c.cylinder('로켓 금속 띠',(x,1.13,z),.365,.13,foil,24)
    c.cylinder('로켓 윗띠',(x,3.30,z),.365,.12,foil,24)
    c.cylinder('로켓 뾰족 머리',(x,3.78,z),.35,.76,white,24,top=0,bevel=.02)
    for angle in [0,math.pi/2,math.pi,3*math.pi/2]:
        side=Vector((math.cos(angle),0,math.sin(angle))); tangent=Vector((-math.sin(angle),0,math.cos(angle)))
        center=Vector((x,0,z)); a=center+side*.27+Vector((0,1.40,0)); b=center+side*.62+Vector((0,.70,0)); d=center+side*.27+Vector((0,.75,0))
        v=[p+tangent*s for s in [-.035,.035] for p in [a,b,d]]
        c.mesh('로켓 안정 날개',v,[(0,2,1),(3,4,5),(0,1,4,3),(1,2,5,4),(2,0,3,5)],foil,.012)
    for px in [4.30,5.20]:
        for pz in [-6.28,-5.45]: c.rod('철탑 세로 기둥',(px,.06,pz),(px,4.55,pz),.065,steel)
    for level in range(5):
        y=.15+level*.88
        for pz in [-6.28,-5.45]:
            c.rod('철탑 가로대',(4.30,y,pz),(5.20,y,pz),.045,foil)
            if level<4:
                c.rod('철탑 교차 보강',(4.30,y,pz),(5.20,y+.88,pz),.033,steel,8)
                c.rod('철탑 교차 보강',(5.20,y,pz),(4.30,y+.88,pz),.033,steel,8)
        if level in [1,3]: c.box('철탑 작업 발판',(4.75,y,-5.86),(1.1,.09,1.04),dark,.025)
    c.rod('로켓 급유 팔',(4.30,3.15,-5.85),(3.40,3.15,-5.85),.08,foil)
    # 탐사차와 두 줄 바퀴 자국은 판 옆을 따라 이어진다.
    rover=Vector((5.55,0,.0))
    c.box('탐사차 몸통',rover+Vector((0,.47,0)),(.64,.30,1.03),white,.07)
    for dx in [-.37,.37]:
        for dz in [-.40,0,.40]:
            wheel=c.cylinder('탐사차 바퀴',rover+Vector((dx,.24,dz)),.20,.15,dark,16,bevel=.025);wheel.rotation_euler.y=math.pi/2
            hub=c.cylinder('바퀴 축',rover+Vector((dx*1.18,.24,dz)),.085,.045,steel,12);hub.rotation_euler.y=math.pi/2
    c.rod('탐사차 카메라',rover+Vector((0,.62,-.27)),rover+Vector((0,1.19,-.27)),.033,steel)
    c.box('탐사차 눈',rover+Vector((0,1.22,-.27)),(.30,.15,.17),dark,.035)
    c.box('탐사차 전지',rover+Vector((0,.67,.20)),(.55,.055,.40),solar,.018)
    for i in range(15):
        z=.78+i*.25; curve=.1*math.sin(i*.2)
        for dx in [-.31,.31]: c.box('탐사차 바퀴 자국',(5.55+dx+curve,.035,z),(.18,.014,.095),dark,.012)
    for x,z in [(-5.5,.5),(-5.5,4.3),(5.55,4.8)]:
        c.ball('달 표면 바위',(x,.16,z),(.30,.25,.33),rock,1)
    for x in [-.5,.15,.8]: c.box('앞쪽 탐사 상자',(x,.16,5.48),(.45,.32,.40),white,.05)


def build():
    board=next(m for m in c.maps() if m['id']=='moon')
    base(board)
    cells(board)
    ups(board)
    downs(board)
    props(board)
