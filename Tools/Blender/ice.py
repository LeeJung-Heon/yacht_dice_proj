"""눈 덮인 빙하의 단면과 맑은 빙판을 만든다."""
import math
import random
from mathutils import Vector
import common as c
from bake import grain
from curves import point


def base(board):
    deep=c.material('ice.glacier.deep',0x25556E,.42,.12)
    blue=c.material('ice.glacier.blue',0x408EA9,.28,.12)
    pale=c.material('ice.glacier.pale',0x8DCEDE,.22,.16)
    snow=c.material('ice.snow',0xEEF5EC,.93)
    grain(snow,32,.16)
    rng=random.Random(214)
    outline=[]
    for side in range(4):
        angle=side*math.pi/2
        for i in range(10):
            x=-5.9+i*1.18; z=-5.9-rng.uniform(0,.24)
            outline.append((x*math.cos(angle)-z*math.sin(angle),x*math.sin(angle)+z*math.cos(angle)-.25))
    for bottom,top,scale,mat in [(-1.3,-.88,.96,deep),(-.94,-.32,1,blue),(-.36,-.02,1.01,pale),(-.07,.025,1.025,snow)]:
        vertices=[(x*scale,y,z*scale) for y in [bottom,top] for x,z in outline]
        count=len(outline); faces=[tuple(reversed(range(count))),tuple(range(count,2*count))]
        faces += [(i,(i+1)%count,(i+1)%count+count,i+count) for i in range(count)]
        c.mesh('빙하의 층',vertices,faces,mat,bevel=.035)
    for i in range(22):
        x=-5.65+i*.54
        h=.35+(i*7%5)*.12
        obj=c.cylinder('앞면 깨진 얼음',(x,-.70,5.66),.26,h,pale if i%3 else blue,5,top=.13,bevel=.035)
        obj.rotation_euler.y=(i%3-1)*.15
    for side in [-1,1]:
        for i in range(9):
            c.ball('가장자리 눈 더미',(side*5.6,.10,-4.8+i*1.15),(.42,.15,.5),snow,2)


def cells(board):
    dark=c.material('ice.joint.blue',0x3B839E,.42)
    tiles=[c.material('ice.tile.frost',0xC4E4E8,.34,.06),c.material('ice.tile.blue',0x91C7D5,.28,.10)]
    frozen=c.material('ice.tile.frozen',0xE3F4F4,.12,.18)
    edge=c.material('ice.edge.cyan',0x6CC4DB,.22,.12)
    arrow=c.material('ice.arrow.blue',0x3588AE,.32)
    gold=c.material('ice.finish.gold',0xDCB65F,.28,.5)
    for mat in tiles: grain(mat,24,.075)
    grain(frozen,14,.045)
    for cell in board['cells']:
        n=cell['number']; x,y,z=cell['point']; icy=n in board['ice']
        c.box('빙판 줄눈',(x,y/2-.025,z),(.99,y+.03,.99),dark,.035)
        c.box('칸의 얼음 단면',(x,y-.07,z),(.955,.13,.955),edge if icy else tiles[0],.026)
        c.box('평평한 서리 윗면',(x,y-.025,z),(.94,.05,.94),frozen if icy else tiles[(cell['row']+cell['column'])%2],.012+(n%3)*.002)
        if icy:
            # 화살표는 숫자 앞의 가장자리에 얇게 새겨 서는 면의 높이를 지킨다.
            for dx in [-.12,.12]:
                v=[(x+dx-.075,y+.001,z+.42),(x+dx,y+.001,z+.31),(x+dx+.075,y+.001,z+.42),(x+dx+.04,y+.001,z+.42),(x+dx,y+.001,z+.36),(x+dx-.04,y+.001,z+.42)]
                c.mesh('빙판 이중 화살표',v,[(0,1,4,5),(1,2,3,4)],arrow)
        if n==board['finish']:
            for dx,dz,sx,sz in [(0,.465,.97,.035),(0,-.465,.97,.035),(.465,0,.035,.9),(-.465,0,.035,.9)]:
                c.box('도착 칸 테',(x+dx,y-.012,z+dz),(sx,.04,sz),gold,.008)


def ups(board):
    red=c.material('ice.cabin.red',0xE35B46,.3,.18)
    dark=c.material('ice.cabin.window',0x214B61,.2,.45)
    steel=c.material('ice.cable.steel',0x78959F,.29,.75)
    snow=c.material('ice.snow',0xEEF5EC,.93)
    for index,route in enumerate(r for r in board['routes'] if r['up']):
        path=[Vector(point(route['points'],i/48)) for i in range(49)]
        c.tube('리프트 케이블',[p+Vector((0,.63,0)) for p in path],.024,steel,8)
        for p in [path[0],path[-1]]:
            c.cylinder('지주 콘크리트 발',p-Vector((0,.15,0)),.16,.10,snow,12)
            c.rod('리프트 지주',p-Vector((0,.15,0)),p+Vector((0,.80,0)),.066,steel)
            c.rod('케이블 가로대',p+Vector((-.28,.78,0)),p+Vector((.28,.78,0)),.054,red)
            for dx in [-.18,.18]:
                wheel=c.cylinder('케이블 받침 도르래',p+Vector((dx,.69,0)),.09,.055,dark,12)
                wheel.rotation_euler.x=math.pi/2
            for dx in [-.1,.1]: c.cylinder('지주 발 볼트',p+Vector((dx,-.085,0)),.026,.035,steel,8,bevel=.004)
        rest=Vector(route['rest']); previous=set(c.bpy.context.scene.objects)
        c.box('빨간 객실 바닥',rest+Vector((0,.045,0)),(.56,.11,.48),red,.045)
        c.box('객실 아래 몸통',rest+Vector((0,.155,0)),(.56,.16,.48),red,.04)
        c.box('객실 짙은 유리',rest+Vector((0,.335,0)),(.50,.23,.43),dark,.045)
        for dx in [-.24,.24]:
            for dz in [-.20,.20]: c.rod('객실 창틀',rest+Vector((dx,.2,dz)),rest+Vector((dx,.46,dz)),.022,red,8)
        c.box('객실 둥근 지붕',rest+Vector((0,.475,0)),(.59,.075,.51),red,.035)
        c.rod('객실 매다는 팔',rest+Vector((0,.51,0)),rest+Vector((0,.65,0)),.028,dark,8)
        # 경로 노드는 엔진의 0.48 지점, 객실 자식의 원점은 케이블에 매다는 점이다.
        c.group_new(f"cabin_{route['from']}",rest+Vector((0,.63,0)),previous)
        c.group_new(f"lift.{route['from']}",rest,previous)


def downs(board):
    blue=c.material('ice.chute.blue',0x6DC4DC,.18,.16)
    white=c.material('ice.chute.frost',0xD4F1EE,.34)
    deep=c.material('ice.glacier.deep',0x25556E,.42,.12)
    for index,route in enumerate(r for r in board['routes'] if not r['up']):
        path=[Vector(point(route['points'],i/48)) for i in range(49)]
        c.trough('얼음 홈',path,.64 if index in [1,3] else .52,blue,white)
        if index==2:
            # 짧은 얼음 지붕은 같은 홈을 따라 이어진다.
            c.shell('얼음 터널',[p+Vector((0,.29,0)) for p in path[14:28]],.32,blue,12)
        for i in [10,27,39]:
            p=path[i]
            c.cylinder('홈 아래 얼음 기둥',p-Vector((0,.28,0)),.12,.4,deep,5,top=.075,bevel=.025)
        for p in [path[0],path[-1]]:
            c.box('얼음 홈 끝 받이',p-Vector((0,.065,0)),(.60,.08,.32),white,.035)


def build():
    board=next(m for m in c.maps() if m['id']=='ice')
    base(board)
    cells(board)
    ups(board)
    downs(board)
