"""공용 진입점을 거친 뱀주사위 재생성의 메시와 텍스처 일치를 검사한다."""
import hashlib
import json
import sys
import zipfile
from pathlib import Path
from pxr import Usd
root=Path(__file__).resolve().parents[2]
report={}
for name in ['tokens','gym','ice','pool','workshop','moon']:
    old=root/'build/blender/snakes-before'/f'{name}.usdz'
    new=root/'App/Resources/Snakes3D'/f'{name}.usdz'
    before_stage=Usd.Stage.Open(str(old))
    after_stage=Usd.Stage.Open(str(new))
    def contents(stage):
        result={}
        for prim in stage.Traverse():
            result[str(prim.GetPath())]={
                'type':str(prim.GetTypeName()),
                'attributes':{str(a.GetName()):(str(a.Get()),str(a.GetConnections()),str(a.GetTypeName()),str(a.GetVariability())) for a in prim.GetAttributes()},
                'relationships':{str(r.GetName()):str(r.GetTargets()) for r in prim.GetRelationships()}}
        return result
    before=contents(before_stage)
    after=contents(after_stage)
    differences=[p for p in set(before)|set(after) if before.get(p)!=after.get(p)]
    with zipfile.ZipFile(old) as a, zipfile.ZipFile(new) as b:
        textures={n:a.read(n)==b.read(n) for n in a.namelist() if n.endswith('.png')}
    report[name]={'usdEqual':before==after,'differentPrims':differences,'texturesEqual':all(textures.values()),
                  'fileEqual':old.read_bytes()==new.read_bytes(),
                  'sha256':hashlib.sha256(new.read_bytes()).hexdigest()}
(root/'build/blender/snakes-rebuild-comparison.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))
if not all(r['usdEqual'] and r['texturesEqual'] for r in report.values()): sys.exit(1)
