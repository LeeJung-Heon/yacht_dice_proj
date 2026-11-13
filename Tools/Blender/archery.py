"""푸른 저녁 활터를 앱의 미터 좌표로 만든다."""
import common as c


def palette():
    return {name:c.material(name, value) for name,value in {
        'grass':0x314C48, 'soil':0x64594E, 'line':0xB8C5B5,
        'wood':0x6A4632, 'straw':0xBBA477, 'iron':0x65767C,
        'peach':0xF79F79, 'cream':0xE4E0CA, 'pine':0x23483D,
        'rock':0x485D65, 'roof':0x233A48, 'ridge':0x435B72}.items()}



def geometry():
    import json
    return json.loads((c.ROOT / 'Tools/Blender/data/archery.json').read_text())
