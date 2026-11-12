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


def build():
    board=next(m for m in c.maps() if m['id']=='ice')
    base(board)
    cells(board)
