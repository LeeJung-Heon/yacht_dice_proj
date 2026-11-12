"""채색 없이도 윤곽으로 구별하는 둥근 말 네 개를 만든다."""
import math
import bpy
import common as c


def contour(kind):
    if kind == "circle":
        return [(math.cos(i*math.tau/96),math.sin(i*math.tau/96)) for i in range(96)]
    n=3 if kind=="triangle" else 4
    phase=-math.pi/2 if kind=="triangle" else math.pi/4 if kind=="square" else 0
    vertices=[(math.cos(phase+i*math.tau/n),math.sin(phase+i*math.tau/n)) for i in range(n)]
    result=[]
    for i,v in enumerate(vertices):
        a,b=vertices[i-1],vertices[(i+1)%n]
        left=(v[0]*0.84+a[0]*0.16,v[1]*0.84+a[1]*0.16)
        right=(v[0]*0.84+b[0]*0.16,v[1]*0.84+b[1]*0.16)
        for j in range(96//n):
            t=j/(96//n-1)
            result.append(((1-t)**2*left[0]+2*t*(1-t)*v[0]+t*t*right[0],(1-t)**2*left[1]+2*t*(1-t)*v[1]+t*t*right[1]))
    return result


def build():
    ivory=c.material("token.seat",0xEEE8D8,0.28,0.14)
    for kind in ["circle","square","triangle","diamond"]:
        before=set(bpy.context.scene.objects)
        outline=contour(kind); n=len(outline)
        sx,sz=(0.29,0.235) if kind=="diamond" else (0.29,0.29) if kind=="triangle" else (0.27,0.27)
        profile=[(0.86,0.015),(0.96,0.025),(1,0.045),(1,0.15),(0.96,0.18),(0.88,0.19),(0.75,0.19),(0.72,0.175)]
        vertices=[(x*sx*r,y,z*sz*r) for r,y in profile for x,z in outline]
        faces=[]
        for ring in range(len(profile)-1):
            for j in range(n):
                a=ring*n+j;b=ring*n+(j+1)%n
                faces.append((a,b,b+n,a+n))
        faces.extend([tuple(reversed(range(n))),tuple((len(profile)-1)*n+j for j in range(n))])
        c.mesh(f"{kind}.body",vertices,faces,ivory)
        c.group_new(f"token.{kind}",(0,0,0),before)
