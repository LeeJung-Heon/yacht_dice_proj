"""사로 파일의 좌표·용량·이름 계약을 검사한다."""
from pathlib import Path
import sys
import unittest
from pxr import Usd, UsdGeom
ROOT = Path(__file__).resolve().parents[2]

class Venues(unittest.TestCase):
    def test_contract(self):
        folder = ROOT/'App/Resources/Archery3D'
        self.assertLessEqual(sum(p.stat().st_size for p in folder.iterdir() if p.is_file()), 32*1024**2)
        for venue in ['dusk','forest','snow','coast']:
            with self.subTest(venue=venue):
                path=folder/f'range-{venue}.usdz'
                self.assertTrue(path.exists())
                self.assertLessEqual(path.stat().st_size,7*1024**2)
                stage=Usd.Stage.Open(str(path)); cache=UsdGeom.XformCache()
                self.assertEqual(UsdGeom.GetStageUpAxis(stage),'Y')
                self.assertEqual(UsdGeom.GetStageMetersPerUnit(stage),1)
                socks=[p for p in stage.Traverse() if p.GetName().startswith('windsock_') and '__' not in p.GetName()]
                self.assertEqual(len(socks),6)
                triangles=draws=0
                for p in stage.Traverse():
                    if not p.IsA(UsdGeom.Mesh): continue
                    mesh=UsdGeom.Mesh(p)
                    if 'windsock_' not in str(p.GetPath()):
                        triangles+=sum(n-2 for n in mesh.GetFaceVertexCountsAttr().Get());draws+=1
                    for v in mesh.GetPointsAttr().Get():
                        x,y,z=cache.GetLocalToWorldTransform(p).Transform(v)
                        if abs(x)<=6 and -72<=z<=2: self.assertLessEqual(y,.15,str(p.GetPath()))
                self.assertLessEqual(triangles,150000);self.assertLessEqual(draws,40)
                for suffix,limit in [('thumb',120000),('portrait',300000)]:
                    image=folder/f'{venue}-{suffix}.jpg'
                    self.assertTrue(image.exists());self.assertLessEqual(image.stat().st_size,limit)
                print(venue,triangles,draws,path.stat().st_size)

if not unittest.TextTestRunner().run(unittest.defaultTestLoader.loadTestsFromTestCase(Venues)).wasSuccessful(): sys.exit(1)
