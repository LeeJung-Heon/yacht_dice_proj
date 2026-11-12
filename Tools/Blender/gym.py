"""구름 정글짐을 고무 받침 위의 작은 놀이대로 만든다."""
import common as c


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


def build():
    board=next(m for m in c.maps() if m["id"] == "gym")
    base(board)
