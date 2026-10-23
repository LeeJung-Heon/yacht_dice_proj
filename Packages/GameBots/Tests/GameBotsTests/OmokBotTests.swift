import Testing
import GameCore
@testable import GameBots

@Suite("오목 컴퓨터")
struct OmokBotTests {
    private typealias M = Omok.Move

    private func board(black: [(Int, Int)], white: [(Int, Int)], next: Int) -> Omok.State {
        var state = Omok.initial()
        for (x, y) in black { state.cells[y * Omok.size + x] = 1 }
        for (x, y) in white { state.cells[y * Omok.size + x] = 2 }
        state.nextSeat = next
        return state
    }

    @Test("어느 단계든 바로 이기는 자리를 둔다", arguments: BotLevel.allCases)
    func 이기기(level: BotLevel) {
        let state = board(black: [(5, 9), (6, 9), (7, 9), (8, 9)], white: [(0, 0), (0, 2), (0, 4), (0, 6)], next: 0)
        var random = SplitMix(seed: 1)
        let move = OmokBot.move(for: state, level: level, using: &random)
        #expect([M(x: 4, y: 9), M(x: 9, y: 9)].contains(move))
    }

    @Test("보통·어려움은 상대가 다음에 이길 자리를 막는다", arguments: [BotLevel.normal, .hard])
    func 막기(level: BotLevel) {
        let state = board(black: [(4, 9), (0, 0), (2, 0), (16, 16)], white: [(5, 9), (6, 9), (7, 9), (8, 9)], next: 0)
        var random = SplitMix(seed: 1)
        #expect(OmokBot.move(for: state, level: level, using: &random) == M(x: 9, y: 9))
    }

    @Test("어려움은 상대의 열린 셋을 막는다")
    func 열린_셋() {
        let state = board(black: [(0, 0), (0, 2)], white: [(7, 9), (8, 9), (9, 9)], next: 0)
        var random = SplitMix(seed: 1)
        #expect([M(x: 6, y: 9), M(x: 10, y: 9)].contains(OmokBot.move(for: state, level: .hard, using: &random)))
    }

    @Test("빈 판의 첫 수는 가운데다", arguments: BotLevel.allCases)
    func 첫_수(level: BotLevel) {
        var random = SplitMix(seed: 1)
        #expect(OmokBot.move(for: Omok.initial(), level: level, using: &random) == M(x: 9, y: 9))
    }

    @Test("어느 단계든 둔 수는 규칙에 맞는다", arguments: BotLevel.allCases)
    func 합법(level: BotLevel) {
        for seed in UInt64(1)...20 {
            var random = SplitMix(seed: seed)
            var state = Omok.initial()
            for _ in 0..<Int.random(in: 10...40, using: &random) {
                guard state.outcome == nil else { break }
                let empty = (0..<Omok.size * Omok.size).filter { state.cells[$0] == 0 }
                let cell = empty.randomElement(using: &random)!
                state = Omok.apply(M(x: cell % Omok.size, y: cell / Omok.size), to: state)
            }
            guard state.outcome == nil else { continue }
            let move = OmokBot.move(for: state, level: level, using: &random)
            #expect(Omok.canApply(move, to: state), "씨앗 \(seed)에서 둘 수 없는 자리 \(move)")
        }
    }

    @Test("어려움이 쉬움을 씨앗 고정 10판 중 8판 이상 이긴다")
    func 단계_차이() {
        var hardWins = 0
        for game in 0..<10 {
            var random = SplitMix(seed: UInt64(100 + game))
            let hardSeat = game % 2
            var state = Omok.initial()
            while state.outcome == nil, let seat = state.nextSeat {
                let level: BotLevel = seat == hardSeat ? .hard : .easy
                state = Omok.apply(OmokBot.move(for: state, level: level, using: &random), to: state)
            }
            if state.outcome == .win(seat: hardSeat) { hardWins += 1 }
        }
        #expect(hardWins >= 8, "어려움이 \(hardWins)판만 이겼다")
    }
}
