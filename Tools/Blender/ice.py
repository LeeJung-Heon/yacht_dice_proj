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


def ups(board):
    red=c.material('ice.cabin.red',0xE35B46,.3,.18)
    dark=c.material('ice.cabin.window',0x214B61,.2,.45)
    steel=c.material('ice.cable.steel',0x78959F,.29,.75)
    snow=c.material('ice.snow',0xEEF5EC,.93)
    for index,route in enumerate(r for r in board['routes'] if r['up']):
        path=[Vector(point(route['points'],i/48)) for i in range(49)]
        c.tube('리프트 케이블',[p+Vector((0,.63,0)) for p in path],.024,steel,8)
        delta=path[-1]-path[0]
        side=Vector((-delta.z,0,delta.x)).normalized()
        for p in [path[0],path[-1]]:
            post=p+side*.55
            c.cylinder('지주 콘크리트 발',post-Vector((0,.15,0)),.16,.10,snow,12)
            c.rod('리프트 지주',post-Vector((0,.15,0)),post+Vector((0,.80,0)),.066,steel)
            c.rod('케이블 가로대',p-side*.28+Vector((0,.78,0)),post+Vector((0,.78,0)),.054,red)
            for dx in [-.18,.18]:
                wheel=c.cylinder('케이블 받침 도르래',p+Vector((dx,.69,0)),.09,.055,dark,12)
                wheel.rotation_euler.x=math.pi/2
            for dx in [-.1,.1]: c.cylinder('지주 발 볼트',post+Vector((dx,-.085,0)),.026,.035,steel,8,bevel=.004)
        rest=Vector(route['rest']); previous=set(c.bpy.context.scene.objects)
        c.box('빨간 객실 바닥',rest+Vector((0,.045,0)),(.56,.11,.48),red,.045)
        for dx in [-.26,.26]:
            c.box('객실 옆벽',rest+Vector((dx,.155,0)),(.04,.16,.48),red,.012)
        for dz in [-.22,.22]:
            c.box('객실 앞뒤 벽',rest+Vector((0,.155,dz)),(.48,.16,.04),red,.012)
        for y in [.245,.425]:
            for dx in [-.24,.24]:
                c.box('열린 창 옆 테',rest+Vector((dx,y,0)),(.024,.018,.42),dark,.006)
            for dz in [-.20,.20]:
                c.box('열린 창 앞뒤 테',rest+Vector((0,y,dz)),(.48,.018,.024),dark,.006)
        for dx in [-.24,.24]:
            for dz in [-.20,.20]: c.rod('객실 창틀',rest+Vector((dx,.2,dz)),rest+Vector((dx,.46,dz)),.022,red,8)
        c.box('객실 둥근 지붕',rest+Vector((0,.475,0)),(.59,.075,.51),red,.035)
        c.rod('객실 매다는 팔',rest+Vector((0,.51,0)),rest+Vector((0,.65,0)),.028,dark,8)
        # 경로 노드는 엔진의 0.48 지점, 객실 자식의 원점은 케이블에 매다는 점이다.
        c.group_new(f"cabin_{route['from']}",rest+Vector((0,.63,0)),previous)
        c.group_new(f"lift.{route['from']}",rest,previous)


def downs(board):
    blue=c.material('ice.chute.blue',0x6DC4DC,.18,.16)
    white=c.material('ice.chute.frost',0xD4F1EE,.34)
    deep=c.material('ice.glacier.deep',0x25556E,.42,.12)
    for index,route in enumerate(r for r in board['routes'] if not r['up']):
        path=[Vector(point(route['points'],i/48)) for i in range(49)]
        c.trough('얼음 홈',path,.64 if index in [1,3] else .52,blue,white)
        if index==2:
            # 짧은 얼음 지붕은 같은 홈을 따라 이어진다.
            c.shell('얼음 터널',[p+Vector((0,.29,0)) for p in path[14:28]],.32,blue,12)
        for i in [10,27,39]:
            p=path[i]
            c.cylinder('홈 아래 얼음 기둥',p-Vector((0,.28,0)),.12,.4,deep,5,top=.075,bevel=.025)
        for p in [path[0],path[-1]]:
            c.box('얼음 홈 끝 받이',p-Vector((0,.065,0)),(.60,.08,.32),white,.035)


def props(board):
    blue=c.material('ice.cliff.blue',0x64B2CB,.28,.10)
    pale=c.material('ice.cliff.pale',0x9AD6E2,.25,.12)
    deep=c.material('ice.cliff.shadow',0x245B77,.39,.08)
    snow=c.material('ice.snow',0xEEF5EC,.93)
    red=c.material('ice.cabin.red',0xE35B46,.3,.18)
    steel=c.material('ice.cable.steel',0x78959F,.29,.75)
    window=c.material('ice.cabin.window',0x214B61,.2,.45)
    # 열린 동굴의 안쪽 벽과 두께까지 만들어 회전해도 뒷면이 비지 않는다.
    x=-2.5; center=1.0; front=-5.35; back=-6.45
    for i in range(12):
        angles=[i*math.pi/12,(i+1)*math.pi/12]
        v=[(x+math.cos(a)*r,center+math.sin(a)*r,z) for z in [front,back] for r in [1.20,2.02] for a in angles]
        c.mesh('빙벽 동굴 아치',v,[(0,1,3,2),(4,6,7,5),(0,4,5,1),(2,3,7,6),(0,2,6,4),(1,5,7,3)],pale if i%3 else blue,.045)
        if i in [2,4,6,8,10]:
            a=sum(angles)/2
            c.ball('동굴 위 눈',(x+math.cos(a)*2.02,center+math.sin(a)*2.02+.03,-5.9),(.42,.13,.63),snow,2)
    for sign in [-1,1]:
        c.box('동굴 기둥',(x+sign*1.6,.5,-5.9),(.82,1.05,1.1),blue,.13)
    c.box('동굴 안 어둠',(x,1.0,-6.43),(2.45,1.9,.10),deep,.14)
    c.box('동굴 눈 바닥',(x,.1,-5.95),(2.5,.18,1.25),snow,.1)
    for i in range(7):
        px=x-.88+i*.29; top=2.1+math.sin(i*.7)*.15
        c.cylinder('동굴 고드름',(px,top-.20,-5.37),.065,.42,pale,5,top=0,bevel=.01).rotation_euler.x=math.pi
    for px,pz,h,r in [(-5.1,-5.7,3.8,.67),(-4.55,-6.05,3.5,.6),(-.2,-6.0,3.6,.58),(.45,-5.9,2.4,.50),(-5.55,-3.9,1.8,.45),(-5.65,-2.4,1.1,.36),(5.5,-5.6,2.2,.55)]:
        crystal=c.cylinder('깨진 빙벽 기둥',(px,h/2,pz),r,h,blue if h>3 else pale,5,top=r*.68,bevel=.045)
        for face in crystal.data.polygons: face.use_smooth=False
        c.cylinder('빙벽 눈 덮개',(px,h+.025,pz),r*.77,.14,snow,5,top=r*.63,bevel=.025)
        c.rod('빙벽의 밝은 결',(px-r*.4,.3,pz+r*.65),(px-r*.22,h-.3,pz+r*.65),.024,pale,5)
    # 큰 빨간 정류장과 옆 케이블이 산악 리프트의 윤곽을 만든다.
    sx=2.65; sz=-5.8; deck=2.65
    for dx in [-.90,.90]:
        for dz in [-.43,.43]:
            c.rod('정류장 지주',(sx+dx,.08,sz+dz),(sx+dx,3.05,sz+dz),.09,steel)
            c.cylinder('정류장 발',(sx+dx,.05,sz+dz),.17,.18,deep,12)
    c.box('정류장 바닥',(sx,deck,sz),(2.4,.18,1.25),red,.06)
    c.box('정류장 뒷벽',(sx,3.0,sz-.5),(2.05,.65,.10),red,.045)
    for dx in [-.60,0,.60]: c.box('정류장 창',(sx+dx,3.03,sz-.435),(.48,.35,.04),window,.035)
    c.box('정류장 눈 지붕',(sx,3.44,sz),(2.65,.20,1.5),snow,.09)
    for dz in [-.51,.51]:
        c.rod('정류장 난간',(sx-1.05,deck+.47,sz+dz),(sx+1.05,deck+.47,sz+dz),.035,red)
        for dx in [-.9,-.45,0,.45,.9]: c.rod('난간 기둥',(sx+dx,deck,sz+dz),(sx+dx,deck+.47,sz+dz),.025,steel,8)
    cable=[(3.55,3.12,-5.8),(4.35,2.8,-5.4),(5.45,1.5,-3.5)]
    c.tube('정류장 바깥 케이블',[point(cable,i/32) for i in range(33)],.032,steel,8)
    c.box('대기 객실',(5.1,1.28,-4.1),(.62,.55,.56),red,.07)
    c.box('대기 객실 창',(5.1,1.37,-3.806),(.48,.24,.04),window,.04)
    c.rod('대기 객실 팔',(5.1,1.55,-4.1),(5.1,2.0,-4.1),.035,steel)
    for side in [-1,1]:
        for z in [.0,1.4,2.8,4.2]:
            c.rod('눈길 경계 말뚝',(side*5.45,.05,z),(side*5.45,.55,z),.033,red,8)
        c.tube('눈길 경계 줄',[(side*5.45,.42,z) for z in [0,1.4,2.8,4.2]],.02,steel,6)
    for x in [-3.6,-2.4,2.8,4.2]:
        c.ball('앞쪽 낮은 눈',(x,.03,5.47),(.42,.14,.3),snow,2)
    for dx in [-.22,.22]: c.tube('구조 썰매 날',[(-.2+dx,.10,5.25),(-.2+dx,.08,5.75),(-.2+dx,.18,5.95)],.035,steel,8)
    c.box('구조 썰매',(-.2,.21,5.53),(.60,.12,.73),red,.06)


def build():
    board=next(m for m in c.maps() if m['id']=='ice')
    base(board)
    cells(board)
    ups(board)
    downs(board)
    props(board)
