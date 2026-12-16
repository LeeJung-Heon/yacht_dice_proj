import Testing
import GameCore
@testable import GameBots

@Suite("사과 게임 컴퓨터")
struct AppleBotTests {
    /// 제한 시간을 실제로 기다리지 않고 간격을 더해 가며 한 판을 둔다. 수는 끝나는 시각 전에만 받는다.
    static func play(seed: UInt64, level: BotLevel) -> Int {
        var random = SplitMix(seed: seed &+ 4_242)
        var state = AppleGame.initial(seed: seed)
        var elapsed = 0
        while true {
            elapsed += AppleBot.thinkMillis(level: level, using: &random)
            guard elapsed < AppleGame.defaultSeconds * 1_000,
                  let move = AppleBot.move(for: state, level: level, using: &random) else { break }
            #expect(AppleGame.canApply(move, to: state))
            state = AppleGame.apply(move, to: state)
        }
        return state.score
    }

    @Test("같은 씨앗·상태·세기면 같은 수와 같은 간격이다", arguments: BotLevel.allCases)
    func 같은_수(level: BotLevel) {
        for seed in UInt64(0)..<20 {
            let state = AppleGame.initial(seed: seed)
            var a = SplitMix(seed: seed), b = SplitMix(seed: seed)
            #expect(AppleBot.move(for: state, level: level, using: &a) == AppleBot.move(for: state, level: level, using: &b))
            #expect(AppleBot.thinkMillis(level: level, using: &a) == AppleBot.thinkMillis(level: level, using: &b))
        }
    }

    @Test("돌려준 수는 끝까지 늘 성립하고 수가 없어지면 nil이다", arguments: BotLevel.allCases)
    func 늘_성립(level: BotLevel) {
        for seed in UInt64(0)..<10 {
            var random = SplitMix(seed: seed)
            var state = AppleGame.initial(seed: seed)
            var turns = 0
            while let move = AppleBot.move(for: state, level: level, using: &random), turns <= state.cells.count {
                #expect(AppleGame.canApply(move, to: state))
                state = AppleGame.apply(move, to: state)
                turns += 1
            }
            #expect(!AppleGame.hasMove(in: state))
        }
    }

    @Test("수가 없는 판(빈 판, 0×0, 전부 9)에서는 nil이다", arguments: BotLevel.allCases)
    func 수_없는_판(level: BotLevel) throws {
        let boards = [
            try #require(AppleGame.State(columns: 3, rows: 2, cells: Array(repeating: 0, count: 6))),
            AppleGame.initial(seed: 1, columns: 0, rows: 0),
            try #require(AppleGame.State(columns: 4, rows: 4, cells: Array(repeating: 9, count: 16))),
        ]
        var random = SplitMix(seed: 3)
        for state in boards {
            #expect(AppleBot.move(for: state, level: level, using: &random) == nil)
        }
    }

    @Test("간격은 세기별 범위 안이고 어려울수록 짧다")
    func 간격() {
        var random = SplitMix(seed: 9)
        for level in BotLevel.allCases {
            let range = AppleBot.tuning(level).think
            for _ in 0..<200 { #expect(range.contains(AppleBot.thinkMillis(level: level, using: &random))) }
        }
        #expect(AppleBot.tuning(.easy).think.lowerBound > AppleBot.tuning(.normal).think.upperBound)
        #expect(AppleBot.tuning(.normal).think.lowerBound > AppleBot.tuning(.hard).think.upperBound)
    }

    @Test("기본 판·기본 제한 시간에서 판 100개의 평균 점수가 쉬움 < 보통 < 어려움이고 세기별 목표의 ±8점 안이다")
    func 평균_점수() {
        var averages: [Double] = []
        for level in BotLevel.allCases {
            let scores = (UInt64(0)..<100).map { Self.play(seed: $0, level: level) }
            let average = Double(scores.reduce(0, +)) / Double(scores.count)
            averages.append(average)
            let target = Double(AppleBot.tuning(level).target)
            #expect(abs(average - target) <= 8, "\(level) 평균 \(average), 목표 \(target)")
            print("APPLE BOT \(level): 평균 \(average), 최소 \(scores.min()!), 최대 \(scores.max()!)")
        }
        #expect(averages[0] < averages[1] && averages[1] < averages[2], "\(averages)")
    }
}
