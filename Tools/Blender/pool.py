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
        previous=set(c.bpy.context.scene.objects)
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
        if route['to']==5:
            # 넓은 출구에 네 말 받침 모양의 홈을 내어 합류 자리를 비운다.
            parts=set(c.bpy.context.scene.objects)-previous
            landing=Vector(next(cell['point'] for cell in board['cells'] if cell['number']==route['to']))
            for dx,dz in [(-.21,-.21),(.21,-.21),(-.21,.21),(.21,.21)]:
                cut=c.cylinder('말 받침 여유',landing+Vector((dx,.30,dz)),.19,.70,coral,24,bevel=0)
                for obj in sorted(parts,key=lambda item:item.name):
                    modifier=obj.modifiers.new('합류 자리 비우기','BOOLEAN')
                    modifier.operation='DIFFERENCE'; modifier.solver='EXACT'; modifier.object=cut
                    c.bpy.context.view_layer.objects.active=obj
                    c.bpy.ops.object.modifier_apply(modifier=modifier.name)
                c.bpy.data.objects.remove(cut,do_unlink=True)
            # 홈의 오목한 면을 먼저 나누어 읽는 쪽이 빈 공간을 다시 메우지 않게 한다.
            for obj in sorted(parts,key=lambda item:item.name):
                modifier=obj.modifiers.new('출구 홈 삼각화','TRIANGULATE')
                c.bpy.context.view_layer.objects.active=obj
                c.bpy.ops.object.modifier_apply(modifier=modifier.name)


def waves(board):
    aqua=c.material('pool.wave.aqua',0x64C9CC,.2,.10)
    foam=c.material('pool.wave.foam',0xD5FFF1,.28)
    rows=sorted({cell['row'] for cell in board['cells'] if cell['number'] in board['water']})
    for row in rows[::2]:
        cells=[v for v in board['cells'] if v['row'] in [row,row+1]]
        lower=next(v for v in cells if v['row']==row)
        rest=Vector((0,lower['point'][1]+.11,sum(v['point'][2] for v in cells)/len(cells)-.75))
        previous=set(c.bpy.context.scene.objects)
        for k in range(3):
            path=[rest+Vector((-5+i*.25,math.sin(i*.23)*.065,k*.17)) for i in range(41)]
            c.tube('물결 흰 포말',path,.038-k*.009,foam,8)
            if k==0:
                verts=[p+Vector((0,-.10*j,.13*j)) for p in path for j in [0,1]]
                c.mesh('물결 면',verts,[(i*2,i*2+1,i*2+3,i*2+2) for i in range(40)],aqua)
        c.group_new(f'wave.{row}',rest,previous)


def props(board):
    aqua=c.material('pool.ladder.aqua',0x248C9B,.3,.18)
    steel=c.material('pool.ladder.steel',0xC3CED1,.23,.8)
    coral=c.material('pool.slide.coral',0xED7454,.2,.06)
    cream=c.material('pool.slide.cream',0xFFE6BD,.25)
    yellow=c.material('pool.slide.yellow',0xEFC34F,.24)
    fabric=c.material('pool.canopy.fabric',0xFCF1D5,.8)
    water=c.material('pool.water.blue',0x299DB4,.13,.22)
    # 높은 탑의 두 층과 뒤쪽 회전 슬라이드가 큰 대표 조형을 만든다.
    x=-3.1; z=-5.8; deck=3.1
    for dx in [-.65,.65]:
        for dz in [-.48,.48]:
            c.rod('슬라이드 탑 기둥',(x+dx,.03,z+dz),(x+dx,4.0,z+dz),.09,aqua)
            c.cylinder('탑 바닥 고정',(x+dx,.03,z+dz),.16,.13,steel,12)
    for y in [1.55,deck]:
        c.box('탑 발판',(x,y,z),(1.62,.16,1.26),aqua,.045)
        for dz in [-.52,.52]:
            c.rod('탑 난간',(x-.7,y+.6,z+dz),(x+.7,y+.6,z+dz),.04,cream)
            for dx in [-.5,-.25,0,.25,.5]: c.rod('탑 난간 세로',(x+dx,y+.08,z+dz),(x+dx,y+.6,z+dz),.023,steel,8)
    for i in range(13): c.rod('탑 오르막 계단',(x-.43,.25+i*.22,z+.62),(x+.12,.25+i*.22,z+.62),.035,steel,8)
    for i in range(10):
        xa=x-.96+i*.192; xb=xa+.192
        ya=3.91+.35*math.sin(i*math.pi/10); yb=3.91+.35*math.sin((i+1)*math.pi/10)
        v=[(xx,yy-d,zz) for d in [0,.04] for xx,yy in [(xa,ya),(xb,yb)] for zz in [z-.83,z+.83]]
        c.mesh('줄무늬 곡면 차양',v,[(0,2,3,1),(4,5,7,6),(0,4,6,2),(1,3,7,5),(0,1,5,4),(2,6,7,3)],yellow if i%2 else fabric,.012)
    keys=[[-2.45,3.17,-5.8],[-1.4,2.9,-6.25],[.1,2.6,-6.3],[1.25,2.15,-5.65],[.55,1.5,-5.35],[-.35,1.0,-5.8],[1.2,.35,-5.95]]
    path=[Vector(point(keys,i/96)) for i in range(97)]
    c.trough('큰 회전 워터슬라이드',path,.82,coral,cream)
    for i in [18,43,66]:
        p=path[i]; c.rod('회전 슬라이드 받침',(p.x,.05,p.z),p-Vector((0,.12,0)),.085,aqua)
    c.box('뒤쪽 착수 수조',(1.6,.10,-5.95),(1.8,.19,1.1),cream,.09)
    c.box('착수 수조 물',(1.6,.21,-5.95),(1.58,.04,.89),water,.07)
    # 둥근 파라솔과 낮은 썬베드는 가장자리에서만 그늘을 만든다.
    for px,pz,h in [(5.55,-3.6,2.0),(-5.6,-2.4,1.85),(5.55,1.2,1.7)]:
        c.rod('파라솔 봉',(px,.05,pz),(px,h+.15,pz),.034,steel)
        c.cylinder('파라솔 받침',(px,.05,pz),.21,.10,cream,16)
        for i in range(12):
            a=i*math.tau/12; b=(i+1)*math.tau/12
            v=[(px,h+.25,pz),(px+.65*math.cos(a),h,pz+.65*math.sin(a)),(px+.65*math.cos(b),h,pz+.65*math.sin(b)),(px,h+.21,pz),(px+.65*math.cos(a),h-.04,pz+.65*math.sin(a)),(px+.65*math.cos(b),h-.04,pz+.65*math.sin(b))]
            c.mesh('파라솔 천',v,[(0,1,2),(3,5,4),(1,4,5,2),(0,3,4,1),(0,2,5,3)],coral if i%2 else fabric,.008)
    for px,pz in [(-3.8,5.45),(-2.4,5.45),(3.5,5.45)]:
        c.box('썬베드 틀',(px,.14,pz),(.62,.15,.86),cream,.04)
        c.box('썬베드 방석',(px,.24,pz),(.51,.10,.76),aqua,.04)
        c.box('접은 수건',(px,.31,pz-.24),(.40,.06,.17),fabric,.025)
    for px,pz in [(-5.55,.2),(5.6,3.6),(.3,5.5)]:
        c.ring('구명 튜브',(px,.15,pz),.25,.085,yellow)
    c.rod('샤워 기둥',(-5.55,.06,-4.6),(-5.55,2.05,-4.6),.045,steel)
    c.rod('샤워 가로 관',(-5.55,2.05,-4.6),(-5.25,2.05,-4.6),.045,steel)
    c.cylinder('샤워 머리',(-5.25,2,-4.6),.15,.07,steel,16)
    for px in [2.9,4.0]: c.rod('차양 작은 지주',(px,.05,-5.85),(px,2.5,-5.85),.055,aqua)
    c.box('작은 차양',(3.45,2.53,-5.85),(1.6,.12,1.25),fabric,.06)
    c.box('구조 의자',(3.45,1.2,-5.85),(.67,.17,.65),coral,.04)


def build():
    board=next(m for m in c.maps() if m['id']=='pool')
    base(board)
    cells(board)
    ups(board)
    downs(board)
    props(board)
    waves(board)
