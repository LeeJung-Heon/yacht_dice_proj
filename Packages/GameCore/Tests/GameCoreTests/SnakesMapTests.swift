import Testing
@testable import GameCore

@Suite("뱀주사위 맵과 칸")
struct SnakesMapTests {
    private typealias Row = (ups: [Int: Int], downs: [Int: Int], ice: [[Int]], water: [ClosedRange<Int>], conveyors: Set<Int>, craters: Set<Int>)

    /// `themes-3d/data.js`의 값 그대로다.
    private let expected: [Snakes.MapID: Row] = [
        .gym: ([6: 27, 12: 35, 42: 65, 54: 74, 72: 94], [30: 9, 39: 18, 67: 48, 80: 57, 96: 76], [], [], [], []),
        .ice: ([7: 25, 16: 38, 43: 64, 52: 73, 75: 97], [29: 10, 40: 19, 62: 45, 79: 59, 95: 77], [[27, 28, 29], [53, 54], [84, 85, 86]],
               [], [], []),
        .pool: ([8: 26, 14: 36, 44: 63, 55: 78, 71: 92], [28: 5, 37: 17, 66: 46, 82: 60, 98: 75], [], [21...40, 61...80], [], []),
        .workshop: ([9: 31, 15: 34, 41: 62, 58: 79, 74: 93], [26: 4, 40: 20, 68: 47, 81: 61, 99: 78], [], [], [32, 56, 83], []),
        .moon: ([10: 32, 13: 33, 45: 64, 53: 72, 76: 95], [27: 7, 38: 16, 69: 49, 84: 63, 97: 73], [], [], [], [33, 57, 86]),
    ]

    @Test("다섯 맵은 시안 자료 그대로다")
    func 다섯_맵은_시안_자료_그대로다() {
        #expect(Snakes.MapID.allCases == [.gym, .ice, .pool, .workshop, .moon])
        for id in Snakes.MapID.allCases {
            let map = SnakesMap.of(id), row = expected[id]!
            #expect(map.id == id)
            #expect(map.ups == row.ups && map.downs == row.downs, "\(id)")
            #expect(map.iceRuns == row.ice && map.water == row.water, "\(id)")
            #expect(map.conveyors == row.conveyors && map.craters == row.craters, "\(id)")
        }
    }

    @Test("길은 오르면 커지고 내리면 작아지며 서로 잇지 않는다")
    func 길은_오르면_커지고_내리면_작아지며_서로_잇지_않는다() {
        for id in Snakes.MapID.allCases {
            let map = SnakesMap.of(id)
            #expect(map.ups.count == 5 && map.downs.count == 5)
            #expect(map.ups.allSatisfy { $0.key < $0.value } && map.downs.allSatisfy { $0.key > $0.value }, "\(id)")
            let starts = Set(map.ups.keys).union(map.downs.keys)
            #expect(starts.count == 10 && !starts.contains(1) && !starts.contains(100), "\(id)")
            let ends = Set(map.ups.values).union(map.downs.values)
            #expect(ends.isDisjoint(with: starts) && !ends.contains(100), "\(id)")
            #expect(map.path(at: map.ups.keys.first!)?.up == true && map.path(at: map.downs.keys.first!)?.up == false)
            #expect(map.path(at: 2) == nil)
        }
        #expect(SnakesMap.of(.ice).iceRun(containing: 28) == [27, 28, 29] && SnakesMap.of(.ice).iceRun(containing: 30) == nil)
        #expect(SnakesMap.of(.pool).isWater(21) && SnakesMap.of(.pool).isWater(80) && !SnakesMap.of(.pool).isWater(41))
        #expect(!SnakesMap.of(.gym).isWater(30))
    }

    @Test("칸은 아래 왼쪽 1에서 지그재그로 위 왼쪽 100이다")
    func 칸은_아래_왼쪽_1에서_지그재그로_위_왼쪽_100() {
        #expect(Snakes.grid(1) == (0, 0) && Snakes.grid(10) == (0, 9))
        #expect(Snakes.grid(11) == (1, 9) && Snakes.grid(20) == (1, 0))
        #expect(Snakes.grid(91) == (9, 9) && Snakes.grid(100) == (9, 0))
    }

    @Test("걸음은 100에서 남은 만큼 되돌아온다")
    func 걸음은_100에서_남은_만큼_되돌아온다() {
        #expect(Snakes.walkPath(from: 1, steps: 7) == [2, 3, 4, 5, 6, 7, 8])
        #expect(Snakes.walkPath(from: 95, steps: 5) == [96, 97, 98, 99, 100])
        #expect(Snakes.walkPath(from: 99, steps: 3) == [100, 99, 98])
        #expect(Snakes.walkPath(from: 90, steps: 12) == [91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 99, 98])
        #expect(Snakes.walkPath(from: 88, steps: 12) == Array(89...100))
    }
}
