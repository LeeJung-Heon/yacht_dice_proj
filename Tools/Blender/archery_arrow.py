"""앱의 미터 좌표로 활쏘기 요소를 만든다."""
import math
import random
import bpy
import common as c
from bake import grain
from archery import palette


def build():
    m=palette()
    c.rod('shaft',(0,0,.065),(0,0,.72),.009,m['wood'])
    tip=c.cylinder('tip',(0,0,.04),.023,.08,m['iron'],top=0,bevel=0)
    tip.rotation_euler.x=-math.pi/2
    for i in range(3):
        a=i*math.tau/3
        points=[(r*math.cos(a),r*math.sin(a),z) for r,z in [(0,.5),(.065,.61),(.05,.71),(0,.69)]]
        c.mesh('feather',points,[(0,1,2,3)],m['peach' if i==0 else 'cream'])
    for x in [-.008,.008]: c.box('nock',(x,0,.745),(.006,.014,.035),m['cream'],.001)
    grain(m['wood'],80,.08,True)

