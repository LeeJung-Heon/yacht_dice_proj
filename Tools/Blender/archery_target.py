"""앱의 미터 좌표로 활쏘기 요소를 만든다."""
import math
import common as c
from bake import grain
from archery import palette, geometry


def build():
    m=palette()
    data=geometry()
    height=data["targetHeight"]
    radius=data["targetRadius"]
    body=c.cylinder('straw',(0,height,-.085),radius+.04,.26,m['straw'],segments=64,bevel=.012)
    body.rotation_euler.x=math.pi/2
    for x in [-.5,.5]:
        c.rod('leg',(x*1.35,.025,.25),(x,1.9,-.22),.055,m['wood'])
        c.rod('rear.leg',(x,.025,-.8),(x,1.7,-.22),.045,m['wood'])
    for y in [.38,.9]: c.box('brace',(0,y,-.18),(1.3,.09,.12),m['wood'])
    for x in [-.5,.5]:
        for y in [.38,.9]: c.ball('bolt',(x,y,-.10),(.025,.025,.012),m['iron'],1)
    c.box('backstop',(0,1.25,-.125),(4.4,2.5,.18),m['soil'],.06)
    for x in [-2.3,2.3]: c.box('backstop.post',(x,1.35,-.14),(.14,2.7,.14),m['wood'])
    for i in range(22):
        c.box('backstop.plank',(-2.1+i*.2,1.25,-.045),(.19,2.46,.12),m['wood'],.009)
    for row in range(8):
        z=-.18+row*.028
        c.tube('straw.binding',[(.681*math.cos(i*math.tau/64),height+.681*math.sin(i*math.tau/64),z) for i in range(65)],.006,m['cream'],4)
    __import__('archery_flag').build(m)
    grain(m['straw'],120,.18)
    grain(m['wood'],30,.15,True)
    grain(m['soil'],60,.12)

