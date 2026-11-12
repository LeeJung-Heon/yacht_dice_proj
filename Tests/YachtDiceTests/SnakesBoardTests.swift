import Testing
import GameCore
import simd
@testable import YachtDice

@MainActor
struct SnakesBoardTests {
    @Test func 얼음_리프트는_두_번_탄_뒤에도_쉬는_자리로_돌아온다() async throws {
        let model = SnakesFixtureScene.introIce.model
        let stage = SnakesBoardStage(map: .ice, seats: model.seats)
        let from = try #require(stage.builder.lifts.keys.sorted().first)
        let vehicle = try #require(stage.builder.lifts[from])
        let to = try #require(stage.builder.board.ups[from])
        let rest = vehicle.position
        for ride in 1...2 {
            #expect(simd_distance(vehicle.position, rest) < 0.001)
            stage.update(model: model, motion: .init(id: ride, event: .climbed(seat: 0, from: from, to: to), progress: 1))
            #expect(simd_distance(vehicle.position, rest) > 0.1)
            stage.update(model: model, motion: nil)
            for _ in 0..<40 where simd_distance(vehicle.position, rest) >= 0.001 {
                try await Task.sleep(for: .milliseconds(25))
            }
            #expect(simd_distance(vehicle.position, rest) < 0.001)
        }
    }

    @Test(arguments: [false, true])
    func 동작_줄이기는_탑승과_복귀_중에도_객실을_즉시_쉬게_한다(returning: Bool) async throws {
        let model = SnakesFixtureScene.introIce.model
        let stage = SnakesBoardStage(map: .ice, seats: model.seats)
        let from = try #require(stage.builder.lifts.keys.sorted().first)
        let vehicle = try #require(stage.builder.lifts[from])
        let to = try #require(stage.builder.board.ups[from])
        let rest = vehicle.position
        stage.update(model: model, motion: .init(id: 1, event: .climbed(seat: 0, from: from, to: to), progress: 1))
        if returning {
            stage.update(model: model, motion: nil)
            try await Task.sleep(for: .milliseconds(50))
        }
        stage.update(model: model, motion: nil, reduced: true)
        #expect(simd_distance(vehicle.position, rest) < 0.001)
        try await Task.sleep(for: .milliseconds(400))
        #expect(simd_distance(vehicle.position, rest) < 0.001)
    }

    @Test func 새_탑승은_이전_객실_복귀를_멈춘다() async throws {
        let model = SnakesFixtureScene.introIce.model
        let stage = SnakesBoardStage(map: .ice, seats: model.seats)
        let from = try #require(stage.builder.lifts.keys.sorted().first)
        let vehicle = try #require(stage.builder.lifts[from])
        let to = try #require(stage.builder.board.ups[from])
        stage.update(model: model, motion: .init(id: 1, event: .climbed(seat: 0, from: from, to: to), progress: 1))
        stage.update(model: model, motion: nil)
        try await Task.sleep(for: .milliseconds(50))
        stage.update(model: model, motion: .init(id: 2, event: .climbed(seat: 1, from: from, to: to), progress: 0.2))
        let boarding = vehicle.position
        try await Task.sleep(for: .milliseconds(400))
        #expect(simd_distance(vehicle.position, boarding) < 0.001)
    }

    @Test func 숫자_글리프의_투명_면은_서로_겹치지_않는다() {
        let mesh = SnakesBoardBuilder.numberGlyphs(map: .gym)
        var offset = 0
        for cell in 1...100 {
            let count = String(cell).count
            for digit in 1..<count {
                let previous = mesh.positions[(offset+(digit-1)*4)..<(offset+digit*4)]
                let current = mesh.positions[(offset+digit*4)..<(offset+(digit+1)*4)]
                #expect(previous.map(\.x).max()! <= current.map(\.x).min()! + 0.00001)
            }
            offset += count*4
        }
        #expect(mesh.positions.count == offset)
    }
    @Test func 기본_회전의_상자는_세_축의_크기를_유지한다() {
        var mesh = SnakesMesh()
        mesh.box([0,0,0],[2,4,6])
        #expect(mesh.positions.map(\.x).max() == 1)
        #expect(mesh.positions.map(\.y).max() == 2)
        #expect(mesh.positions.map(\.z).max() == 3)
    }
    @Test(arguments: Snakes.MapID.allCases)
    func 맵은_엔진_위치와_렌더링_예산을_지킨다(map: Snakes.MapID) {
        let builder = SnakesBoardBuilder(map: map)
        #expect(builder.staticTriangles <= 150_000)
        #expect(builder.staticDraws <= 80)
        #expect(builder.effectTriangles + SnakesTokenMesh.triangles * 4 <= 20_000)
        #expect(builder.effectDraws + 4 <= 16)
        #expect(builder.textureBytes <= 24 * 1024 * 1024)
        print("뱀주사위 예산 \(map.rawValue): 정적 \(builder.staticTriangles)삼각형/\(builder.staticDraws)호출, 움직임 \(builder.effectTriangles + SnakesTokenMesh.triangles * 4)삼각형/\(builder.effectDraws + 4)호출, 텍스처 \(builder.textureBytes)바이트다.")
        let data = SnakesMap.of(map)
        for (from,to) in data.ups {
            let curve = SnakesGeometry.route(from: from,to: to,map: map,up: true)
            #expect(simd_distance(curve.point(0),SnakesGeometry.point(from,map: map)+[0.13,0.13,0]) < 0.001)
            #expect(simd_distance(curve.point(1),SnakesGeometry.point(to,map: map)+[0.13,0.13,0]) < 0.001)
        }
        for (from,to) in data.downs {
            #expect(simd_distance(SnakesGeometry.route(from: from,to: to,map: map,up: false).point(1),SnakesGeometry.point(to,map: map)+[0.13,0.13,0]) < 0.001)
        }
    }

    @Test func 두말_세말_네말은_서로_다른_자리에_선다() {
        for count in 2...4 {
            let offsets = SnakesGeometry.offsets(count)
            #expect(offsets.count == count)
            #expect(Set(offsets).count == count)
            for a in offsets { for b in offsets where a != b { #expect(simd_distance(a,b) >= 0.3) } }
        }
        #expect(SnakesGeometry.point(1,map: .gym).x == -4.5)
        #expect(SnakesGeometry.point(100,map: .gym).x == -4.5)
        #expect(SnakesGeometry.point(1,map: .gym).z > SnakesGeometry.point(100,map: .gym).z)
    }
}
