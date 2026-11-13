"""기존 장면을 세로 대표 그림과 투명 말 그림으로 렌더한다."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import common as c

OUT = c.ROOT / 'App/Resources/SnakesLoading'
OUT.mkdir(parents=True, exist_ok=True)

def setup(detail=False, name=None):
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 160 if detail else 720
    scene.render.resolution_y = 200 if detail else 1280
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = detail
    scene.world.use_nodes = True
    bg = scene.world.node_tree.nodes['Background']
    bg.inputs['Color'].default_value = (.64, .70, .70, 1)
    bg.inputs['Strength'].default_value = .6
    scene.view_settings.view_transform = 'AgX'
    for position, power, size in [((-7,15,8),1900,8),((8,6,-10),1100,7)]:
        data = bpy.data.lights.new('대표 그림 조명', 'AREA')
        data.energy = power; data.shape = 'DISK'; data.size = size
        obj = bpy.data.objects.new(data.name, data); scene.collection.objects.link(obj)
        obj.location = c.xyz(position)
        obj.rotation_euler = (-obj.location).to_track_quat('-Z','Y').to_euler()
    data = bpy.data.cameras.new('대표 그림 카메라')
    camera = bpy.data.objects.new(data.name, data); scene.collection.objects.link(camera)
    scene.camera = camera; data.type = 'ORTHO'
    data.ortho_scale = .75 if detail else 17.5
    target = c.xyz((0,.26,0) if detail else (0,0,-1.5))
    camera.location = c.xyz((1, .7, 3) if detail else (3,14,23))
    camera.rotation_euler = (target-camera.location).to_track_quat('-Z','Y').to_euler()
    if name == 'moon':
        data.ortho_scale = 23
        camera.location = c.xyz((0, 11, 26))
        camera.rotation_euler = (target-camera.location).to_track_quat('-Z','Y').to_euler()
    data.shift_y = 0 if detail else -.14
    return scene

def theme_backdrop(scene, name):
    """카메라 뒤 평면에 절차적 하늘·나무·우주를 그려 외부 자산 없이 렌더한다."""
    import numpy as np
    width, height = 540, 960
    y, x = np.mgrid[0:height, 0:width].astype(float)
    x /= width - 1; y /= height - 1
    colors = {
        'gym': ((.76, .90, .94), (.42, .69, .84)),
        'ice': ((.78, .88, .90), (.57, .74, .83)),
        'pool': ((.51, .80, .90), (.12, .49, .80)),
        'workshop': ((.12, .065, .034), (.23, .12, .057)),
        'moon': ((.04, .075, .14), (.025, .045, .09)),
    }
    bottom, top = map(np.array, colors[name])
    rgb = bottom + y[..., None] * (top - bottom)
    if name in ['gym', 'pool', 'ice']:
        clouds = np.zeros_like(x)
        for cx, cy, scale in [(.05,.84,1),(.87,.76,.85),(.60,.94,.6),(.30,.68,.6)]:
            for dx, dy, rx, ry in [(-.08,0,.09,.017),(0,.012,.085,.032),(.085,0,.075,.024),(.03,-.012,.14,.014)]:
                distance = ((x-cx-dx*scale)/(rx*scale))**2 + ((y-cy-dy*scale)/(ry*scale))**2
                puff = np.clip((1-distance) * (2 if name=='ice' else 9), 0, 1)
                clouds = np.maximum(clouds, puff)
        if name == 'ice':
            clouds = np.maximum(clouds*.35, .22+.14*np.sin(y*21+x*3))
        rgb = rgb*(1-clouds[...,None]*.88)+np.array([.97,.985,1])*clouds[...,None]*.88
    elif name == 'workshop':
        # 세로 판재의 틈과 물결 나뭇결, 위쪽 작업등의 따뜻한 빛을 더한다.
        grain = .94 + .06*np.sin(x*420+9*np.sin(y*6)) + .025*np.sin(x*1600+y*40)
        seams = np.mod(x*8, 1) < .018
        rgb *= grain[...,None]; rgb[seams] *= .42
        glow = np.exp(-(((x-.48)/.45)**2+((y-.91)/.32)**2))
        rgb += glow[...,None]*np.array([.24,.13,.045])
        lamp = ((x-.5)/.17)**2+((y-.965)/.008)**2 < 1
        rgb[lamp] = [1,.83,.48]
    else:
        rng = np.random.default_rng(731)
        for sx, sy, radius, light in zip(rng.random(150), rng.random(150), rng.uniform(.0005,.0017,150), rng.uniform(.3,1,150)):
            star = np.exp(-(((x-sx)/radius)**2+((y-sy)/(radius*width/height))**2)*.6)
            rgb += star[...,None]*np.array([.72,.83,1])*light
        # 구면의 경위도를 투영해 바다·대륙·구름과 가장자리 대기를 만든다.
        ex, ey = (x-.53)/.105, (y-.83)/(.105*width/height)
        radius = ex*ex+ey*ey; inside = radius<=1
        z = np.sqrt(np.maximum(0,1-radius))
        lon = np.degrees(np.arctan2(ex,z))+15
        lat = np.degrees(np.arcsin(np.clip(ey,-1,1)))
        land = np.zeros_like(x, dtype=bool)
        continents = [
            [(-17,36),(10,37),(33,30),(51,12),(39,-12),(31,-34),(18,-35),(10,-5),(-16,10)],
            [(-10,36),(-9,58),(10,71),(30,70),(40,55),(65,58),(100,50),(120,25),(105,0),(80,9),(70,25),(42,30),(30,43),(12,43)],
            [(-81,12),(-62,10),(-35,-5),(-48,-30),(-69,-55),(-75,-30)],
            [(-165,60),(-130,70),(-105,73),(-52,48),(-66,20),(-90,8),(-110,28)],
            [(113,-12),(140,-11),(154,-28),(132,-39),(114,-29)],
        ]
        for points in continents:
            mask=np.zeros_like(land)
            for (ax,ay),(bx,by) in zip(points,points[1:]+points[:1]):
                mask ^= ((ay>lat)!=(by>lat)) & (lon < (bx-ax)*(lat-ay)/(by-ay+1e-9)+ax)
            land |= mask
        earth=np.zeros_like(rgb)+[.035,.28,.57]
        earth[land]=[.25,.47,.30]
        desert=land & (lat>12) & (lat<32); earth[desert]=[.62,.57,.36]
        cloud=np.clip((np.sin(lon*.19+np.sin(lat*.12)*3)+np.sin(lat*.35-lon*.08)-1.1)*.65,0,.7)
        earth=earth*(1-cloud[...,None])+cloud[...,None]*.95
        shade=np.clip(.25+.75*(z*.82-ex*.4+ey*.3),.12,1)
        earth*=shade[...,None]
        rim=np.clip((radius-.82)/.18,0,1)*.45
        earth=earth*(1-rim[...,None])+np.array([.32,.64,.9])*rim[...,None]
        rgb[inside]=earth[inside]
    rgb=np.clip(rgb,0,1)
    linear=np.where(rgb<=.04045,rgb/12.92,((rgb+.055)/1.055)**2.4)
    pixels=np.concatenate([linear,np.ones((height,width,1))],axis=2).astype('float32')
    texture=bpy.data.images.new(f'{name} 테마 배경',width=width,height=height,float_buffer=True)
    texture.colorspace_settings.name = 'Linear Rec.709'
    texture.pixels.foreach_set(pixels.ravel()); texture.update()
    mat=bpy.data.materials.new(f'{name} 배경 발광'); mat.use_nodes=True
    nodes=mat.node_tree.nodes; nodes.clear()
    image=nodes.new('ShaderNodeTexImage'); image.image=texture
    emission=nodes.new('ShaderNodeEmission'); emission.inputs['Strength'].default_value=1.5
    output=nodes.new('ShaderNodeOutputMaterial')
    mat.node_tree.links.new(image.outputs['Color'],emission.inputs['Color'])
    mat.node_tree.links.new(emission.outputs[0],output.inputs['Surface'])
    frame=scene.camera.data.view_frame(scene=scene)
    left,right=min(v.x for v in frame),max(v.x for v in frame)
    bottom,top=min(v.y for v in frame),max(v.y for v in frame)
    mesh=bpy.data.meshes.new('테마 배경 평면')
    mesh.from_pydata([(left,bottom,-80),(right,bottom,-80),(right,top,-80),(left,top,-80)],[],[(0,1,2,3)])
    mesh.uv_layers.new()
    for uv,point in zip(mesh.uv_layers.active.data,[(0,0),(1,0),(1,1),(0,1)]): uv.uv=point
    obj=bpy.data.objects.new('테마 배경',mesh); scene.collection.objects.link(obj)
    obj.parent=scene.camera; obj.data.materials.append(mat)
    obj.visible_shadow=False


for name in ['gym','ice','pool','workshop','moon']:
    c.reset(); __import__(name).build(); scene = setup(name=name)
    theme_backdrop(scene, name)
    for obj in scene.objects:
        if obj.parent and obj.parent.name.startswith('wave.'):
            obj.hide_render = True
    scene.render.image_settings.file_format = 'JPEG'
    scene.render.image_settings.color_mode = 'RGB'
    scene.render.image_settings.quality = 85
    scene.render.filepath = str(OUT / f'snakes-loading-{name}.jpg')
    bpy.ops.render.render(write_still=True)
    assert Path(scene.render.filepath).stat().st_size <= 300_000

c.reset(); __import__('tokens').build(); scene = setup(True)
roots = [o for o in scene.objects if o.name.startswith('token.') and o.type == 'EMPTY']
for root in roots:
    for other in roots:
        for obj in other.children_recursive:
            obj.hide_render = other != root
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGBA'
    scene.render.filepath = str(OUT / f'snakes-loading-{root.name}.png')
    bpy.ops.render.render(write_still=True)
assert sum(p.stat().st_size for p in OUT.iterdir()) < 2_000_000
