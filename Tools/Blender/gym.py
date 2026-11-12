"""구름 정글짐을 고무 받침 위의 작은 놀이대로 만든다."""
import math
import random
import common as c
from curves import point
from mathutils import Vector


def base(board):
    soil=c.material('gym.soil.earth',0x926344,.96)
    strata=c.material('gym.soil.sand',0xBF9470,.95)
    dark=c.material('gym.soil.deep',0x634D3B,.96)
    turf=c.material('gym.base.rubber',0x74985E,.88)
    curb=c.material('gym.curb.stone',0xCFCCB2,.84)
    pebble=c.material('gym.soil.gravel',0xB6AB8E,.9)
    for y,h,w,d,mat in [(-1.12,.34,11.65,12.25,dark),(-.83,.28,11.78,12.38,strata),(-.45,.5,11.9,12.5,soil),(-.15,.13,11.98,12.58,turf)]:
        c.box('땅의 단면',(0,y,-.35),(w,h,d),mat,.13)
    rng=random.Random(122)
    for side in [-1,1]:
        for i in range(24):
            t=-5.5+i*.47
            for p in [(t,rng.uniform(-1.1,-.37),side*6.16-.35),(side*5.91,rng.uniform(-1.1,-.37),t-.35)]:
                c.ball('단면 속 자갈',p,(rng.uniform(.05,.13),rng.uniform(.04,.10),.065),pebble,1)
        for i in range(16):
            c.box('앞뒤 경계석',(-5.5+i*.73,.005,side*5.51-.15),(.68,.22,.19),curb,.04)
            c.box('양옆 경계석',(side*5.26,.005,-5.1+i*.69),(.18,.22,.63),curb,.035)
    green=c.material('gym.garden.green',0x527B47,.93)
    pale=c.material('gym.garden.leaf',0x8DA65E,.92)
    petal=c.material('gym.garden.flower',0xF2CD69,.6)
    for x,z in [(-5.55,-4.7),(-5.65,-2.7),(-5.65,0),(5.65,-4.8),(5.65,-2),(5.65,.3),(4.65,5.48),(-4.8,5.5),(1.4,5.5)]:
        for k in range(3):
            c.ball('가장자리 덤불',(x+(k-1)*.14,.10+k*.035,z),(.25,.24,.26),green if k%2 else pale,2)
        c.rod('꽃 줄기',(x,.1,z),(x,.43,z),.018,green,6)
        for k in range(5):
            a=k*math.tau/5
            c.ball('꽃잎',(x+math.cos(a)*.08,.44,z+math.sin(a)*.08),(.065,.035,.065),petal,1)


def cells(board):
    colors=[0xE7D8B3,0xA7BF88,0xE3D2A8,0xADC58E]
    tiles=[c.material(f'gym.tile.{i}',color,.88) for i,color in enumerate(colors)]
    from bake import grain
    for mat in tiles: grain(mat,scale=48,strength=.2)
    grout=c.material('gym.joint.dark',0x657256,.98)
    gold=c.material('gym.finish.gold',0xD4A744,.28,.4)
    for cell in board['cells']:
        n=cell['number']; x,y,z=cell['point']; checker=(cell['row']+cell['column'])%2
        c.box(f'칸 {n} 줄눈',(x,y/2-.04,z),(.99,y+.02,.99),grout,.025)
        mat=tiles[checker+2*((n*13)%5==0)]
        # 중앙은 엔진 높이를 지키고, 외곽 베벨과 옆면의 두께만 미세하게 달리한다.
        thickness=.075+(n%3)*.006
        c.box(f'칸 {n} 안전 매트',(x,y-thickness/2,z),(.94,thickness,.94),mat,.02+(n%3)*.003)
        if n==board['finish']:
            for dx,dz,sx,sz in [(0,.465,.97,.035),(0,-.465,.97,.035),(.465,0,.035,.9),(-.465,0,.035,.9)]:
                c.box('도착 칸 황금 테',(x+dx,y-.012,z+dz),(sx,.045,sz),gold,.008)
            c.ring('도착 표식',(x+.32,y+.008,z+.32),.08,.014,gold)


def ups(board):
    blue=c.material('gym.ladder.blue',board['palette']['up'],.34,.28)
    red=c.material('gym.frame.red',0xDC5136,.38,.22)
    cap=c.material('gym.joint.cream',0xF3E4BE,.38)
    rope=c.material('gym.rope.natural',0xCBB780,.89)
    steel=c.material('gym.bolt.steel',0xBCC6BD,.25,.7)
    for index,route in enumerate(r for r in board['routes'] if r['up']):
        path=[Vector(point(route['points'],i/40)) for i in range(41)]
        delta=path[-1]-path[0]; side=Vector((-delta.z,0,delta.x)).normalized()
        for sign in [-1,1]:
            rail=[p+side*sign*.27 for p in path]
            c.tube('분체도장 사다리 난간',rail,.055,blue,10)
            for p in [rail[0],rail[-1]]:
                c.ball('둥근 난간 마개',p,(.067,.067,.067),cap,1)
        steps=max(6,int(delta.length*(3 if index==2 else 3.8)))
        for i in range(steps+1):
            p=Vector(point(route['points'],i/steps))
            c.rod('그물 가로줄' if index==2 else '사다리 디딤봉',p-side*.27,p+side*.27,.022 if index==2 else .041,rope if index==2 else cap if index==3 else blue,8)
        if index==2:
            for offset in [-.14,0,.14]: c.tube('그물 세로줄',[p+side*offset for p in path],.019,rope,6)
        if index in [1,4]:
            for sign in [-1,1]:
                c.tube('구름사다리 위 손잡이',[p+side*sign*.27+Vector((0,.22*math.sin(i*math.pi/40),0)) for i,p in enumerate(path)],.035,red,8)
        for p in [path[0],path[-1]]:
            for sign in [-1,1]:
                foot=p+side*sign*.28-Vector((0,.10,0))
                c.box('사다리 고정 발',foot,(.17,.05,.19),red,.02)
                c.cylinder('발의 볼트',foot+Vector((0,.033,0)),.027,.035,steel,8,bevel=.004)
            c.tube('꼭대기 손잡이',[p+side*(.27*math.cos(a))+Vector((0,.22*math.sin(a),0)) for a in [j*math.pi/12 for j in range(13)]],.031,cap,8)


def downs(board):
    yellow=c.material('gym.slide.yellow',board['palette']['down'],.2,.04)
    lip=c.material('gym.slide.lip',0xFFDA63,.23)
    orange=c.material('gym.slide.orange',0xEE9739,.23)
    red=c.material('gym.frame.red',0xDC5136,.38,.22)
    rubber=c.material('gym.foot.rubber',0x405647,.95)
    for index,route in enumerate(r for r in board['routes'] if not r['up']):
        path=[Vector(point(route['points'],i/48)) for i in range(49)]
        if index==1:
            c.shell('불투명 튜브 미끄럼틀',[p+Vector((0,.28,0)) for p in path[3:-3]],.33,yellow)
            for end in [path[:5],path[-5:]]: c.trough('튜브 입구와 끝 받이',end,.62,orange,lip)
        else:
            width=.83 if index==0 else .60 if index==3 else .52
            c.trough('두 칸 폭 미끄럼틀' if index==0 else '물결 미끄럼틀',path,width,yellow,lip)
            if index==0: c.tube('두 좌석 가운데 구분',[p+Vector((0,.055,0)) for p in path],.025,orange,8)
            if index==3:
                for i in range(4,45,8): c.trough('색 플라스틱 이음',path[i:i+2],width,orange,orange)
        for progress in [.22,.60]:
            p=Vector(point(route['points'],progress)); bottom=Vector((p.x,max(-.03,p.y-.7),p.z))
            c.rod('미끄럼틀 지주',bottom,p-Vector((0,.12,0)),.07,red)
            c.cylinder('지주 고무 발',bottom,.12,.065,rubber,12)
        for p in [path[0],path[-1]]:
            c.box('미끄럼틀 발판',p-Vector((0,.08,0)),(.52,.06,.35),orange,.025)


def props(board):
    red=c.material("gym.frame.red",0xDC5136,0.36,0.15)
    blue=c.material("gym.ladder.blue",board["palette"]["up"],0.32,0.22)
    cream=c.material("gym.joint.cream",0xF3E4BE,0.4)
    yellow=c.material("gym.slide.yellow",board["palette"]["down"],0.28,0.08)
    rubber=c.material("gym.foot.rubber",0x405647,0.9)
    bark=c.material("gym.tree.bark",0x84654B,0.84)
    leaves=[c.material(f"gym.tree.leaves.{i}",col,0.88) for i,col in enumerate([0x6A946B,0x91AF79,0xB4C88A])]
    for x,z,scale in [(-5.35,-4.2,1.1),(-5.45,-1.7,0.72),(5.32,-4.9,1),(5.4,2.8,0.68)]:
        c.cylinder("나무 줄기",(x,0.65*scale,z),0.13*scale,1.3*scale,bark,16,top=0.09*scale)
        for i in range(3):
            a=i*math.tau/3
            c.rod("뿌리",(x,0.24,z),(x+math.cos(a)*0.3*scale,0.045,z+math.sin(a)*0.3*scale),0.065*scale,bark,10)
            c.ball("둥근 나뭇잎",(x+math.cos(a)*0.20*scale,(1.38+i*0.13)*scale,z+math.sin(a)*0.22*scale),(0.5*scale,0.57*scale,0.48*scale),leaves[i],3)
    for x in [-3.9,-2.2,-0.5]:
        for z in [-5.55,-5.05]:
            c.rod("빨간 놀이대 기둥",(x,0.55,z),(x,2.65,z),0.075,red,16)
            c.cylinder("놀이대 고무 발",(x,0.58,z),0.12,0.13,rubber,16)
            c.ball("기둥 끝마개",(x,2.65,z),(0.085,0.085,0.085),cream,2)
    for y in [1.15,1.85,2.65]:
        for z in [-5.55,-5.05]:
            c.rod("놀이대 가로 골조",(-3.9,y,z),(-0.5,y,z),0.06,red,16)
            for x in [-3.9,-2.2,-0.5]:
                c.ball("골조 이음",(x,y,z),(0.09,0.085,0.085),red,2)
                c.rod("골조 볼트",(x,y,z-0.09),(x,y,z+0.09),0.025,cream,8)
    for i in range(11):
        x=-3.9+i*0.34
        c.rod("구름사다리",(x,2.65,-5.55),(x,2.65,-5.05),0.044,blue)
    for x,width,color in [(-3.05,1.65,yellow),(-0.5,0.78,blue)]:
        c.box("놀이대 바닥",(x,1.80 if x< -1 else 2,-5.31),(width,0.13,0.68),color,0.045)
    for i in range(6):
        y=0.9+i*0.21
        c.rod("놀이대 사다리",(-0.78,y,-5.03),(-0.22,y,-5.03),0.035,cream)
    for i in range(6):
        x=-3.8+i*0.3
        c.rod("밧줄 세로",(x,0.82,-5.03),(x,1.75,-5.03),0.023,cream,8)
    for i in range(5):
        y=0.86+i*0.22
        c.rod("밧줄 가로",(-3.8,y,-5.03),(-2.3,y,-5.03),0.023,cream,8)
    keys=[[-0.5,2.05,-5.3],[0.3,1.8,-5.5],[1.1,0.95,-5.48],[1.9,0.73,-5.15]]
    c.trough("놀이대 미끄럼틀",[point(keys,i/48) for i in range(49)],0.6,yellow,yellow)
    for x in [2.7,4.4]:
        for z in [-5.52,-5.05]:
            c.rod("그네 A 지주",(x,0.4,z),(x,2.35,-5.3),0.068,blue,16)
            c.cylinder("그네 발",(x,0.45,z),0.11,0.1,rubber,16)
    c.rod("그네 가로대",(2.65,2.35,-5.3),(4.45,2.35,-5.3),0.08,blue,16)
    for x in [3.23,3.87]:
        c.rod("그네 줄",(x,2.31,-5.3),(x,1.02,-5.3),0.022,cream,8)
        c.ring("그네 연결",(x,2.32,-5.3),0.07,0.018,cream)
    c.box("그네 좌석",(3.55,1,-5.3),(0.85,0.10,0.4),red,0.035)
    for x in [-3.5,-2.5]:
        c.box("벤치 다리",(x,-0.04,5.26),(0.10,0.45,0.35),blue,0.03)
    for z in [5.1,5.3,5.5]:
        c.box("벤치 나무판",(-3,0.19,z),(1.5,0.10,0.16),bark,0.025)


def build():
    board=next(m for m in c.maps() if m["id"] == "gym")
    base(board)
    cells(board)
    ups(board)
    downs(board)
    props(board)
