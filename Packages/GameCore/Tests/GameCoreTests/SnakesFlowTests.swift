import Foundation
import Testing
@testable import GameCore

@Suite("뱀주사위 판 흐름")
struct SnakesFlowTests {
    @Test("시작은 모두 1칸에서 선부터다")
    func 시작은_모두_1칸에서_선부터() {
        let s = Snakes.start(map: .ice, players: 3, first: 2, clockwise: true, seed: 9)
        #expect(s.positions == [1, 1, 1] && s.turn == 2 && s.events == [.turn(seat: 2)])
        #expect(s.rounds == 0 && s.rolls == 0 && s.dice == nil && s.winner == nil && s.map == .ice && s.rng == 9)
        #expect(Snakes.currentSeat(s) == 2 && Snakes.order(s) == [2, 0, 1])
    }

    private func playOut(_ start: Snakes.State, limit: Int = 3000) -> [Snakes.State] {
        var states = [start]
        while Snakes.winner(states.last!) == nil, states.count <= limit { states.append(Snakes.roll(states.last!)) }
        return states
    }

    @Test("같은 씨앗이면 같은 판이다")
    func 같은_씨앗이면_같은_판() {
        let a = playOut(Snakes.start(map: .pool, players: 4, first: 1, clockwise: false, seed: 42))
        let b = playOut(Snakes.start(map: .pool, players: 4, first: 1, clockwise: false, seed: 42))
        #expect(a == b && Snakes.winner(a.last!) != nil)
    }

    @Test("굴림은 상태의 씨앗 수열로 정한다")
    func 굴림은_상태의_씨앗_수열로_정한다() {
        let s = Snakes.start(map: .gym, players: 2, first: 0, clockwise: true, seed: 77)
        var r = s.rng
        let d = Snakes.dice(&r)
        #expect(Snakes.roll(s).dice == d && Snakes.roll(s).rng == r)
        #expect((1...6).contains(d.a) && (1...6).contains(d.b))
    }

    @Test("눈이 1에서 6이 아니거나 끝난 판이면 그대로다")
    func 눈이_1에서_6이_아니거나_끝난_판이면_그대로() {
        let s = snakesTable()
        #expect(Snakes.apply(snakesDice(0, 3), to: s) == s && Snakes.apply(snakesDice(7, 1), to: s) == s)
        let won = Snakes.apply(snakesDice(1, 1), to: snakesTable(positions: [98, 1]))
        #expect(Snakes.apply(snakesDice(1, 2), to: won) == won && Snakes.roll(won) == won)
    }

    @Test("무작위 천 판이 끝나고 불변식을 지킨다")
    func 무작위_천_판이_끝나고_불변식을_지킨다() {
        var games = 0
        for map in Snakes.MapID.allCases {
            for players in 2...4 {
                for seed in UInt64(1)...67 {
                    var s = Snakes.start(map: map, players: players, first: Int(seed) % players, clockwise: seed % 2 == 0, seed: seed)
                    var rolls = 0
                    while Snakes.winner(s) == nil, rolls < 3000 {
                        let before = s.rounds
                        s = Snakes.roll(s)
                        rolls += 1
                        #expect(s.positions.allSatisfy { (1...100).contains($0) }, "\(map) \(players) \(seed)")
                        #expect(s.positions.indices.allSatisfy { s.positions[$0] != 100 || s.winner == $0 })
                        #expect((s.winner != nil) == (s.turn == nil))
                        #expect(s.rounds >= before)
                        if case .rolled? = s.events.first {} else { Issue.record("사건이 굴림으로 시작하지 않는다") }
                    }
                    #expect(Snakes.winner(s) != nil, "\(map) \(players) \(seed)")
                    games += 1
                }
            }
        }
        #expect(games == 1005)
    }

    @Test("상태는 JSON으로 되돌아온다")
    func 상태는_JSON으로_되돌아온다() throws {
        var s = Snakes.start(map: .moon, players: 3, first: 0, clockwise: true, seed: 5)
        for _ in 0..<12 { s = Snakes.roll(s) }
        let back = try JSONDecoder().decode(Snakes.State.self, from: JSONEncoder().encode(s))
        #expect(back == s)
    }
}
