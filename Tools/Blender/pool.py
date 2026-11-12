"""파인 수조와 유약 타일로 밝은 물놀이장을 만든다."""
import math
from mathutils import Vector
import common as c
from bake import grain
from curves import point


def base(board):
    clay=c.material('pool.foundation.clay',0xBC8062,.86)
    cream=c.material('pool.coping.cream',0xF1E4BF,.61)
    aqua=c.material('pool.mosaic.aqua',0x3FADB5,.27,.08)
    pale=c.material('pool.mosaic.pale',0xBDE6D7,.34)
    c.box('수조 아래 테라코타',(0,-1.12,-.35),(11.9,.30,12.5),clay,.12)
    c.box('수조 몸체',(0,-.61,-.35),(12.0,.75,12.6),cream,.15)
    c.box('수조 윗턱',(0,-.13,-.35),(12.15,.20,12.75),cream,.09)
    for sign in [-1,1]:
        for i in range(24):
            c.box('수조 앞뒤 모자이크',(-5.7+i*.49,-.6,sign*6.32-.35),(.44,.35,.035),aqua if i%3 else pale,.008)
            c.box('수조 양옆 모자이크',(sign*6.02,-.6,-6.15+i*.50),(.035,.35,.45),pale if i%3 else aqua,.008)
        for i in range(20):
            c.box('배수 테두리',(sign*5.5,.035,-5.05+i*.54),(.38,.08,.49),pale,.022)
            c.box('앞뒤 테두리',(-5.1+i*.54,.035,sign*5.45),(.49,.08,.38),pale,.022)


def cells(board):
    cream=c.material('pool.tile.cream',0xF6EACB,.37)
    mint=c.material('pool.tile.mint',0xB8D9CF,.32)
    step=c.material('pool.tile.step',0xB5DECF,.3)
    grout=c.material('pool.joint.sand',0xBEBDA2,.84)
    water=c.material('pool.water.blue',0x299DB4,.13,.22)
    edge=c.material('pool.water.edge',0x277F9E,.24,.12)
    gold=c.material('pool.finish.gold',0xE6B64F,.25,.4)
    for mat in [cream,mint,step]: grain(mat,38,.06)
    grain(water,8,.16)
    for cell in board['cells']:
        n=cell['number']; x,y,z=cell['point']; wet=n in board['water']
        c.box('수조 또는 타일 바탕',(x,y/2-.10,z),(.995,y-.02,.995),edge if wet else grout,.02)
        if wet:
            c.box('디딤돌 사이 물',(x,y-.105,z),(1.0,.04,1.0),water,.008)
            c.box('디딤돌',(x,y-.055,z),(.72,.11,.72),step,.025)
            # 숫자 뒤와 왼쪽의 얇은 턱도 같은 높이에 두어 글리프가 물 위에 뜨지 않는다.
            c.box('숫자 뒤 받침',(x-.055,y-.035,z-.415),(.83,.07,.11),step,.009)
            c.box('숫자 왼쪽 받침',(x-.415,y-.035,z),(.11,.07,.72),step,.009)
        else:
            c.box('유약 타일',(x,y-.035,z),(.94,.07,.94),[cream,mint][(cell['row']+cell['column'])%2],.016+(n%3)*.003)
        if n==board['finish']:
            for dx,dz,sx,sz in [(0,.465,.97,.035),(0,-.465,.97,.035),(.465,0,.035,.9),(-.465,0,.035,.9)]: c.box('도착 칸 테',(x+dx,y-.012,z+dz),(sx,.04,sz),gold,.008)
    rows=sorted(set(cell['row'] for cell in board['cells'] if cell['number'] in board['water']))
    for row in rows:
        cells=[v for v in board['cells'] if v['row']==row]; y=cells[0]['point'][1]; z=cells[0]['point'][2]
        for sign in [-1,1]:
            c.box('수조 옆 물길',(sign*5.15,y-.11,z),(.35,.045,.995),water,.015)
            c.box('수조 바깥 턱',(sign*5.43,y-.03,z),(.19,.15,.96),cream,.035)


def ups(board):
    steel=c.material('pool.ladder.steel',0xC3CED1,.23,.8)
    aqua=c.material('pool.ladder.aqua',0x248C9B,.3,.18)
    cream=c.material('pool.coping.cream',0xF1E4BF,.61)
    for index,route in enumerate(r for r in board['routes'] if r['up']):
        path=[Vector(point(route['points'],i/40)) for i in range(41)]
        delta=path[-1]-path[0]; side=Vector((-delta.z,0,delta.x)).normalized()
        for sign in [-1,1]:
            c.tube('은색 사다리 난간',[p+side*sign*.26 for p in path],.047,steel,10)
            for p in [path[0],path[-1]]:
                c.cylinder('사다리 고정판',p+side*sign*.26-Vector((0,.1,0)),.10,.06,aqua,12)
        count=max(6,int(delta.length*3.8))
        for i in range(count+1):
            p=Vector(point(route['points'],i/count))
            c.rod('미끄럼 방지 디딤봉',p-side*.26,p+side*.26,.042 if index%2 else .032,aqua if index==3 else steel,8)
        for sign in [-1,1]:
            end=path[-1]+side*sign*.26
            c.tube('다이빙 손잡이',[end+Vector((0,.24*math.sin(j*math.pi/16),-.20*j/16)) for j in range(17)],.035,steel,8)
        if index in [1,4]:
            end=path[-1]
            c.box('다이빙 발판',end-Vector((0,.055,0)),(.55,.075,.42),aqua,.035)
            for dx in [-.19,0,.19]: c.box('발판 밝은 줄',end+Vector((dx,-.012,0)),(.035,.008,.32),cream,.003)


def downs(board):
    coral=c.material('pool.slide.coral',0xED7454,.2,.06)
    cream=c.material('pool.slide.cream',0xFFE6BD,.25)
    yellow=c.material('pool.slide.yellow',0xEFC34F,.24)
    steel=c.material('pool.ladder.steel',0xC3CED1,.23,.8)
    aqua=c.material('pool.ladder.aqua',0x248C9B,.3,.18)
    for index,route in enumerate(r for r in board['routes'] if not r['up']):
        path=[Vector(point(route['points'],i/48)) for i in range(49)]
        width=.78 if index==0 else .62 if index==3 else .54
        if index==1:
            c.shell('닫힌 워터슬라이드',[p+Vector((0,.28,0)) for p in path[5:-5]],.32,coral,16)
            for end in [path[:7],path[-7:]]: c.trough('튜브 입출구',end,.64,coral,cream)
        else:
            c.trough('산호색 워터슬라이드',path,width,coral,cream)
            if index==0: c.tube('두 줄 슬라이드 가운데',[p+Vector((0,.05,0)) for p in path],.027,yellow,8)
            if index==3:
                for i in range(8,42,9): c.trough('슬라이드 이음',path[i:i+2],width,yellow,yellow)
        for progress in [.2,.57,.8]:
            p=Vector(point(route['points'],progress)); bottom=p-Vector((0,.48,0))
            c.rod('물놀이장 슬라이드 지주',bottom,p-Vector((0,.10,0)),.063,steel)
            c.cylinder('슬라이드 발 고정',bottom,.13,.07,aqua,12)
        for p in [path[0],path[-1]]: c.box('슬라이드 끝 받이',p-Vector((0,.07,0)),(.59,.07,.35),coral,.035)


def build():
    board=next(m for m in c.maps() if m['id']=='pool')
    base(board)
    cells(board)
    ups(board)
    downs(board)
