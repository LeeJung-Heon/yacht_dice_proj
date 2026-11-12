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
            # 숫자와 말의 중심을 비우고 앞 오른쪽에 낮은 분화구를 새긴다.
            crater((x+.31,y+.002,z+.31),.13,craterstone,dark)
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
            c.cylinder('발사 받침',pad,.17,.04,dark,16)
            c.ring('발사 받침 금속 테',pad+Vector((0,.024,0)),.145,.014,gold)
            for dx in [-.09,.09]: c.box('발사 받침 표식',pad+Vector((dx,.025,0)),(.025,.009,.14),blue,.003)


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


def build():
    board=next(m for m in c.maps() if m['id']=='moon')
    base(board)
    cells(board)
    ups(board)
    downs(board)
