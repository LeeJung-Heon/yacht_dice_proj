"""사로 파일의 좌표·용량·이름 계약을 검사한다."""
from pathlib import Path
import sys
import unittest
import zipfile
import struct
import tempfile
import bpy
from pxr import Usd, UsdGeom
ROOT = Path(__file__).resolve().parents[2]

class Venues(unittest.TestCase):
    def test_snow_smoke_transparency(self):
        # Blender의 고정 알파가 USD에서 1로 바뀌어 연무가 불투명해지는 회귀를 잡는다.
        stage=Usd.Stage.Open(str(ROOT/'App/Resources/Archery3D/range-snow.usdz'))
        layers=[p.GetAttribute('inputs:opacity') for p in stage.Traverse()
                if 'glow_smoke_haze_' in str(p.GetPath()) and p.GetAttribute('inputs:opacity')]
        self.assertTrue(layers)
        for opacity in layers:
            self.assertGreater(opacity.Get(),0)
            self.assertLess(opacity.Get(),.5)

    def test_dusk_sky_colors(self):
        # 실제 USDZ에 실린 색을 확인해 보기 변환·감마 회귀를 잡는다.
        with tempfile.TemporaryDirectory() as directory:
            with zipfile.ZipFile(ROOT/'App/Resources/Archery3D/range-dusk.usdz') as archive:
                name=next(n for n in archive.namelist() if 'sky' in n and n.endswith('.png'))
                path=Path(directory)/'sky.png';path.write_bytes(archive.read(name))
            image=bpy.data.images.load(str(path));width,height=image.size
            for position,color in [(0,0xCFAD85),(.15,0xB37D79),(.36,0x6C576E),(.65,0x27334E),(1,0x142139)]:
                index=(round(position*(height-1))*width+width//2)*4
                for value,shift in zip(image.pixels[index:index+3],[16,8,0]):
                    self.assertAlmostEqual(value*255,(color>>shift)&255,delta=3)
            bpy.data.images.remove(image)

    def test_contract(self):
        folder = ROOT/'App/Resources/Archery3D'
        self.assertLessEqual(sum(p.stat().st_size for p in folder.iterdir() if p.is_file()), 34*1024**2)
        for venue in ['dusk','forest','snow','coast']:
            with self.subTest(venue=venue):
                path=folder/f'range-{venue}.usdz'
                self.assertTrue(path.exists())
                self.assertLessEqual(path.stat().st_size,8*1024**2)
                texture_bytes=1024*1024*4*4/3
                for asset in [path,folder/'target.usdz',folder/'arrow.usdz']:
                    with zipfile.ZipFile(asset) as archive:
                        for name in archive.namelist():
                            if name.endswith('.png'):
                                width,height=struct.unpack('>II',archive.read(name)[16:24])
                                texture_bytes+=width*height*4*4/3
                        if asset==path: self.assertTrue(any('sky' in n and n.endswith('.png') for n in archive.namelist()))
                self.assertLessEqual(texture_bytes,24*1024**2)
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
                        if 'ground_grass' in p.GetName(): self.assertLessEqual(abs(y),.005)
                        if abs(x)<=6 and -72<=z<=2: self.assertLessEqual(y,.15,str(p.GetPath()))
                self.assertGreaterEqual(triangles,90000);self.assertLessEqual(triangles,150000);self.assertLessEqual(draws,40)
                for suffix,limit in [('thumb',120000),('portrait',300000)]:
                    image=folder/f'{venue}-{suffix}.jpg'
                    self.assertTrue(image.exists());self.assertLessEqual(image.stat().st_size,limit)
                print(venue,triangles,draws,path.stat().st_size,texture_bytes)

if not unittest.TextTestRunner().run(unittest.defaultTestLoader.loadTestsFromTestCase(Venues)).wasSuccessful(): sys.exit(1)
