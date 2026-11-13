import Foundation
import Testing
import RealityKit
import GameCore
@testable import YachtDice

@MainActor
struct ArcheryBlenderTests {
    init() async throws {
        await ArcheryFieldTextures.prepare()
        try await ArcheryAssets.prepare()
    }
    static let workspace = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func 모델_JSON은_실제_카메라와_엔진_수치에_일치한다() throws {
        func xyz(_ p: SIMD3<Float>) -> [Float] { [p.x,p.y,p.z] }
        let values: [String: Any] = [
            "distances": (1...3).map { Float(Archery.distance(round: $0)) / 1000 },
            "targetHeight": ArcheryScene.targetHeight,
            "launch": [0, ArcheryScene.targetHeight, 0],
            "targetRadius": ArcheryScene.targetRadius, "faceRadius": ArcheryScene.faceRadius,
            "aimEye": xyz(ArcheryScene.aimEye), "aimFOV": ArcheryScene.aimFieldOfView,
            "flightFOV": ArcheryScene.flightFieldOfView, "followBack": ArcheryScene.followBack,
            "followOffset": xyz(ArcheryScene.followOffset), "followAhead": ArcheryScene.followAhead,
            "impactBack": ArcheryScene.impactBack,
            "groundEye": xyz(ArcheryScene.groundEye), "groundFocus": xyz(ArcheryScene.groundFocus)
        ]
        let data = try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys, .prettyPrinted])
        let url = Self.workspace.appendingPathComponent("Tools/Blender/data/archery.json")
        if ProcessInfo.processInfo.environment["ARCHERY_EXPORT_JSON"] == "1" {
            try data.write(to: url, options: .atomic)
        }
        #expect(FileManager.default.fileExists(atPath: url.path))
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        #expect(try Data(contentsOf: url) == data)
    }

    @Test func 실제_모델은_예산과_축_계약을_지킨다() async throws {
        let folder = Self.workspace.appendingPathComponent("App/Resources/Archery3D")
        var total = SnakesAssetMetrics()
        var moving = SnakesAssetMetrics()
        for name in ["range-dusk", "target", "arrow"] {
            let url = folder.appendingPathComponent("\(name).usdz")
            #expect(FileManager.default.fileExists(atPath: url.path))
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let model = try await Entity(contentsOf: url)
            total.include(model)
            if name == "range-dusk" {
                let metric = SnakesAssetMetrics.measure(model)
                #expect(metric.triangles <= 150_000)
                #expect(metric.draws <= 40)
                for entity in SnakesBlenderAssetTests.meshes(model) {
                    for mesh in entity.model!.mesh.contents.models {
                        for part in mesh.parts {
                            for vertex in part.positions.elements {
                                let p = entity.convert(position: vertex, to: model)
                                if abs(p.x) <= 6 && (-72...2).contains(p.z) {
                                    #expect(p.y <= 0.15, "사로 안에 높은 정점이 있다: \(p)")
                                }
                                if entity.name.contains("cover_grass") {
                                    #expect(abs(p.x) >= 1 && p.y <= 0.09, "중앙 흙길을 비우고 풀을 짧게 유지해야 한다: \(p)")
                                }
                            }
                        }
                    }
                }
                for z: Float in [0,-10,-20,-40,-60,-72] {
                    for x: Float in [-10,-5,0,5,10] {
                        let heights = SnakesBlenderAssetTests.surfaceHeights(model, at: [x,0,z])
                        #expect(heights.contains { abs($0) <= 0.005 })
                    }
                }
                var windTriangles = 0
                for i in 0..<6 {
                    let sock = try #require(model.findEntity(named: "windsock_\(i)"))
                    moving.include(sock)
                    windTriangles += SnakesAssetMetrics.measure(sock).triangles
                    #expect(abs(sock.position(relativeTo: model).x) >= 6.5)
                }
                #expect((80_000...120_000).contains(metric.triangles - windTriangles))
            } else {
                if name == "target" {
                    // 파일의 자세 보관 노드는 실제 장면에 동시에 붙지 않는다.
                    var poseTriangles: [Int] = []
                    for i in 0..<12 {
                        let pose = try #require(model.findEntity(named: "flag_pose_\(i)"))
                        let metric = SnakesAssetMetrics.measure(pose)
                        #expect(metric.draws == 1)
                        poseTriangles.append(metric.triangles)
                        if i != 0 { pose.removeFromParent() }
                    }
                    #expect(Set(poseTriangles).count == 1 && poseTriangles[0] > 0)
                }
                moving.include(model)
            }
            #expect(model.position == .zero)
            #expect(abs(model.orientation.real) > 0.99999)
            if name == "target" {
                let bounds = model.visualBounds(relativeTo: model)
                #expect(bounds.min.y >= -0.005)
                for entity in SnakesBlenderAssetTests.meshes(model) {
                    for mesh in entity.model!.mesh.contents.models {
                        for part in mesh.parts {
                            for vertex in part.positions.elements {
                                let p = entity.convert(position: vertex, to: model)
                                if hypot(p.x, p.y - 1.5) <= 0.64 {
                                    #expect(p.z <= 0.046, "점수 면 앞쪽을 모델이 가린다: \(p)")
                                }
                            }
                        }
                    }
                }
            }
            if name == "arrow" {
                let bounds = model.visualBounds(relativeTo: model)
                #expect(abs(bounds.min.z) < 0.001)
                #expect(bounds.max.z > 0.7 && bounds.max.z < 0.81)
            }
        }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        #expect(files.contains { $0.lastPathComponent == "range-dusk.usdz" })
        let bytes = try files.reduce(0) { try $0 + $1.resourceValues(forKeys: [.fileSizeKey]).fileSize! }
        #expect(bytes <= 34 * 1024 * 1024)
        #expect(moving.triangles <= 15_000)
        #expect(moving.draws <= 12)
        #expect(total.textureBytes <= 24 * 1024 * 1024)
        print("활쏘기 실제 예산: \(total.triangles)삼각형, \(total.draws)호출, \(total.textureBytes)바이트")
    }

    @Test func 바람자루는_2D_바람과_같은_방향을_가리킨다() {
        let half = ArcheryScene.windsockRotation(wind: .init(x: 2000, z: 0), time: 0, reduceMotion: true).act(SIMD3<Float>(1,0,0))
        #expect(abs(half.x - sqrt(0.5)) < 0.001 && abs(half.y + sqrt(0.5)) < 0.001)
        let movingA = ArcheryScene.windsockRotation(wind: .init(x: 4000, z: 0), time: 0, reduceMotion: false)
        let movingB = ArcheryScene.windsockRotation(wind: .init(x: 4000, z: 0), time: 0.5, reduceMotion: false)
        #expect(simd_distance(movingA.vector, movingB.vector) > 0.001)
        for wind in [Archery.Wind(x: 4000, z: 0), .init(x: 0, z: 4000), .init(x: -3000, z: -4000), .init(x: 0, z: 0)] {
            let visual = ArcheryWindVisual(wind: wind, reduceMotion: true)
            let rotation = ArcheryScene.windsockRotation(wind: wind, time: 1, reduceMotion: true)
            let direction = rotation.act(SIMD3<Float>(1,0,0))
            if wind.x == 0 && wind.z == 0 {
                #expect(simd_distance(direction, [0,-1,0]) < 0.001)
            } else {
                let horizontal = simd_normalize(SIMD2<Float>(direction.x, direction.z))
                #expect(abs(horizontal.x - Float(visual.direction.dx)) < 0.001)
                #expect(abs(horizontal.y - Float(visual.direction.dy)) < 0.001)
                #expect(abs(direction.y) < 0.001)
            }
            let still = ArcheryScene.windsockRotation(wind: wind, time: 5, reduceMotion: true)
            #expect(simd_distance(still.vector, rotation.vector) < 0.001)
        }
    }

    @Test func 현재_과녁에는_그_라운드_거리만_표시한다() throws {
        let scene = ArcheryScene()
        for (round, meters) in [(1,20),(2,40),(3,60)] {
            scene.setRound(round)
            #expect(scene.root.findEntity(named: "target.distance.\(meters)") != nil)
            for distance in [20,40,60] {
                let marking = try #require(scene.root.findEntity(named: "distance.\(distance)"))
                #expect(marking.isEnabled == (distance == meters))
            }
            for other in [20,40,60] where other != meters {
                #expect(scene.root.findEntity(named: "target.distance.\(other)") == nil)
            }
            var moving = SnakesAssetMetrics()
            for name in ["target", "stand", "arrow"] + (0..<6).map({ "windsock.\($0)" }) {
                moving.include(try #require(scene.root.findEntity(named: name)))
            }
            #expect(moving.triangles <= 15_000)
            #expect(moving.draws <= 12)
            #expect(SnakesAssetMetrics.measure(scene.root).textureBytes <= 24 * 1024 * 1024)
        }
    }

    @Test func 깃발은_과녁과_이동하며_바람별_자세와_방향을_지킨다() throws {
        let scene = ArcheryScene()
        let flag = try #require(scene.root.findEntity(named: "flag") as? ModelEntity)
        for round in 1...3 {
            scene.setRound(round)
            #expect(abs(flag.position(relativeTo: scene.root).z + Float(round * 20) - 0.32) < 0.001)
            for wind in [Archery.Wind(x: 0, z: 0), .init(x: 1000, z: 2000), .init(x: -4000, z: 0), .init(x: 0, z: 4000)] {
                let speed = hypot(Double(wind.x), Double(wind.z)) / 1000
                let base = speed == 0 ? 0 : speed < 4 ? 4 : 8
                let frames = (0..<4).map { ArcheryScene.flagFrame(wind: wind, time: Double($0) * (base == 4 ? 0.18 : 0.11), reduceMotion: false) }
                #expect(Set(frames) == Set(base == 0 ? [0] : Array(base..<base+4)))
                #expect(ArcheryScene.flagFrame(wind: wind, time: 19, reduceMotion: true) == base)
                let direction = ArcheryScene.flagRotation(wind: wind).act(SIMD3<Float>(1,0,0))
                if speed > 0 {
                    let visual = ArcheryWindVisual(wind: wind, reduceMotion: true)
                    #expect(abs(direction.x - Float(visual.direction.dx)) < 0.001)
                    #expect(abs(direction.z - Float(visual.direction.dy)) < 0.001)
                }
                scene.setWind(wind, reduceMotion: true)
                let stillMesh = flag.model?.mesh
                let stillTransform = flag.transform
                scene.updateWind(deltaTime: 1)
                #expect(flag.model?.mesh === stillMesh)
                #expect(flag.transform == stillTransform)
                scene.setWind(wind, reduceMotion: false)
                for _ in 0..<4 {
                    scene.updateWind(deltaTime: base == 4 ? 0.18 : 0.11)
                    var moving = SnakesAssetMetrics()
                    for name in ["target", "stand", "arrow"] + (0..<6).map({ "windsock.\($0)" }) {
                        moving.include(try #require(scene.root.findEntity(named: name)))
                    }
                    #expect(moving.triangles <= 15_000 && moving.draws <= 12)
                }
            }
        }
        for i in 0..<12 { #expect(scene.root.findEntity(named: "flag_pose_\(i)") == nil) }
    }

    @Test func 축_표지는_미터_좌표와_일치한다() async throws {
        let url = Self.workspace.appendingPathComponent("Tools/Blender/data/archery-axis.usdz")
        #expect(FileManager.default.fileExists(atPath: url.path))
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let root = try await Entity(contentsOf: url)
        let points: [SIMD3<Float>] = [[0,0,0], [0,1.5,-20], [0,1.5,-60], [8,0,-40]]
        for (i,point) in points.enumerated() {
            let marker = try #require(root.findEntity(named: "marker_\(i)"))
            #expect(simd_distance(marker.position(relativeTo: root), point) < 0.001)
        }
    }
}
