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


def build():
    board=next(m for m in c.maps() if m['id']=='pool')
    base(board)
    cells(board)
