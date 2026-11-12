"""생성한 USDZ의 축·실제 메시·움직임 노드·파일 예산을 검사한다."""
import json
import sys
import unittest
from pathlib import Path
from pxr import Usd, UsdGeom

ROOT=Path(__file__).resolve().parents[2]
NAMES=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else ['tokens','gym','ice','pool','workshop','moon']
BOARDS={m['id']:m for m in json.loads((ROOT/'Tools/Blender/data/snakes-maps.json').read_text())['maps']}


class AssetTests(unittest.TestCase):
    def test_assets(self):
        folder=ROOT/'App/Resources/Snakes3D'
        token_stage=Usd.Stage.Open(str(folder/'tokens.usdz'))
        token_counts={}
        for prim in token_stage.Traverse():
            if prim.IsA(UsdGeom.Mesh):
                key=prim.GetParent().GetName()
                token_counts[key]=token_counts.get(key,0)+sum(n-2 for n in UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get())
        token_allowance=max(token_counts.values())*4
        for name in NAMES:
            with self.subTest(name=name):
                path=folder/f'{name}.usdz'
                self.assertTrue(path.exists(),f'{name} 모델이 있어야 한다.')
                stage=Usd.Stage.Open(str(path))
                self.assertEqual(UsdGeom.GetStageUpAxis(stage),'Y')
                self.assertAlmostEqual(UsdGeom.GetStageMetersPerUnit(stage),1)
                totals={'static':[0,0],'moving':[0,0]}
                nodes={p.GetName():p for p in stage.Traverse()}
                for prim in stage.Traverse():
                    if not prim.IsA(UsdGeom.Mesh): continue
                    ancestors=[]; parent=prim.GetParent()
                    while parent and not parent.IsPseudoRoot():
                        ancestors.append(parent.GetName()); parent=parent.GetParent()
                    moving=any(n.startswith(('lift_','gear_','wave_','token_')) for n in ancestors)
                    counts=UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get()
                    bucket=totals['moving' if moving else 'static']
                    bucket[0]+=sum(n-2 for n in counts); bucket[1]+=1
                self.assertGreater(sum(v[0] for v in totals.values()),0)
                self.assertLessEqual(totals['static'][0],150000)
                self.assertLessEqual(totals['static'][1],80)
                self.assertLessEqual(totals['moving'][0],12800 if name=='tokens' else 20000-token_allowance)
                self.assertLessEqual(totals['moving'][1],4 if name=='tokens' else 12)
                if name=='ice':
                    cache=UsdGeom.XformCache()
                    for route in BOARDS[name]['routes']:
                        if not route['up']: continue
                        key=f"lift_{route['from']}"
                        self.assertIn(key,nodes)
                        p=cache.GetLocalToWorldTransform(nodes[key]).ExtractTranslation()
                        self.assertLess(max(abs(a-b) for a,b in zip(p,route['rest'])),.001)
                if name=='workshop':
                    for index in range(3): self.assertIn(f'gear_{index}',nodes)
                if name=='pool':
                    rows=sorted({v['row'] for v in BOARDS[name]['cells'] if v['number'] in BOARDS[name]['water']})
                    for row in rows[::2]: self.assertIn(f'wave_{row}',nodes)
        self.assertLessEqual(sum(p.stat().st_size for p in folder.glob('*.usdz')),30*1024*1024)


suite=unittest.defaultTestLoader.loadTestsFromTestCase(AssetTests)
if not unittest.TextTestRunner().run(suite).wasSuccessful(): sys.exit(1)
