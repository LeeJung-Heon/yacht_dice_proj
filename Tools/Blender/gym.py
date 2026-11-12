"""구름 정글짐을 고무 받침 위의 작은 놀이대로 만든다."""
import math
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
