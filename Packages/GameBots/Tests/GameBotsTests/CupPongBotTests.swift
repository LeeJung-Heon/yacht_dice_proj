import Testing
import GameCore
@testable import GameBots

@Suite("컵퐁 컴퓨터")
struct CupPongBotTests {
    private let full = Array(repeating: true, count: CupPong.cupCount)

    /// 좌석 0이 던질 차례이고 상대(좌석 1) 컵이 `cups`인 판.
    private func state(cups: [Bool]) -> CupPong.State {
        var state = CupPong.initial()
        state.cups[1] = cups
        return state
    }

    @Test("꽉 찬 컵을 상대로 넣는 비율이 단계별 목표 안이다",
          arguments: [(BotLevel.easy, 0.10...0.35), (BotLevel.normal, 0.30...0.60), (BotLevel.hard, 0.55...0.85)])
    func 넣는_비율(level: BotLevel, target: ClosedRange<Double>) {
        var random = SplitMix(seed: 2026)
        let rack = state(cups: full)
        var hits = 0
        for _ in 0..<200 {
            let shot = CupPongBot.shot(for: rack, level: level, using: &random)
            if CupPong.simulate(shot, against: full).landing.cup != nil { hits += 1 }
        }
        let rate = Double(hits) / 200
        #expect(target.contains(rate), "\(level) 넣는 비율 \(rate)")
    }

    @Test("컵이 하나 남으면 그 컵을 노린다")
    func 마지막_컵() {
        var cups = Array(repeating: false, count: CupPong.cupCount)
        cups[4] = true
        var random = SplitMix(seed: 7)
        var hits = 0
        for _ in 0..<50 where CupPong.simulate(CupPongBot.shot(for: state(cups: cups), level: .hard, using: &random), against: cups).landing.cup == 4 {
            hits += 1
        }
        #expect(Double(hits) / 50 >= 0.5, "마지막 컵에 \(hits)/50")
    }

    @Test("어느 단계든 던지기는 규칙 범위 안이다", arguments: BotLevel.allCases)
    func 범위(level: BotLevel) {
        var random = SplitMix(seed: 3)
        for _ in 0..<100 {
            #expect(CupPong.canApply(CupPongBot.shot(for: state(cups: full), level: level, using: &random), to: state(cups: full)))
        }
    }
}
