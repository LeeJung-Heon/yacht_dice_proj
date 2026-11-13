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

    @Test(arguments: Snakes.MapID.allCases)
    func 합류한_네_말의_몸통은_길_끝과_겹치지_않는다(map: Snakes.MapID) throws {
        let model = SnakesFixtureScene.stackFour.model(arguments: ["-snakesFixtureMap", map.rawValue])
        let stage = SnakesBoardStage(map: map, seats: model.seats)
        stage.update(model: model, motion: nil)
        let asset = try #require(stage.builder.root.findEntity(named: "asset.\(map.rawValue)"))
        for seat in 0..<4 {
            let token = try #require(stage.tokens[seat])
            let bounds = token.visualBounds(relativeTo: asset)
            let obstacles = Self.surfaceHeights(asset, at: token.position(relativeTo: asset))
                .filter { $0 > bounds.min.y + 0.05 && $0 < bounds.max.y - 0.02 }
            #expect(obstacles.isEmpty, "\(map) 합류 칸의 \(seat)번 말 몸통을 길 끝이 지나면 안 된다: \(obstacles)")
            if map == .pool {
                let floor = SnakesGeometry.point(5, map: map).y
                for index in 0..<8 {
                    let angle = Float(index) * .pi / 4
                    let p = token.position(relativeTo: asset) + [cos(angle) * 0.18, 0, sin(angle) * 0.18]
                    let surfaces = Self.surfaceHeights(asset, at: p).filter { abs($0 - floor) < 0.5 }
                    let top = try #require(surfaces.max())
                    #expect(abs(top - floor) < 0.001, "물놀이장 합류 칸의 말 받침 자리도 평평해야 한다: \(seat), \(index), \(top - floor)")
                }
            }
        }
    }

    @Test(arguments: [0, 1, 2, 3])
    func 정글짐_사다리_양끝은_말_몸통의_통로를_비운다(seat: Int) throws {
        let model = SnakesFixtureScene.stackFour.model
        let stage = SnakesBoardStage(map: .gym, seats: model.seats)
        let asset = try #require(stage.builder.root.findEntity(named: "asset.gym"))
        let token = try #require(stage.tokens[seat])
        for (from, to) in SnakesMap.of(.gym).ups {
            for progress in [Float(0), 1] {
                stage.update(model: model, motion: .init(id: from, event: .climbed(seat: seat, from: from, to: to), progress: progress))
                let bounds = token.visualBounds(relativeTo: asset)
                let obstacles = Self.surfaceHeights(asset, at: token.position(relativeTo: asset))
                    .filter { $0 > bounds.min.y + 0.03 && $0 < bounds.max.y - 0.02 }
                #expect(obstacles.isEmpty, "사다리 \(from)→\(to) 끝 \(progress)의 봉이 말 몸통을 지나면 안 된다: \(obstacles)")
            }
        }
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

    @Test(arguments: [0, 1, 2, 3])
    func 얼음_객실은_탑승한_말의_내부_공간을_비운다(seat: Int) throws {
        let model = SnakesFixtureScene.stackFour.model(arguments: ["-snakesFixtureMap", "ice"])
        let stage = SnakesBoardStage(map: .ice, seats: model.seats)
        let token = try #require(stage.tokens[seat])
        for (from, to) in SnakesMap.of(.ice).ups {
            let vehicle = try #require(stage.builder.lifts[from])
            stage.update(model: model, motion: .init(id: from, event: .climbed(seat: seat, from: from, to: to), progress: 0.5))
            let bounds = token.visualBounds(relativeTo: vehicle)
            let obstacles = Self.surfaceHeights(vehicle, at: token.position(relativeTo: vehicle))
                .filter { $0 > bounds.min.y + 0.01 && $0 < bounds.max.y - 0.01 }
            #expect(obstacles.isEmpty, "객실 \(from)의 벽과 창은 탑승 공간을 채우면 안 된다: \(obstacles)")
        }
    }

    @Test func 얼음_승하차_기둥은_객실의_통로를_비운다() throws {
        let model = SnakesFixtureScene.introIce.model
        let stage = SnakesBoardStage(map: .ice, seats: model.seats)
        let stationary = try #require(stage.builder.root.findEntity(named: "asset.ice")).clone(recursive: true)
        // 기존 수직 교차 검사를 옆으로 돌려 객실 안을 가로지르는 기둥을 찾는다.
        let probe = Entity()
        let turn = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        stationary.orientation = turn
        probe.addChild(stationary)
        for (from, to) in stage.builder.board.ups {
            for progress in [Float(0), 1] {
                stage.update(model: model, motion: .init(id: from, event: .climbed(seat: 0, from: from, to: to), progress: progress))
                let token = try #require(stage.tokens[0])
                let center = turn.act(token.position + [0, 0.15, 0])
                let posts = Self.surfaceHeights(probe, at: center).filter { abs($0 - center.y) < 0.30 }
                #expect(posts.isEmpty, "객실 \(from) 끝 \(progress)의 승하차 공간에 기둥이 있으면 안 된다: \(posts)")
            }
        }
    }

    @Test(arguments: [0, 1, 2, 3])
    func 튜브와_유도선_문은_말_머리의_통로를_비운다(seat: Int) throws {
        for (map, from, up) in [(Snakes.MapID.gym, 39, false), (.ice, 62, false), (.moon, 13, true)] {
            let model = SnakesFixtureScene.stackFour.model(arguments: ["-snakesFixtureMap", map.rawValue])
            let stage = SnakesBoardStage(map: map, seats: model.seats)
            let asset = try #require(stage.builder.root.findEntity(named: "asset.\(map.rawValue)"))
            let token = try #require(stage.tokens[seat])
            let to = try #require((up ? stage.builder.board.ups : stage.builder.board.downs)[from])
            for progress: Float in [0.2, 0.35, 0.5, 0.52, 0.65, 0.8] {
                let event: Snakes.Event = up ? .climbed(seat: seat, from: from, to: to) : .descended(seat: seat, from: from, to: to)
                stage.update(model: model, motion: .init(id: from, event: event, progress: progress))
                let bounds = token.visualBounds(relativeTo: asset)
                let obstacles = Self.surfaceHeights(asset, at: token.position(relativeTo: asset))
                    .filter { $0 > bounds.min.y + 0.05 && $0 < bounds.max.y - 0.005 }
                #expect(obstacles.isEmpty, "\(map) \(from) 경로 \(progress)에서 덮개가 말 몸통과 머리를 지나면 안 된다: \(obstacles)")
            }
        }
    }

    @Test(arguments: [0, 1, 2, 3])
    func 내려가는_말의_받침은_홈_표면에서_뜨지_않는다(seat: Int) throws {
        for (map, from) in [(Snakes.MapID.gym, 30), (.ice, 29), (.pool, 28), (.workshop, 26), (.moon, 27)] {
            let model = SnakesFixtureScene.stackFour.model(arguments: ["-snakesFixtureMap", map.rawValue])
            let stage = SnakesBoardStage(map: map, seats: model.seats)
            let asset = try #require(stage.builder.root.findEntity(named: "asset.\(map.rawValue)"))
            let token = try #require(stage.tokens[seat])
            let to = try #require(stage.builder.board.downs[from])
            for progress: Float in [0.25, 0.5, 0.75] {
                stage.update(model: model, motion: .init(id: from, event: .descended(seat: seat, from: from, to: to), progress: progress))
                let bottom = token.visualBounds(relativeTo: asset).min.y
                let floor = try #require(Self.surfaceHeights(asset, at: token.position(relativeTo: asset)).filter { $0 <= bottom + 0.01 }.max())
                #expect(bottom - floor <= 0.05, "\(map) \(from) 경로 \(progress)에서 말이 홈보다 높이 떠 있다: \(bottom - floor)")
            }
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
