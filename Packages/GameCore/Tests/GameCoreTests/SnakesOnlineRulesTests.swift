import Foundation
import Testing
@testable import GameCore

@Suite("뱀주사위 온라인 규칙: 나가기·컴퓨터 좌석·남은 사람·순위")
struct SnakesOnlineRulesTests {
    private func table(_ map: Snakes.MapID = .gym, players: Int = 3, positions: [Int]? = nil, turn: Int = 0, rounds: Int = 0,
                       bots: [Bool]? = nil) -> Snakes.State {
        var s = Snakes.start(map: map, players: players, first: 0, clockwise: true, seed: 1, bots: bots)
        if let positions { s.positions = positions }
        s.turn = turn
        s.rounds = rounds
        return s
    }

    private func roll(_ s: Snakes.State, _ a: Int, _ b: Int) -> Snakes.State { Snakes.apply(Snakes.Dice(a, b), to: s) }

    @Test func 나간_좌석은_차례를_건너뛴다() {
        let s = Snakes.leave(1, from: table())
        #expect(s.events == [.left(seat: 1)] && s.turn == 0 && s.left == [1])
        #expect(roll(s, 1, 2).events.last == .turn(seat: 2))
    }

    @Test func 차례에_나가면_다음_남은_좌석으로_넘어간다() {
        #expect(Snakes.leave(1, from: table(turn: 1)).events == [.left(seat: 1), .turn(seat: 2)])
    }

    @Test func 선이_나가도_바퀴를_센다() {
        var s = Snakes.leave(0, from: table(turn: 1))
        #expect(Snakes.active(s) == [1, 2])
        s = roll(s, 1, 2)
        #expect(!s.events.contains(.roundEnded(round: 1)) && s.turn == 2)
        s = roll(s, 1, 2)
        #expect(Array(s.events.suffix(2)) == [.roundEnded(round: 1), .turn(seat: 1)] && s.rounds == 1)
    }

    @Test func 차례에_나가_바퀴가_끝나면_파도도_치고_나간_말은_밀리지_않는다() {
        let s = Snakes.leave(2, from: table(.pool, positions: [24, 50, 30], turn: 2, rounds: 2))
        #expect(s.events == [.left(seat: 2), .roundEnded(round: 3), .wave(pushes: [Snakes.Push(seat: 0, from: 24, to: 23)]), .turn(seat: 0)])
        #expect(s.positions == [23, 50, 30] && s.rounds == 3)
    }

    @Test func 나간_말은_겹침에서_빠진다() {
        let s = roll(Snakes.leave(2, from: table(positions: [3, 5, 5])), 1, 1)
        #expect(s.events.contains(.stacked(cell: 5, seats: [0, 1])))
    }

    @Test func 사람이_하나_남으면_컴퓨터가_있어도_그_사람이_남아_이긴다() {
        let s = Snakes.leave(2, from: table(players: 4, positions: [30, 80, 20, 90], turn: 1, bots: [false, true, false, true]))
        #expect(s.events == [.left(seat: 2), .lastStanding(seat: 0)])
        #expect(s.turn == nil && s.winner == 0 && Snakes.winner(s) == 0)
        #expect(roll(s, 1, 2) == s && Snakes.leave(0, from: s) == s && Snakes.roll(s) == s)
        #expect(Snakes.ranks(s) == [1, 3, 4, 2])
    }

    @Test func 컴퓨터_좌석을_모르면_마지막_한_좌석이_이긴다() {
        let s = Snakes.leave(0, from: table(players: 2))
        #expect(s.events == [.left(seat: 0), .lastStanding(seat: 1)] && s.winner == 1 && s.turn == nil)
    }

    @Test func 끝난_판이나_이미_나간_좌석의_나가기는_그대로다() {
        let won = roll(table(players: 2, positions: [98, 1]), 1, 1)
        #expect(won.winner == 0 && Snakes.leave(1, from: won) == won)
        let once = Snakes.leave(1, from: table())
        #expect(Snakes.leave(1, from: once) == once && Snakes.leave(7, from: once) == once && Snakes.leave(-1, from: once) == once)
    }

    @Test func 순위는_이긴_사람·칸·나간_차례로_매긴다() {
        #expect(Snakes.ranks(roll(table(players: 4, positions: [98, 40, 40, 12]), 1, 1)) == [1, 2, 2, 4])
        let s = Snakes.leave(2, from: Snakes.leave(3, from: table(players: 4, positions: [30, 55, 60, 9])))
        #expect(s.winner == nil && Snakes.ranks(s) == [2, 1, 3, 4])
    }

    @Test func 빌드28_저장을_읽는다() throws {
        let saved = #"{"clockwise":false,"dice":{"a":3,"b":2},"events":[{"rolled":{"dice":{"a":3,"b":2},"seat":0}},{"walked":{"path":[6,7,8,9,10],"seat":0}},{"turn":{"seat":2}}],"first":1,"map":"pool","players":3,"positions":[10,22,12],"rng":12036054880848367888,"rolls":7,"rounds":1,"turn":2}"#
        let state = try JSONDecoder().decode(Snakes.State.self, from: Data(saved.utf8))
        #expect(state.bots == nil && state.left == nil && state.players == 3 && state.map == .pool)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(String(decoding: try encoder.encode(state), as: UTF8.self) == saved)
    }

    @Test func 무작위_판에_나가기가_섞여도_불변식을_지킨다() {
        var games = 0
        for map in Snakes.MapID.allCases {
            for players in 2...4 {
                for seed in UInt64(1)...40 {
                    let bots: [Bool]? = players > 2 ? (0..<players).map { $0 % 2 == 1 } : nil
                    var s = Snakes.start(map: map, players: players, first: Int(seed) % players, clockwise: seed % 2 == 0, seed: seed, bots: bots)
                    var pick = seed &* 7_919
                    var steps = 0
                    while Snakes.winner(s) == nil, steps < 3000 {
                        let humans = Snakes.active(s).filter { bots?[$0] != true }
                        var generator = PickGenerator(pick)
                        if Snakes.next(&pick) % 30 == 0, let who = humans.randomElement(using: &generator) {
                            s = Snakes.leave(who, from: s)
                        } else {
                            s = Snakes.roll(s)
                        }
                        steps += 1
                        if let turn = s.turn { #expect(!(s.left ?? []).contains(turn), "\(map) \(players) \(seed)") }
                    }
                    #expect(Snakes.winner(s) != nil, "\(map) \(players) \(seed)")
                    let ranks = Snakes.ranks(s)
                    #expect(ranks.indices.filter { ranks[$0] == 1 } == [Snakes.winner(s)!], "\(map) \(players) \(seed)")
                    games += 1
                }
            }
        }
        #expect(games == 600)
    }
}

/// 시험의 결정적 난수 생성기.
private struct PickGenerator: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 { Snakes.next(&state) }
}
