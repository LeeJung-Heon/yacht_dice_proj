"""실제 내보낸 정점과 파일 계약으로 사로·축·예산 회귀를 검증한다."""
import sys
import unittest
from pathlib import Path
from pxr import Usd, UsdGeom

ROOT = Path(__file__).resolve().parents[2]

class ArcheryTests(unittest.TestCase):
    def test_assets(self):
        folder = ROOT / 'App/Resources/Archery3D'
        totals = {'static': [0, 0], 'moving': [0, 0]}
        for name in ['range', 'target', 'arrow']:
            path = folder / f'{name}.usdz'
            self.assertTrue(path.exists(), f'{name} 파일이 있어야 한다.')
            stage = Usd.Stage.Open(str(path))
            self.assertEqual(UsdGeom.GetStageUpAxis(stage), 'Y')
            self.assertEqual(UsdGeom.GetStageMetersPerUnit(stage), 1)
            cache = UsdGeom.XformCache()
            socks = [p for p in stage.Traverse() if p.GetName().startswith('windsock_') and '__' not in p.GetName()]
            if name == 'range': self.assertGreaterEqual(len(socks), 3)
            for prim in stage.Traverse():
                if not prim.IsA(UsdGeom.Mesh): continue
                moving = name != 'range' or 'windsock_' in str(prim.GetPath())
                count = totals['moving' if moving else 'static']
                mesh = UsdGeom.Mesh(prim)
                count[0] += sum(n - 2 for n in mesh.GetFaceVertexCountsAttr().Get())
                count[1] += 1
                matrix = cache.GetLocalToWorldTransform(prim)
                points = [matrix.Transform(p) for p in mesh.GetPointsAttr().Get()]
                if name == 'range':
                    for x,y,z in points:
                        if abs(x) <= 6 and -72 <= z <= 2:
                            self.assertLessEqual(y, .05, str(prim.GetPath()))
                        if 'ground' in prim.GetName() and abs(x) <= 10 and -72 <= z <= 2:
                            self.assertLessEqual(abs(y), .005)
                if name == 'arrow':
                    self.assertGreaterEqual(min(p[2] for p in points), -.001)
                    self.assertLessEqual(max(p[2] for p in points), .81)
        self.assertLessEqual(totals['static'][0], 150000)
        self.assertLessEqual(totals['static'][1], 40)
        self.assertLessEqual(totals['moving'][0], 15000)
        self.assertLessEqual(totals['moving'][1], 12)
        self.assertLessEqual(sum(p.stat().st_size for p in folder.glob('*')), 20*1024*1024)
        print(totals)

if not unittest.TextTestRunner().run(unittest.defaultTestLoader.loadTestsFromTestCase(ArcheryTests)).wasSuccessful():
    sys.exit(1)
