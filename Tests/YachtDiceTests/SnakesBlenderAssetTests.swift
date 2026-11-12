import Foundation
import Testing
import RealityKit
import UIKit
import GameCore
import simd
@testable import YachtDice

@MainActor
struct SnakesBlenderAssetTests {
    static func meshes(_ root: Entity) -> [ModelEntity] {
        ((root as? ModelEntity).map { [$0] } ?? []) + root.children.flatMap { meshes($0) }
    }

    @Test func 말은_파일의_네_꼴을_읽고_자리별로_채색한다() throws {
        for (seat, token) in SnakesToken.allCases.enumerated() {
            let entity = SnakesTokenMesh.make(token, seat: seat)
            let triangles = Self.meshes(entity).flatMap { $0.model!.mesh.contents.models }.flatMap { $0.parts }.reduce(0) { $0 + ($1.triangleIndices?.count ?? 0) / 3 }
            #expect(triangles > 0 && triangles <= 3_200)
            let bounds = entity.visualBounds(relativeTo: entity)
            #expect((0.45...0.55).contains(bounds.extents.y))
            #expect(bounds.min.y >= -0.001)
            #expect(max(abs(bounds.min.x), abs(bounds.max.x), abs(bounds.min.z), abs(bounds.max.z)) <= 0.19)
            #expect(entity.position == .zero)
            #expect(abs(entity.orientation.real) > 0.99999)
            #expect(Self.meshes(entity).count == 1)
            let material = try #require(Self.meshes(entity).first?.model?.materials.first as? PhysicallyBasedMaterial)
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            material.baseColor.tint.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            let hex: UInt32 = [0xD3B26D,0x82A4ED,0x65C49A,0xBD91DF][seat]
            #expect(abs(red - CGFloat((hex >> 16) & 255) / 255) < 0.001)
            #expect(abs(green - CGFloat((hex >> 8) & 255) / 255) < 0.001)
            #expect(abs(blue - CGFloat(hex & 255) / 255) < 0.001)
        }
    }

    @Test(arguments: [Snakes.MapID.gym, .ice, .pool, .workshop, .moon])
    func 판은_파일의_받침을_읽는다(map: Snakes.MapID) throws {
        let board = SnakesBoardBuilder(map: map)
        let model = try #require(board.root.findEntity(named: "asset.\(map.rawValue)"))
        #expect(model.position == .zero)
        #expect(abs(model.orientation.real) > 0.99999)
        #expect(model.scale == SIMD3<Float>(repeating: 1))
        let bounds = model.visualBounds(relativeTo: board.root)
        #expect(bounds.min.y < -1.2)
        #expect(bounds.max.x > 5.5 && bounds.min.x < -5.5)
        #expect(!Self.meshes(model).isEmpty)
        let names = Self.meshes(model).flatMap { $0.model!.materials }.compactMap(SnakesAssets.materialRole)
        #expect(names.contains([Snakes.MapID.gym: "gym.base.rubber", .ice: "ice.snow", .pool: "pool.coping.cream", .workshop: "workshop.walnut.dark", .moon: "moon.regolith"][map]!), "역할 이름으로 재질을 찾을 수 있어야 한다: \(names)")
    }


    @Test(arguments: [Snakes.MapID.gym, .ice, .pool, .workshop, .moon])
    func 칸_윗면은_엔진_높이에_있다(map: Snakes.MapID) throws {
        let model = try #require(SnakesBoardBuilder(map: map).root.findEntity(named: "asset.\(map.rawValue)"))
        for cell in [1, 50, 100] {
            let p = SnakesGeometry.point(cell, map: map)
            #expect(Self.surfaceHeights(model, at: p).contains { abs($0 - p.y) < 0.001 })
        }
    }

    @Test func 분화구_칸은_네_말의_받침_자리를_비운다() throws {
        let model = SnakesAssets.copy("moon")
        let footprint = [SIMD3<Float>.zero] + (0..<8).map { index in
            let angle = Float(index) * .pi / 4
            return SIMD3<Float>(cos(angle) * 0.18, 0, sin(angle) * 0.18)
        }
        for cell in SnakesMap.of(.moon).craters {
            let center = SnakesGeometry.point(cell, map: .moon)
            for offset in SnakesGeometry.offsets(4) {
                for point in footprint.map({ center + offset + $0 }) {
                    let surface = Self.surfaceHeights(model, at: point).filter { abs($0 - center.y) < 0.04 }
                    let top = try #require(surface.max())
                    #expect(abs(top - center.y) < 0.001, "분화구 칸 \(cell)의 말 받침은 평평해야 한다: \(point)")
                }
            }
        }
    }

    @Test(arguments: Snakes.MapID.allCases)
    func 복제한_메시는_같은_텍스처_자원을_공유한다(map: Snakes.MapID) {
        let first = SnakesAssets.copy(map.rawValue)
        let single = SnakesAssetMetrics.measure(first)
        #expect(single.textureBytes > 0)
        for mesh in Self.meshes(first) {
            for material in mesh.model!.materials {
                guard let pbr = material as? PhysicallyBasedMaterial else { continue }
                for texture in [pbr.baseColor.texture, pbr.normal.texture, pbr.roughness.texture].compactMap({ $0?.resource }) {
                    #expect([.r8Unorm, .rgba8Unorm, .rgba8Unorm_srgb].contains(texture.pixelFormat))
                }
            }
        }
        let root = Entity()
        root.addChild(first); root.addChild(first.clone(recursive: true))
        let repeated = SnakesAssetMetrics.measure(root)
        #expect(repeated.triangles == single.triangles * 2)
        #expect(repeated.textureBytes == single.textureBytes)
    }

    @Test func 얼음_파일의_객실은_경로와_매다는_원점을_보존한다() throws {
        let model = SnakesAssets.copy("ice")
        for (from, to) in SnakesMap.of(.ice).ups {
            let vehicle = try #require(model.findEntity(named: "lift.\(from)"))
            let rest = SnakesGeometry.route(from: from, to: to, map: .ice, up: true).point(0.48)
            #expect(simd_distance(vehicle.position(relativeTo: model), rest) < 0.001)
            let cabin = try #require(vehicle.findEntity(named: "cabin_\(from)"))
            #expect(simd_distance(cabin.position(relativeTo: vehicle), [0, 0.63, 0]) < 0.001)
            let bounds = cabin.visualBounds(relativeTo: cabin)
            #expect(bounds.min.y < -0.55 && bounds.max.y < 0.04)
            #expect(SnakesAssetMetrics.measure(vehicle).draws <= 2)
        }
    }

    @Test func 파도는_파일의_쉬는_위치에_이동을_더한다() throws {
        let file = SnakesAssets.copy("pool")
        let model = SnakesFixtureScene.introPool.model
        let stage = SnakesBoardStage(map: .pool, seats: model.seats)
        let ranges = SnakesMap.of(.pool).water
        #expect(stage.builder.waves.count == ranges.count)
        for range in ranges {
            let row = Snakes.grid(range.lowerBound).row
            let name = "wave.\(row)"
            let node = try #require(file.findEntity(named: name))
            let a = SnakesGeometry.point(range.lowerBound, map: .pool)
            let b = SnakesGeometry.point(range.upperBound, map: .pool)
            let rest = SIMD3<Float>(0, a.y + 0.11, (a.z + b.z) / 2 - 0.75)
            #expect(simd_distance(node.position(relativeTo: file), rest) < 0.001)
            let wave = try #require(stage.builder.waves.first { $0.name == name })
            let resting = wave.transform
            stage.update(model: model, motion: .init(id: 20, event: .wave(pushes: []), progress: 0.7))
            #expect(simd_distance(wave.position, rest + [0, 0, 1.19]) < 0.001)
            #expect(wave.scale == resting.scale)
            #expect(abs(simd_dot(wave.orientation.vector, resting.rotation.vector)) > 0.9999)
            stage.update(model: model, motion: nil)
            #expect(!wave.isEnabled)
        }
    }

    @Test func 기어는_중심과_쉬는_회전에_움직임을_더한다() throws {
        let file = SnakesAssets.copy("workshop")
        let model = SnakesFixtureScene.introWorkshop.model
        let stage = SnakesBoardStage(map: .workshop, seats: model.seats)
        let positions: [SIMD3<Float>] = [[-3.5, 1.35, -5.3], [-1.5, 1, -5.3], [0.05, 1.85, -5.5]]
        #expect(stage.builder.gears.count == 3)
        for index in 0..<3 {
            let node = try #require(file.findEntity(named: "gear.\(index)"))
            #expect(simd_distance(node.position(relativeTo: file), positions[index]) < 0.001)
            let bounds = node.visualBounds(relativeTo: node)
            #expect(abs(bounds.center.x) < 0.01 && abs(bounds.center.y) < 0.01)
        }
        let rests = stage.builder.gears.map(\.transform)
        let from = try #require(stage.builder.board.ups.keys.sorted().first)
        let to = try #require(stage.builder.board.ups[from])
        stage.update(model: model, motion: .init(id: 30, event: .climbed(seat: 0, from: from, to: to), progress: 0.6))
        for (index, gear) in stage.builder.gears.enumerated() {
            let rest = rests[index]
            #expect(abs(rest.rotation.real) < 0.9999)
            let expected = rest.rotation * simd_quatf(angle: 0.6 * .pi * (index.isMultiple(of: 2) ? 1 : -1), axis: [0, 0, 1])
            #expect(abs(simd_dot(gear.orientation.vector, expected.vector)) > 0.9999)
            #expect(simd_distance(gear.position, rest.translation) < 0.001)
            #expect(gear.scale == rest.scale)
        }
    }

    static func surfaceHeights(_ root: Entity, at point: SIMD3<Float>) -> [Float] {
        var heights: [Float] = []
        for entity in meshes(root) {
            for model in entity.model!.mesh.contents.models {
                for part in model.parts {
                    let positions = part.positions.elements.map { entity.convert(position: $0, to: root) }
                    let indices = part.triangleIndices?.elements ?? []
                    for i in stride(from: 0, to: indices.count, by: 3) {
                        let a = positions[Int(indices[i])], b = positions[Int(indices[i+1])], c = positions[Int(indices[i+2])]
                        let denominator = (b.z-c.z)*(a.x-c.x)+(c.x-b.x)*(a.z-c.z)
                        guard abs(denominator) > 0.000001 else { continue }
                        let u = ((b.z-c.z)*(point.x-c.x)+(c.x-b.x)*(point.z-c.z))/denominator
                        let v = ((c.z-a.z)*(point.x-c.x)+(a.x-c.x)*(point.z-c.z))/denominator
                        if u >= -0.0001 && v >= -0.0001 && u+v <= 1.0001 {
                            heights.append(u*a.y+v*b.y+(1-u-v)*c.y)
                        }
                    }
                }
            }
        }
        return heights
    }

}
