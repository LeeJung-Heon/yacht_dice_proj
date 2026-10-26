import Testing
import GameCore
@testable import GameBots

@Suite("활쏘기 컴퓨터")
struct ArcheryBotTests {
    @Test("쉬움도 먼 라운드에서 맞히고 단계마다 명중률을 유지한다", arguments: BotLevel.allCases)
    func hitsByRound(level: BotLevel) {
        var hits = [0, 0, 0], points = [0, 0, 0]
        for seed in UInt32(0)..<100 {
            var random = SplitMix(seed: UInt64(seed) + 19_264)
            var state = Archery.apply(.start(seed: seed, firstSeat: 0), to: Archery.initial())
            for turn in 0..<18 {
                state = Archery.apply(ArcheryBot.move(for: state, level: level, using: &random), to: state)
                let score = state.lastResult?.points ?? 0
                if score > 0 { hits[turn / 6] += 1 }
                points[turn / 6] += score
            }
        }
        let minimum = level == .easy ? [360, 300, 180] : level == .normal ? [420, 390, 360] : [480, 480, 480]
        for round in 0..<3 {
            #expect(hits[round] >= minimum[round], "\(level) \(round + 1)R 명중 \(hits[round])/600")
        }
        print("ARCHERY BOT \(level): hits=\(hits), average=\(points.map { Double($0) / 600 })")
    }

    @Test("모든 단계는 모든 라운드에 합법적으로 쏘고 판을 끝낸다", arguments: BotLevel.allCases)
    func legal(level: BotLevel) {
        var random = SplitMix(seed: 12)
        var state = Archery.apply(.start(seed: 12, firstSeat: 0), to: Archery.initial())
        for _ in 0..<100 where state.outcome == nil {
            let move = ArcheryBot.move(for: state, level: level, using: &random)
            #expect(Archery.canApply(move, to: state))
            state = Archery.apply(move, to: state)
        }
        #expect(state.outcome != nil)
        #expect(state.turnIndex >= 18)
    }

    @Test("고정 씨앗 30판에서 높은 단계가 20판 이상 이긴다",
          arguments: [(BotLevel.hard, BotLevel.normal), (BotLevel.normal, BotLevel.easy)])
    func levels(stronger: BotLevel, weaker: BotLevel) {
        var wins = 0
        for seed in UInt32(0)..<30 {
            var random = SplitMix(seed: UInt64(seed) + 2026)
            var state = Archery.apply(.start(seed: seed, firstSeat: Int(seed % 2)), to: Archery.initial())
            for _ in 0..<100 where state.outcome == nil {
                let level = state.nextSeat == 0 ? stronger : weaker
                state = Archery.apply(ArcheryBot.move(for: state, level: level, using: &random), to: state)
            }
            #expect(state.outcome != nil)
            if state.outcome == .win(seat: 0) { wins += 1 }
        }
        #expect(wins >= 20, "\(stronger) 대 \(weaker): \(wins)/30승")
    }

    @Test("평균 점수는 단계마다 높아지고 어려움도 한 발 평균 8점 이하이다")
    func averages() {
        var averages: [Double] = []
        for level in BotLevel.allCases {
            var total = 0
            for seed in UInt32(0)..<30 {
                var random = SplitMix(seed: UInt64(seed) + 600)
                var state = Archery.apply(.start(seed: seed, firstSeat: 0), to: Archery.initial())
                for _ in 0..<18 {
                    state = Archery.apply(ArcheryBot.move(for: state, level: level, using: &random), to: state)
                }
                total += state.totals.reduce(0, +)
            }
            averages.append(Double(total) / 540)
        }
        #expect(averages[0] < averages[1], "\(averages)")
        #expect(averages[1] < averages[2], "\(averages)")
        #expect(averages[2] <= 8, "\(averages)")
        #expect(averages[2] >= 5, "\(averages)")
    }
}
