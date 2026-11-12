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


def build():
    board=next(m for m in c.maps() if m['id']=='workshop')
    base(board)
    cells(board)
    ups(board)
    downs(board)
