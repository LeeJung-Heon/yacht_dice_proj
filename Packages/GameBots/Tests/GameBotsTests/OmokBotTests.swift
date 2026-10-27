import Testing
import GameCore
@testable import GameBots

@Suite("오목 컴퓨터")
struct OmokBotTests {
    @Test func 좌석_1이_흑인_판에서도_이기는_수를_고른다() {
        var state = Omok.initial(Opening(firstSeat: 1, seed: 0))
        for x in 5...8 { state.cells[9 * Omok.size + x] = 1 }
        var random = SplitMix(seed: 1)
        let move = OmokBot.move(for: state, level: .hard, using: &random)
        #expect(Omok.apply(move, to: state).outcome == .win(seat: 1))
    }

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

    @Test("어려움은 열린 넷을 만들 수 있으면 만든다")
    func 열린_넷() {
        // 백 차례, 백은 열린 셋이고 흑은 위협이 없다.
        let state = board(black: [(0, 18), (3, 18), (6, 18)], white: [(7, 5), (8, 5), (9, 5)], next: 1)
        for seed in UInt64(1)...5 {
            var random = SplitMix(seed: seed)
            #expect([M(x: 6, y: 5), M(x: 10, y: 5)].contains(OmokBot.move(for: state, level: .hard, using: &random)))
        }
    }

    /// 두 단계가 흑백을 바꿔 가며 둔 판들에서 앞 단계와 뒷 단계가 이긴 수. 나머지는 판이 다 찬 무승부다.
    private func record(_ strong: BotLevel, over weak: BotLevel, games: Int, seed: UInt64) -> (wins: Int, losses: Int) {
        var wins = 0, losses = 0
        for game in 0..<games {
            var random = SplitMix(seed: seed + UInt64(game))
            let strongSeat = game % 2
            var state = Omok.initial()
            while state.outcome == nil, let seat = state.nextSeat {
                state = Omok.apply(OmokBot.move(for: state, level: seat == strongSeat ? strong : weak, using: &random), to: state)
            }
            if state.outcome == .win(seat: strongSeat) { wins += 1 }
            if state.outcome == .win(seat: 1 - strongSeat) { losses += 1 }
        }
        return (wins, losses)
    }

    @Test("어려움이 보통을 씨앗 고정 20판 중 8판 이상 이기고, 진 판의 세 배 넘게 이긴다")
    func 어려움_보통() {
        // 컴퓨터끼리는 둘 다 잘 막아 판이 다 차는 무승부가 잦으므로, 승패가 난 판에서 어려움이 크게 앞서는지를 본다.
        let result = record(.hard, over: .normal, games: 20, seed: 300)
        #expect(result.wins >= 8 && result.wins > result.losses * 3, "어려움 \(result.wins)승 \(result.losses)패")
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
