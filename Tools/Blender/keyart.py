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

for name in ['gym','ice','pool','workshop','moon']:
    c.reset(); __import__(name).build(); scene = setup(name=name)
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
