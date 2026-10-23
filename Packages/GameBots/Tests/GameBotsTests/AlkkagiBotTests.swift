import Testing
import GameCore
@testable import GameBots

@Suite("알까기 컴퓨터")
struct AlkkagiBotTests {
    private typealias P = Alkkagi.Point

    /// 좌석 0(컴퓨터)의 돌 하나가 가장자리 가까운 상대 돌 바로 앞에 있는 판.
    private var pushable: Alkkagi.State {
        Alkkagi.State(stones: [[P(x: 8000, y: 12000), nil, nil, nil, nil],
                               [P(x: 8000, y: 15000), P(x: 2000, y: 9000), nil, nil, nil]],
                      nextSeat: 0, outcome: nil)
    }

    private func dropped(_ simulation: Alkkagi.Simulation, seat: Int) -> Int {
        simulation.events.filter { if case .dropped(let ref) = $0.kind { ref.seat == seat } else { false } }.count
    }

    @Test("배치는 어느 단계든 규칙에 맞는다", arguments: BotLevel.allCases)
    func 배치(level: BotLevel) {
        for seed in UInt64(1)...10 {
            for round in 1...3 {
                for seat in 0..<2 {
                    let empty = [P?](repeating: nil, count: Alkkagi.stonesPerSeat)
                    let state = Alkkagi.State(stones: [empty, empty], placed: [false, false], nextSeat: seat, outcome: nil, roundNumber: round)
                    var random = SplitMix(seed: seed)
                    guard case .setup(let points) = AlkkagiBot.move(for: state, level: level, using: &random) else {
                        Issue.record("배치 단계에 배치가 아닌 수를 두었다"); return
                    }
                    #expect(Alkkagi.placementIsValid(points, seat: seat, map: state.map), "씨앗 \(seed) 라운드 \(round) 좌석 \(seat)")
                }
            }
        }
    }

    @Test("상대 돌을 떨어뜨릴 수 있으면 어려움은 떨어뜨린다")
    func 떨어뜨리기() throws {
        var random = SplitMix(seed: 1)
        guard case .flick(let flick) = AlkkagiBot.move(for: pushable, level: .hard, using: &random) else {
            Issue.record("튕기지 않았다"); return
        }
        #expect(dropped(Alkkagi.simulate(pushable, flick), seat: 1) >= 1)
    }

    @Test("어느 단계든 제 돌만 떨어뜨리는 수는 두지 않는다", arguments: BotLevel.allCases)
    func 자멸_없음(level: BotLevel) {
        for seed in UInt64(1)...5 {
            var random = SplitMix(seed: seed)
            guard case .flick(let flick) = AlkkagiBot.move(for: pushable, level: level, using: &random) else {
                Issue.record("튕기지 않았다"); return
            }
            let simulation = Alkkagi.simulate(pushable, flick)
            #expect(dropped(simulation, seat: 0) <= dropped(simulation, seat: 1), "씨앗 \(seed): 제 돌 \(dropped(simulation, seat: 0))개")
        }
    }

    @Test("라운드가 끝났고 다음 선공이면 다음 라운드를 둔다")
    func 다음_라운드() {
        let state = Alkkagi.State(stones: [[P(x: 8000, y: 3000), nil, nil, nil, nil], [nil, nil, nil, nil, nil]],
                                  nextSeat: 1, outcome: nil, roundWins: [1, 0], roundOutcome: .win(seat: 0))
        var random = SplitMix(seed: 1)
        #expect(AlkkagiBot.move(for: state, level: .normal, using: &random) == .nextRound)
    }

    @Test("어느 단계든 둔 수는 규칙에 맞는다", arguments: BotLevel.allCases)
    func 합법(level: BotLevel) {
        for seed in UInt64(1)...4 {
            var random = SplitMix(seed: seed)
            var state = Alkkagi.standardStart()
            for _ in 0..<Int.random(in: 0...4, using: &random) {
                guard state.phase == .play, let seat = state.nextSeat,
                      let stone = state.stones[seat].indices.filter({ state.stones[seat][$0] != nil }).randomElement(using: &random) else { break }
                let flick = Alkkagi.Flick(stone: stone, dx: Int.random(in: -1000...1000, using: &random),
                                          dy: Int.random(in: 1...1000, using: &random), power: Int.random(in: 100...700, using: &random))
                state = Alkkagi.apply(.flick(flick), to: state)
            }
            guard state.outcome == nil, state.nextSeat != nil else { continue }
            let move = AlkkagiBot.move(for: state, level: level, using: &random)
            #expect(Alkkagi.canApply(move, to: state), "씨앗 \(seed)에서 둘 수 없는 수 \(move)")
        }
    }
}
