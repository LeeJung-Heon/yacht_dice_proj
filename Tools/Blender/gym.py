"""구름 정글짐을 고무 받침 위의 작은 놀이대로 만든다."""
import common as c
from curves import point
from mathutils import Vector


def base(board):
    rubber=c.material("gym.base.rubber",board["palette"]["base"],0.83)
    rim=c.material("gym.base.rim",0x6B855D,0.7)
    dark=c.material("gym.foot.rubber",0x405647,0.9)
    steel=c.material("gym.bolt.steel",0xBBC4B4,0.3,0.6)
    c.box("고무 받침",(0,-0.59,0),(11.65,1.05,11.65),rubber,0.23)
    c.box("아랫단 테두리",(0,-1.1,0),(11.42,0.22,11.42),rim,0.10)
    c.box("윗단 테두리",(0,-0.1,0),(11.68,0.14,11.68),rim,0.06)
    for x in [-4.9,4.9]:
        for z in [-4.9,4.9]:
            c.cylinder("고무 발",(x,-1.24,z),0.4,0.2,dark,24,bevel=0.04)
    for sign in [-1,1]:
        for t in [-4,-2,0,2,4]:
            c.rod("앞뒤 고정 볼트",(t,-0.61,sign*5.78),(t,-0.61,sign*5.84),0.055,steel,8)
            c.rod("양옆 고정 볼트",(sign*5.78,-0.61,t),(sign*5.84,-0.61,t),0.055,steel,8)
    for x,z,r in [(-5.25,-4.1,0.57),(5.25,-4.6,0.58),(5.34,2.8,0.43),(-5.35,-1.5,0.4)]:
        c.cylinder("나무 고무 섬",(x,0.015,z),r,0.10,rim,24,bevel=0.03)


def cells(board):
    tiles=[c.material(f"gym.tile.{i}",color,0.68) for i,color in enumerate(board["palette"]["tiles"])]
    gold=c.material("gym.finish.gold",0xD4A744,0.32,0.35)
    for cell in board["cells"]:
        n=cell["number"]; x,y,z=cell["point"]
        top=y-0.04 if n==board["finish"] else y
        h=top+0.035
        c.box(f"칸 {n}",(x,top-h/2,z),(0.95,h,0.95),gold if n==board["finish"] else tiles[(cell["row"]+n)%2],0.035)
        if n==board["finish"]:
            c.box("도착 칸 윗면",(x,y-0.02,z),(0.86,0.04,0.86),tiles[0],0.016)
            c.ring("도착 표식",(x+0.32,y+0.004,z+0.32),0.06,0.008,gold)



def ups(board):
    blue=c.material("gym.ladder.blue",board["palette"]["up"],0.32,0.22)
    red=c.material("gym.frame.red",0xDC5136,0.36,0.15)
    cap=c.material("gym.joint.cream",0xF3E4BE,0.4)
    rubber=c.material("gym.foot.rubber",0x405647,0.9)
    for route in [r for r in board["routes"] if r["up"]]:
        path=[Vector(point(route["points"],i/48)) for i in range(49)]
        delta=path[-1]-path[0]
        side=Vector((-delta.z,0,delta.x)).normalized()
        for sign in [-1,1]:
            rail=[p+side*sign*0.22 for p in path]
            c.tube("청록 사다리 난간",rail,0.043,blue,10)
            for p in [rail[0],rail[-1]]:
                c.ball("난간 끝마개",p,(0.05,0.05,0.05),cap,1)
        steps=max(7,int(delta.length*4))
        for i in range(steps+1):
            p=Vector(point(route["points"],i/steps))
            c.rod("가로 발디딤 봉",p-side*0.22,p+side*0.22,0.034,blue)
            if i%3==0:
                for sign in [-1,1]:
                    c.ball("사다리 이음",p+side*sign*0.22,(0.052,0.045,0.052),cap,1)
        for p in [path[0],path[-1]]:
            c.box("낮은 진입 발판",p+Vector((0.13,-0.10,0.26)),(0.42,0.055,0.24),red,0.018)
            for sign in [-1,1]:
                top=p+side*sign*0.22
                bottom=Vector((top.x,max(-0.025,top.y-0.42),top.z))
                c.rod("놀이대 다리",bottom,top,0.045,red)
                c.cylinder("고무 받침",bottom,0.075,0.06,rubber,12)



def downs(board):
    yellow=c.material("gym.slide.yellow",board["palette"]["down"],0.28,0.08)
    lip=c.material("gym.slide.lip",0xF6CE60,0.3)
    red=c.material("gym.frame.red",0xDC5136,0.36,0.15)
    rubber=c.material("gym.foot.rubber",0x405647,0.9)
    for route in [r for r in board["routes"] if not r["up"]]:
        path=[Vector(point(route["points"],i/48)) for i in range(49)]
        c.trough("노란 미끄럼틀",path,0.52,yellow,lip)
        for progress in [0.22,0.6]:
            p=Vector(point(route["points"],progress))
            bottom=Vector((p.x,max(-0.025,p.y-0.65),p.z))
            c.rod("미끄럼틀 지주",bottom,p-Vector((0,0.11,0)),0.065,red)
            c.cylinder("지주 발",bottom,0.11,0.055,rubber,16)
            tangent=Vector(point(route["points"],progress+0.001))-Vector(point(route["points"],progress-0.001))
            side=Vector((-tangent.z,0,tangent.x)).normalized()
            c.rod("수로 받침",p-side*0.25-Vector((0,0.11,0)),p+side*0.25-Vector((0,0.11,0)),0.03,red)
        c.ring("미끄럼틀 입구",path[0]+Vector((0,-0.015,0)),0.13,0.016,lip)


def build():
    board=next(m for m in c.maps() if m["id"] == "gym")
    base(board)
    cells(board)
    ups(board)
    downs(board)
