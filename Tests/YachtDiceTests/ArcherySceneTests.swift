import Testing
import Foundation
import RealityKit
import SwiftUI
import GameCore
@testable import YachtDice

@Suite("활쏘기 들판")
@MainActor
struct ArcherySceneTests {
    init() async throws {
        await ArcheryFieldTextures.prepare()
        try await ArcheryAssets.prepare()
    }
    @Test("화면 값의 생성은 장면을 만들지 않고 첫 표시 뒤 갱신에서도 장면을 재사용한다")
    func lazyScene() async throws {
        let match = OnlineMatch(game: Archery.self, mode: .passAndPlay(names: ["A", "B"]),
            participants: [.human(name: "A"), .human(name: "B")], log: MoveLog<Archery>(), transport: nil)
        var creations = 0
        func screen() -> ArcheryScreen {
            ArcheryScreen(match: match, onReturn: {}, onAgain: {}, makeScene: {
                creations += 1
                return ArcheryScene()
            })
        }
        let first = screen()
        #expect(creations == 0)
        let host = UIHostingController(rootView: first)
        let windowScene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil; match.stop() }
        let deadline = ContinuousClock.now + .seconds(3)
        while creations == 0, ContinuousClock.now < deadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(creations == 1)
        for _ in 0..<3 {
            host.rootView = screen()
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(creations == 1, "부모의 갱신으로 장면과 텍스처를 다시 만들면 안 된다")
        #expect(match.onRemoteMove != nil)
    }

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

    @Test("조준 배치는 카메라가 탄착이나 앞 라운드에 남아 있어도 그 라운드의 조준 시점을 쓴다")
    func aimLayoutIgnoresLiveCamera() {
        let scene = ArcheryScene()
        let size = CGSize(width: 402, height: 557)
        for round in [1, 2, 3, 4] {
            for elevated in [false, true] {
                scene.setRound(round); scene.showAim(elevatedTarget: elevated)
                let aimed = scene.targetRect(in: size)
                scene.setRound(1)
                scene.showImpact(.init(x: 300, y: 450))
                #expect(scene.targetRect(in: size) != aimed, "탄착 카메라가 조준과 같으면 이 검사가 뜻이 없다")
                let rect = scene.aimTargetRect(round: round, elevatedTarget: elevated, in: size)
                for (a, b) in [(rect.minX, aimed.minX), (rect.minY, aimed.minY), (rect.width, aimed.width), (rect.height, aimed.height)] {
                    #expect(abs(a - b) < 0.01, "\(round)R 조준 배치 \(rect)가 조준 카메라의 \(aimed)와 다르다")
                }
            }
        }
    }

    @Test("들판 텍스처는 판마다 다시 그리지 않고 1배로 한 번 만든 것을 다시 쓴다")
    func texturesAreReused() async throws {
        await ArcheryFieldTextures.prepare()
        let builds = ArcheryFieldTextures.builds
        #expect(builds == 1, "준비와 장면 생성이 텍스처를 한 번만 만들어야 한다")
        func texture(_ name: String, in scene: ArcheryScene) throws -> TextureResource {
            let entity = try #require(scene.root.findEntity(named: name))
            let model = try #require((entity as? ModelEntity) ?? entity.children.compactMap { $0 as? ModelEntity }.first)
            let material = try #require(model.model?.materials.first as? UnlitMaterial)
            return try #require(material.color.texture?.resource)
        }
        // 재질에서 다시 읽은 텍스처는 매번 새 객체이므로 ==로 비교하며, 같은 그림으로 따로 만든 텍스처는 서로 다르다고 본다.
        let pixel = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let separate = try await TextureResource(image: pixel, options: .init(semantic: .color))
        #expect(try await TextureResource(image: pixel, options: .init(semantic: .color)) != separate)
        let first = ArcheryScene(), second = ArcheryScene()
        await ArcheryFieldTextures.prepare()
        #expect(ArcheryFieldTextures.builds == builds)
        let cached = ArcheryFieldTextures.current
        for (name, shared) in [("target.face", cached.face)] {
            #expect(try texture(name, in: first) == texture(name, in: second), "\(name) 텍스처를 판마다 새로 만들었다")
            #expect(try texture(name, in: first) == shared, "\(name) 텍스처가 캐시의 것이 아니다")
        }
        #expect(try texture("static__sky", in: first) == texture("static__sky", in: second))
        #expect(try texture("static__sky", in: first) != cached.sky, "정상 자산은 코드 하늘 대신 구운 하늘을 써야 한다")
        let face = try texture("target.face", in: first)
        #expect(face.width == ArcheryFieldTextures.faceSide && face.height == ArcheryFieldTextures.faceSide)
        #expect(ArcheryFieldTextures.faceSide == 1024, "화면 배율을 곱한 3072px로 돌아가면 판을 열 때마다 그림과 업로드가 아홉 배가 된다")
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

    @Test("화살은 과녁 밖에서도 실제 탄착 좌표에 남는다")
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
        #expect(arrow.isEnabled)
        #expect(abs(arrow.position.x - 0.9) < 0.001)
        #expect(abs(arrow.position.z + 40) < 0.001)
        scene.showImpact(nil)
        #expect(!arrow.isEnabled)
    }

    @Test("짧게 쏜 화살도 마지막 비행 좌표의 땅에 꽂힌다")
    func groundImpact() throws {
        let scene = ArcheryScene()
        let flight = Archery.simulate(.init(yaw: 0, pitch: 80, power: 133, holdMillis: 500),
            distance: 20_000, wind: .init(x: 0, z: 0), jitter: .init(yaw: 0, pitch: 0))
        #expect(flight.impact == nil)
        let terminal = try #require(flight.frames.last)
        #expect(terminal.y == 0 && terminal.z < 20_000)
        scene.showImpact(flight.impact, terminal: terminal)
        let arrow = try #require(scene.root.findEntity(named: "arrow"))
        #expect(arrow.isEnabled)
        #expect(arrow.position == SIMD3<Float>(Float(terminal.x) / 1000, 0, -Float(terminal.z) / 1000))
        let cameraPoint = scene.camera.transformMatrix(relativeTo: nil).inverse * SIMD4<Float>(arrow.position, 1)
        #expect(cameraPoint.z < 0)
        #expect(abs(cameraPoint.x / cameraPoint.z) < 0.2 && abs(cameraPoint.y / cameraPoint.z) < 0.2)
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
