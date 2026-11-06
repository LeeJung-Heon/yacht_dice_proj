import Testing
import GameCore
@testable import YachtDice

@Suite("뱀주사위 판 화면 모형")
struct SnakesSessionTests {
    private let players = [SnakesSession.Seat(name: "나", isComputer: false), .init(name: "컴퓨터 1", isComputer: true),
                           .init(name: "컴퓨터 2", isComputer: true), .init(name: "컴퓨터 3", isComputer: true)]

    private func table(_ map: Snakes.MapID = .gym, players: Int = 4, positions: [Int]? = nil, turn: Int = 0) -> Snakes.State {
        var s = Snakes.start(map: map, players: players, first: 0, clockwise: true, seed: 3)
        if let positions { s.positions = positions }
        s.turn = turn
        return s
    }

    @Test("좌석 순으로 원·네모·세모·마름모와 이름, 칸, 차례를 보인다")
    func 좌석_순으로_모양과_이름과_칸() {
        let m = SnakesSession.model(table(positions: [5, 12, 40, 77], turn: 2), mySeat: 0, players: players, introSeen: true, result: nil)
        #expect(m.seats.map(\.token) == [.circle, .square, .triangle, .diamond])
        #expect(m.seats.map(\.name) == ["나", "컴퓨터 1", "컴퓨터 2", "컴퓨터 3"] && m.seats.map(\.isComputer) == [false, true, true, true])
        #expect(m.seats.map(\.cell) == [5, 12, 40, 77] && m.seats.map(\.isTurn) == [false, false, true, false])
        #expect(m.seats.map(\.id) == [0, 1, 2, 3] && m.mySeat == 0 && m.order == [0, 1, 2, 3] && m.map == .gym)
    }

    @Test("내 차례이고 팝업을 닫았을 때만 굴린다")
    func 내_차례이고_팝업을_닫았을_때만_굴린다() {
        let s = table(players: 2)
        #expect(SnakesSession.model(s, mySeat: 0, players: players, introSeen: true, result: nil).canRoll)
        #expect(!SnakesSession.model(s, mySeat: 0, players: players, introSeen: false, result: nil).canRoll)
        #expect(!SnakesSession.model(s, mySeat: 1, players: players, introSeen: true, result: nil).canRoll)
        var won = table(players: 2, positions: [98, 1])
        won = Snakes.apply(Snakes.Dice(1, 1), to: won)
        #expect(!SnakesSession.model(won, mySeat: 0, players: players, introSeen: true, result: nil).canRoll)
    }

    @Test("시작 팝업은 첫 굴림 전에만 보인다")
    func 시작_팝업은_첫_굴림_전에만() {
        let s = table(players: 2)
        #expect(SnakesSession.model(s, mySeat: 0, players: players, introSeen: false, result: nil).showsIntro)
        #expect(!SnakesSession.model(s, mySeat: 0, players: players, introSeen: true, result: nil).showsIntro)
        let rolled = Snakes.apply(Snakes.Dice(1, 2), to: s)
        #expect(!SnakesSession.model(rolled, mySeat: 0, players: players, introSeen: false, result: nil).showsIntro)
    }

    @Test("파도까지 남은 바퀴는 물놀이장만, 바퀴는 마친 바퀴 + 1이다")
    func 파도와_바퀴() {
        var pool = table(.pool, players: 2)
        pool.rounds = 4
        let m = SnakesSession.model(pool, mySeat: 0, players: players, introSeen: true, result: nil)
        #expect(m.wavesIn == 2 && m.round == 5)
        #expect(SnakesSession.model(table(.moon, players: 2), mySeat: 0, players: players, introSeen: true, result: nil).wavesIn == nil)
    }

    @Test("마지막 굴림의 눈과 사건을 그대로 옮긴다")
    func 마지막_굴림의_눈과_사건() {
        let s = Snakes.apply(Snakes.Dice(2, 3), to: table(players: 2))
        let m = SnakesSession.model(s, mySeat: 0, players: players, introSeen: true, result: nil)
        #expect(m.dice == Snakes.Dice(2, 3) && m.events == s.events && m.result == nil)
        #expect(SnakesSession.model(table(players: 2), mySeat: 0, players: players, introSeen: true, result: nil).dice == nil)
    }

    @Test("view로 만든 모형은 같은 상태로 만든 모형과 online만 다르다")
    func view로_만든_모형이_상태로_만든_모형과_같다() {
        for seed in UInt64(1)...30 {
            let count = 2 + Int(seed % 3)
            let bots: [Bool]? = count > 2 ? (0..<count).map { $0 == count - 1 } : nil
            var s = Snakes.start(map: Snakes.MapID.allCases[Int(seed % 5)], players: count, first: 0, clockwise: true, seed: seed, bots: bots)
            var steps = 0
            while s.winner == nil, steps < 300 {
                s = steps == 7 ? Snakes.leave(1, from: s) : Snakes.roll(s)
                steps += 1
                for mySeat in 0..<count {
                    let a = SnakesSession.model(s, mySeat: mySeat, players: players, introSeen: true, result: nil)
                    let b = SnakesSession.model(view: SnakesWire.State(s), mySeat: mySeat, players: players, introSeen: true, result: nil, online: nil)
                    #expect(a == b, "\(seed) \(steps) \(mySeat)")
                }
            }
        }
        let online = SnakesTableModel.Online(stake: 10_000, present: [0: true, 2: false])
        let m = SnakesSession.model(view: SnakesWire.State(table()), mySeat: 0, players: players, introSeen: true, result: nil, online: online)
        #expect(m?.online == online)
    }

    @Test("나간 좌석은 left이고 차례가 아니다")
    func 나간_좌석은_left이고_차례가_아니다() {
        let s = Snakes.leave(1, from: table(players: 3, turn: 1))
        let m = SnakesSession.model(s, mySeat: 0, players: players, introSeen: true, result: nil)
        #expect(m.seats.map(\.left) == [false, true, false] && m.seats.map(\.isTurn) == [false, false, true])
        let ranked = Snakes.leave(2, from: Snakes.leave(3, from: table(positions: [30, 55, 60, 9])))
        #expect(SnakesSession.ranking(ranked) == [.init(seat: 1, rank: 1, cell: 55), .init(seat: 0, rank: 2, cell: 30),
                                                  .init(seat: 2, rank: 3, cell: 60), .init(seat: 3, rank: 4, cell: 9)])
    }

    @Test("맵 고르기는 서버 이름으로 오간다")
    func 맵_고르기는_서버_이름으로_오간다() {
        #expect(SnakesMapChoice(wire: "random") == .random && SnakesMapChoice(wire: "ice") == .map(.ice) && SnakesMapChoice(wire: "nope") == nil)
        #expect(SnakesMapChoice.map(.moon).wire == "moon" && SnakesMapChoice.random.wire == "random")
    }

    @Test("재생 번호는 굴림 수라 같은 결과의 연속 굴림도 다른 모형이다")
    func 재생_번호는_굴림_수다() {
        let first = Snakes.apply(Snakes.Dice(3, 3), to: table(players: 2, positions: [97, 1]))
        let second = Snakes.apply(Snakes.Dice(3, 3), to: first)
        #expect(first.positions == second.positions && first.events == second.events && first.turn == second.turn)
        let a = SnakesSession.model(first, mySeat: 0, players: players, introSeen: true, result: nil)
        let b = SnakesSession.model(second, mySeat: 0, players: players, introSeen: true, result: nil)
        #expect(a.presentationID == 1 && b.presentationID == 2 && a != b)
    }

    @Test("순위는 이긴 사람이 1등이고 나머지는 칸이 높은 순, 같은 칸은 같은 등수다")
    func 순위() {
        var s = table(positions: [98, 40, 40, 12])
        s = Snakes.apply(Snakes.Dice(1, 1), to: s)
        #expect(SnakesSession.ranking(s) == [.init(seat: 0, rank: 1, cell: 100), .init(seat: 1, rank: 2, cell: 40),
                                             .init(seat: 2, rank: 2, cell: 40), .init(seat: 3, rank: 4, cell: 12)])
        let open = table(players: 3, positions: [30, 55, 30])
        #expect(SnakesSession.ranking(open) == [.init(seat: 1, rank: 1, cell: 55), .init(seat: 0, rank: 2, cell: 30),
                                                .init(seat: 2, rank: 2, cell: 30)])
        let result = SnakesTableModel.Result(won: true, reward: 15_000, ranking: SnakesSession.ranking(s))
        #expect(SnakesSession.model(s, mySeat: 0, players: players, introSeen: true, result: result).result == result)
    }
}
