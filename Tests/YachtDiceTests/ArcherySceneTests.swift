import Testing
import Foundation
import RealityKit
import GameCore
@testable import YachtDice

@Suite("활쏘기 들판")
@MainActor
struct ArcherySceneTests {
    @Test("예상점은 화면에 투영되고 과녁 밖에서도 같은 위치를 가리킨다")
    func outsidePrediction() throws {
        let scene = ArcheryScene()
        let size = CGSize(width: 402, height: 520)
        for round in [1, 2, 3] {
            scene.setRound(round); scene.showAim()
            scene.showPrediction(.init(x: 0, y: 0))
            let center = try #require(scene.predictionPoint(in: size))
            #expect(abs(center.x - 201) < 0.1 && abs(center.y - 260) < 0.1)
            scene.showPrediction(.init(x: 700, y: 100))
            let outside = try #require(scene.predictionPoint(in: size))
            #expect(outside.x > center.x && outside.y < center.y)
            #expect(outside.x > scene.targetRect(in: size).maxX)
        }
        scene.showPrediction(nil)
        #expect(scene.predictionPoint(in: size) == nil)
        #expect(scene.predictionPoint(in: .zero) == nil)
    }

    @Test("과녁은 실제 반경과 라운드 거리에 놓인다")
    func distances() throws {
        let scene = ArcheryScene()
        let target = try #require(scene.root.findEntity(named: "target"))
        let face = try #require(scene.root.findEntity(named: "target.face"))
        for (round, z): (Int, Float) in [(1,-20), (2,-40), (3,-60), (4,-60)] {
            scene.setRound(round)
            #expect(target.position.z == z)
            #expect(target.position.y == 1.5)
        }
        #expect(abs(face.visualBounds(relativeTo: target).extents.x - 1.22) < 0.001)
    }

    @Test("화살은 탄착 좌표에 꽂히고 빗나가면 과녁에 남지 않는다")
    func impact() throws {
        let scene = ArcheryScene()
        scene.setRound(2)
        scene.showImpact(.init(x: 200, y: -100))
        let arrow = try #require(scene.root.findEntity(named: "arrow"))
        #expect(abs(arrow.position.x - 0.2) < 0.001)
        #expect(abs(arrow.position.y - 1.4) < 0.001)
        #expect(abs(arrow.position.z + 40) < 0.001)
        #expect(arrow.isEnabled)
        scene.showImpact(.init(x: 900, y: 0))
        #expect(!arrow.isEnabled)
        scene.showImpact(nil)
        #expect(!arrow.isEnabled)
    }

    @Test("카메라를 되돌리면 조준 시점이 복원되고 비행 좌표를 그대로 따른다")
    func camera() throws {
        let scene = ArcheryScene()
        scene.showAim()
        let aim = scene.camera.transform
        scene.follow(.init(step: 120, x: 100, y: 2300, z: 12_000, dx: 100, dy: -1000, dz: 30_000))
        let arrow = try #require(scene.root.findEntity(named: "arrow"))
        #expect(arrow.position == SIMD3<Float>(0.1, 2.3, -12))
        #expect(scene.camera.transform != aim)
        scene.showAim()
        #expect(scene.camera.transform == aim)
        #expect(!arrow.isEnabled)
    }

    @Test("장면에 파티클과 여러 그림자 광원이 없고 나무가 두 그루다")
    func lightweight() {
        let scene = ArcheryScene()
        func descendants(_ entity: Entity) -> [Entity] { [entity] + entity.children.flatMap { descendants($0) } }
        let all = descendants(scene.root)
        #expect(!all.contains { $0.components[ParticleEmitterComponent.self] != nil })
        #expect(all.filter { $0.components[DirectionalLightComponent.Shadow.self] != nil }.count <= 1)
        #expect(all.filter { $0.name.hasPrefix("tree.") }.count == 2)
        #expect(all.count < 100)
    }
}
