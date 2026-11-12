"""받침·몸통·머리 실루엣이 다른 키 있는 말 네 개를 만든다."""
import math
import bpy
import common as c


def lathe(name,profile,mat,sides=48):
    vertices=[(r*math.cos(i*math.tau/sides),y,r*math.sin(i*math.tau/sides)) for r,y in profile for i in range(sides)]
    faces=[]
    for row in range(len(profile)-1):
        for i in range(sides):
            a=row*sides+i; b=row*sides+(i+1)%sides
            faces.append((a,b,b+sides,a+sides))
    faces.extend([tuple(reversed(range(sides))),tuple((len(profile)-1)*sides+i for i in range(sides))])
    obj=c.mesh(name,vertices,faces,mat)
    for face in obj.data.polygons: face.use_smooth=True
    return obj


def build():
    paint=c.material('token.seat',0xEEE8D8,0.22,0.18)
    for kind in ['circle','square','triangle','diamond']:
        before=set(bpy.context.scene.objects)
        lathe('광택 받침 테',[(.15,.008),(.174,.018),(.18,.035),(.18,.055),(.168,.071),(.145,.081),(.14,.10),(.12,.11)],paint)
        if kind=='circle':
            lathe('잘록한 몸통',[(.12,.10),(.10,.14),(.065,.22),(.08,.28),(.10,.30)],paint,32)
            c.ball('둥근 머리',(0,.395,0),(.13,.13,.13),paint,3)
        elif kind=='square':
            c.box('탑 몸통',(0,.245,0),(.21,.29,.21),paint,.025)
            c.box('탑 처마',(0,.375,0),(.27,.065,.27),paint,.015)
            for x in [-.095,.095]:
                for z in [-.095,.095]: c.box('탑 성가퀴',(x,.45,z),(.08,.12,.08),paint,.012)
        elif kind=='triangle':
            lathe('원뿔 몸통',[(.12,.10),(.075,.17),(.065,.24),(.10,.27)],paint,32)
            c.cylinder('세모 머리',(0,.39,0),.17,.26,paint,segments=3,top=.008,bevel=.012)
            c.cylinder('머리 아래 테',(0,.27,0),.175,.04,paint,segments=3,bevel=.01)
        else:
            lathe('보석 몸통',[(.12,.10),(.085,.14),(.06,.21),(.09,.26)],paint,32)
            profile=[(.05,.25),(.16,.36),(.16,.405),(.10,.48),(.045,.52)]
            vertices=[(r*math.cos(i*math.tau/4),y,r*math.sin(i*math.tau/4)) for r,y in profile for i in range(4)]
            faces=[]
            for row in range(len(profile)-1):
                for i in range(4):
                    a=row*4+i; b=row*4+(i+1)%4
                    faces.extend([(a,b,b+4),(a,b+4,a+4)])
            faces.extend([(3,2,1,0),(16,17,18,19)])
            c.mesh('깎은 마름모 보석',vertices,faces,paint)
        c.group_new('token.'+kind,(0,0,0),before)
