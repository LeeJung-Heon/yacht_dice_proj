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
            forward=Vector((delta.x,0,delta.z)).normalized()
            for sign in [-1,1]:
                c.tube('양옆 꼭대기 손잡이',[p+side*sign*.27+forward*(.12*math.cos(a))+Vector((0,.22*math.sin(a),0)) for a in [j*math.pi/12 for j in range(13)]],.031,cap,8)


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
    red=c.material('gym.frame.red',0xDC5136,.38,.22)
    blue=c.material('gym.ladder.blue',board['palette']['up'],.34,.28)
    yellow=c.material('gym.slide.yellow',board['palette']['down'],.2,.04)
    cream=c.material('gym.joint.cream',0xF3E4BE,.38)
    bark=c.material('gym.tree.bark',0x876044,.84)
    rope=c.material('gym.rope.natural',0xCBB780,.89)
    wood=c.material('gym.bench.wood',0xBB8B55,.76)
    from bake import grain
    grain(wood,scale=8,strength=.12,wood=True)
    leaves=[c.material(f'gym.tree.leaves.{i}',col,.9) for i,col in enumerate([0x6A946B,0x91AF79,0xB4C88A])]
    # 두 지붕을 연결한 큰 놀이탑은 판 뒤에서 대표 실루엣을 만든다.
    for x,y in [(-2.9,2.7),(-.8,2.15)]:
        z=-5.7
        for dx in [-.58,.58]:
            for dz in [-.47,.47]:
                c.rod('놀이탑 기둥',(x+dx,.02,z+dz),(x+dx,y+.85,z+dz),.085,red,12)
                c.cylinder('기둥 받침',(x+dx,.02,z+dz),.14,.15,blue,12)
        c.box('놀이탑 바닥',(x,y,z),(1.4,.16,1.16),blue,.045)
        vertices=[(x-.88,y+.85,z-.72),(x+.88,y+.85,z-.72),(x,y+1.50,z-.72),(x-.88,y+.85,z+.72),(x+.88,y+.85,z+.72),(x,y+1.50,z+.72)]
        c.mesh('박공지붕',vertices,[(0,1,2),(3,5,4),(0,3,4,1),(0,2,5,3),(1,4,5,2)],yellow,bevel=.035)
        for dz in [-.48,.48]:
            c.rod('난간 손잡이',(x-.58,y+.65,z+dz),(x+.58,y+.65,z+dz),.045,cream)
            for dx in [-.4,-.2,0,.2,.4]: c.rod('놀이탑 울타리',(x+dx,y+.1,z+dz),(x+dx,y+.63,z+dz),.022,blue,8)
    c.box('탑 사이 연결 다리',(-1.85,2.42,-5.7),(1.15,.13,.70),wood,.025)
    for z in [-6.08,-5.31]:
        c.rod('다리 난간',(-2.3,3.05,z),(-1.35,2.7,z),.045,red)
    for x in [-3.38,-3.14,-2.9,-2.66,-2.42]: c.rod('탑 그물 세로',(x,.2,-5.20),(x,2.62,-5.20),.022,rope,6)
    for i in range(9): c.rod('탑 그물 가로',(-3.45,.25+i*.27,-5.20),(-2.35,.25+i*.27,-5.20),.022,rope,6)
    keys=[[-.25,2.39,-5.65],[.55,2.15,-5.82],[1.1,1.10,-5.94],[2,.28,-5.65]]
    path=[Vector(point(keys,i/48)) for i in range(49)]
    c.shell('놀이탑 굽은 튜브',path,.41,yellow,20)
    c.trough('튜브 아래 받이',[p-Vector((0,.38,0)) for p in path[-7:]],.8,yellow,cream)
    for x,z,scale in [(-5.55,-4.8,1.15),(-5.7,-1.7,.72),(5.5,-5.4,1.15),(5.6,2.8,.65)]:
        c.cylinder('나무 줄기',(x,.58*scale,z),.12*scale,1.16*scale,bark,12,top=.08*scale)
        for i in range(3):
            a=i*math.tau/3
            c.ball('둥근 나뭇잎',(x+math.cos(a)*.22*scale,(1.3+i*.15)*scale,z+math.sin(a)*.22*scale),(.48*scale,.55*scale,.46*scale),leaves[i],2)
    # 앞쪽 소품은 낮게 두어 1행의 숫자와 말을 가리지 않는다.
    sand=c.material('gym.sand.fine',0xDCCA93,.98)
    c.box('모래놀이 테',(2.7,.005,5.43),(1.75,.18,.62),wood,.08)
    c.box('모래',(2.7,.07,5.43),(1.55,.07,.45),sand,.05)
    for x in [2.3,2.65,3.0]: c.cylinder('모래 성',(x,.17,5.45),.11,.18,sand,12,top=.085)
    c.rod('시소 중심',(-5.62,.1,1.7),(-5.62,.5,1.7),.12,blue)
    plank=c.box('시소 나무판',(-5.62,.51,1.7),(.38,.11,1.8),wood,.035); plank.rotation_euler.x=.12
    for z in [.95,2.45]:
        c.box('시소 좌석',(-5.62,.55,z),(.45,.12,.36),red,.04)
    for x in [-3.5,-2.5]: c.box('벤치 다리',(x,.03,5.4),(.10,.36,.38),blue,.025)
    for z in [5.2,5.4,5.6]: c.box('벤치 나무판',(-3,.22,z),(1.5,.10,.16),wood,.022)
    for x in [3.4,4.4]:
        c.rod('그네 뒤 지주',(x,.05,-6.2),(x,2.65,-5.75),.065,blue)
        c.rod('그네 앞 지주',(x,.05,-5.3),(x,2.65,-5.75),.065,blue)
    c.rod('그네 가로대',(3.32,2.65,-5.75),(4.48,2.65,-5.75),.075,blue)
    for x in [3.6,4.2]: c.rod('그네 줄',(x,2.6,-5.75),(x,.9,-5.75),.02,rope,8)
    c.box('그네 좌석',(3.9,.88,-5.75),(.78,.10,.4),red,.035)
    for x,z in [(5.55,-2.8),(-5.65,-3.6)]:
        c.rod('가로등 기둥',(x,.05,z),(x,1.9,z),.045,blue)
        c.ball('가로등 갓',(x,1.98,z),(.2,.16,.2),cream,2)
    spring=[(5.60+.12*math.cos(i*math.tau/10),.1+i*.012,.95+.12*math.sin(i*math.tau/10)) for i in range(41)]
    c.tube('스프링 놀이기구',spring,.027,blue,8)
    c.ball('스프링 말 몸통',(5.6,.65,.95),(.27,.18,.32),red,2)
    c.ball('스프링 말 머리',(5.6,.86,.70),(.15,.20,.13),yellow,2)
    for sign in [-1,1]:
        for z in [-4.5,-3.9,-3.3]: c.rod('둘레 울타리',(sign*5.84,.05,z),(sign*5.84,.64,z),.043,wood,8)
        for y in [.28,.52]: c.rod('울타리 가로대',(sign*5.84,y,-4.6),(sign*5.84,y,-3.2),.035,wood,8)


def build():
    board=next(m for m in c.maps() if m["id"] == "gym")
    base(board)
    cells(board)
    ups(board)
    downs(board)
    props(board)
