"""실제 내보낸 정점과 파일 계약으로 사로·축·예산 회귀를 검증한다."""
import sys
import unittest
import struct
import zipfile
from pathlib import Path
from pxr import Usd, UsdGeom

ROOT = Path(__file__).resolve().parents[2]

class ArcheryTests(unittest.TestCase):
    def test_soil_texture(self):
        path = ROOT / 'App/Resources/Archery3D/range-dusk.usdz'
        with zipfile.ZipFile(path) as archive:
            image = archive.read('textures/archery-soil.png')
            self.assertEqual(struct.unpack('>II', image[16:24]), (512,512))
        stage = Usd.Stage.Open(str(path))
        meshes = [p for p in stage.Traverse() if p.IsA(UsdGeom.Mesh) and 'cover_soil' in str(p.GetPath())]
        self.assertEqual(len(meshes), 1)
        uv = UsdGeom.PrimvarsAPI(meshes[0]).GetPrimvar('st').Get()
        self.assertGreater(max(p[1] for p in uv)-min(p[1] for p in uv), 18, '흙길 전체에 작은 표면 결을 반복해야 한다.')

    def test_flag_poses(self):
        stage = Usd.Stage.Open(str(ROOT / 'App/Resources/Archery3D/target.usdz'))
        cache = UsdGeom.XformCache()
        poses = []
        for i in range(12):
            roots = [p for p in stage.Traverse() if p.GetName() == f'flag_pose_{i}']
            self.assertEqual(len(roots), 1, '무풍·약풍·강풍마다 천 4자세가 있어야 한다.')
            meshes = [p for p in Usd.PrimRange(roots[0]) if p.IsA(UsdGeom.Mesh)]
            self.assertEqual(len(meshes), 1)
            mesh = UsdGeom.Mesh(meshes[0])
            points = [cache.GetLocalToWorldTransform(meshes[0]).Transform(p) for p in mesh.GetPointsAttr().Get()]
            self.assertLessEqual(max(p[1] for p in points), 2)
            self.assertGreater(min(p[0] for p in points), 2.5)
            poses.append([tuple(p) for p in points])
        self.assertEqual(len({str(p) for p in poses}), 12)
        self.assertLess(max(p[0] for p in poses[0]), max(p[0] for p in poses[8]))

    def test_lane_cover(self):
        stage = Usd.Stage.Open(str(ROOT / 'App/Resources/Archery3D/range-dusk.usdz'))
        cache = UsdGeom.XformCache()
        blades = 0
        edge_blades = 0
        for prim in stage.Traverse():
            self.assertNotIn('footprint', prim.GetName(), '발자국 모양 조각은 남기지 않는다.')
            if not prim.IsA(UsdGeom.Mesh) or 'cover_grass' not in prim.GetName(): continue
            mesh = UsdGeom.Mesh(prim)
            matrix = cache.GetLocalToWorldTransform(prim)
            points = [matrix.Transform(p) for p in mesh.GetPointsAttr().Get()]
            self.assertGreaterEqual(min(abs(p[0]) for p in points), 1, '사로 중앙 2m는 풀 없이 비워야 한다.')
            self.assertLessEqual(max(p[1] for p in points), .09, '풀은 9cm 이하로 짧아야 한다.')
            indices = mesh.GetFaceVertexIndicesAttr().Get()
            offset = 0
            for count in mesh.GetFaceVertexCountsAttr().Get():
                face = sorted((points[i] for i in indices[offset:offset+count]), key=lambda p: p[1])
                offset += count
                self.assertLessEqual((face[0]-face[1]).GetLength(), .025, '풀잎 밑동은 2.5cm 이하로 가늘어야 한다.')
                blades += 1
                x, _, z = face[0]
                edge = 1.15 + (2-z)*.55/77
                if -30 <= z <= 2 and abs(abs(x)-edge) < .32: edge_blades += 1
        self.assertGreater(blades, 0)
        self.assertGreater(edge_blades, 12000, '가까운 흙길 경계에 가는 풀이 띠를 이루어야 한다.')

    def test_assets(self):
        folder = ROOT / 'App/Resources/Archery3D'
        totals = {'static': [0, 0], 'moving': [0, 0]}
        for name in ['range-dusk', 'target', 'arrow']:
            path = folder / f'{name}.usdz'
            self.assertTrue(path.exists(), f'{name} 파일이 있어야 한다.')
            stage = Usd.Stage.Open(str(path))
            self.assertEqual(UsdGeom.GetStageUpAxis(stage), 'Y')
            self.assertEqual(UsdGeom.GetStageMetersPerUnit(stage), 1)
            cache = UsdGeom.XformCache()
            backstop_depths = []
            socks = [p for p in stage.Traverse() if p.GetName().startswith('windsock_') and '__' not in p.GetName()]
            if name == 'range-dusk': self.assertGreaterEqual(len(socks), 3)
            for prim in stage.Traverse():
                if not prim.IsA(UsdGeom.Mesh): continue
                moving = name != 'range-dusk' or 'windsock_' in str(prim.GetPath())
                count = totals['moving' if moving else 'static']
                mesh = UsdGeom.Mesh(prim)
                # 앱은 자세 보관 노드를 제거하고 같은 면 수의 천 한 장만 장면에 붙인다.
                pose_library = 'flag_pose_' in str(prim.GetPath())
                if not pose_library or '/flag_pose_0/' in str(prim.GetPath()):
                    count[0] += sum(n - 2 for n in mesh.GetFaceVertexCountsAttr().Get())
                    count[1] += 1
                matrix = cache.GetLocalToWorldTransform(prim)
                points = [matrix.Transform(p) for p in mesh.GetPointsAttr().Get()]
                if name == 'target':
                    indices=mesh.GetFaceVertexIndicesAttr().Get()
                    offset=0
                    for count in mesh.GetFaceVertexCountsAttr().Get():
                        face=indices[offset:offset+count]; offset+=count
                        for j in range(1,count-1):
                            a,b,c=[points[k] for k in [face[0],face[j],face[j+1]]]
                            denominator=(b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1])
                            if abs(denominator)<1e-9: continue
                            u=((b[1]-c[1])*(1.5-c[0])+(c[0]-b[0])*(1.5-c[1]))/denominator
                            v=((c[1]-a[1])*(1.5-c[0])+(a[0]-c[0])*(1.5-c[1]))/denominator
                            if min(u,v,1-u-v)>=-1e-6: backstop_depths.append(u*a[2]+v*b[2]+(1-u-v)*c[2])
                if name == 'range-dusk':
                    for x,y,z in points:
                        if abs(x) <= 6 and -72 <= z <= 2:
                            self.assertLessEqual(y, .15, str(prim.GetPath()))
                        if 'ground' in prim.GetName() and abs(x) <= 10 and -72 <= z <= 2:
                            self.assertLessEqual(abs(y), .005)
                if name == 'arrow':
                    self.assertGreaterEqual(min(p[2] for p in points), -.001)
                    self.assertLessEqual(max(p[2] for p in points), .81)
            if name == 'target':
                self.assertTrue(backstop_depths)
                self.assertLessEqual(min(backstop_depths), 0)
                self.assertGreaterEqual(max(backstop_depths), 0, '빗나간 화살의 촉이 방어벽에 닿아야 한다.')
        self.assertGreaterEqual(totals['static'][0], 80000)
        self.assertLessEqual(totals['static'][0], 120000)
        self.assertLessEqual(totals['static'][1], 40)
        self.assertLessEqual(totals['moving'][0], 15000)
        self.assertLessEqual(totals['moving'][1], 12)
        self.assertLessEqual(sum(p.stat().st_size for p in folder.glob('*')), 32*1024*1024)
        print(totals)

if not unittest.TextTestRunner().run(unittest.defaultTestLoader.loadTestsFromTestCase(ArcheryTests)).wasSuccessful():
    sys.exit(1)
