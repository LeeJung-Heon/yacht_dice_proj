import Testing
import GameCore
@testable import GameBots

@Suite("섯다 컴퓨터")
struct SeotdaBotTests {
    private let man = 10_000

    /// 단계를 좌석마다 주고 경기를 끝까지 둔다. 이긴 좌석을 돌려준다.
    private func playOut(seed: UInt64, levels: [BotLevel], dealer: Int = 0) -> Int {
        var state = Seotda.start(chips: Array(repeating: 20 * man, count: levels.count), ante: man, dealer: dealer,
                                 clockwise: seed % 2 == 0, seed: seed)
        var random = SplitMix(seed: seed &* 31 &+ 7)
        var moves = 0
        while let seat = Seotda.currentSeat(state) {
            let move = SeotdaBot.move(for: state, level: levels[seat], using: &random)
            precondition(Seotda.legalMoves(state).contains(move), "둘 수 없는 수 \(move)")
            state = Seotda.apply(move, to: state)
            moves += 1
            precondition(moves < 40_000, "경기가 끝나지 않는다")
        }
        return Seotda.winner(state) ?? -1
    }

    /// 무작위 합법 수로 판을 진행하며 차례가 있는 상태를 모은다.
    private func sampleStates(count: Int) -> [Seotda.State] {
        var states: [Seotda.State] = []
        var seed: UInt64 = 1
        while states.count < count {
            let players = 2 + Int(seed % 3)
            var s = Seotda.start(chips: Array(repeating: 20 * man, count: players), ante: man, dealer: 0, clockwise: true, seed: seed)
            var random = SplitMix(seed: seed)
            for _ in 0..<40 {
                guard Seotda.currentSeat(s) != nil else { break }
                states.append(s)
                let moves = Seotda.legalMoves(s)
                s = Seotda.apply(moves[Int(random.next() % UInt64(moves.count))], to: s)
            }
            seed += 1
        }
        return states
    }

    @Test("세 단계 모두 늘 합법 수를 고른다", arguments: BotLevel.allCases)
    func 합법(level: BotLevel) {
        var random = SplitMix(seed: 9)
        for state in sampleStates(count: 2000) {
            #expect(Seotda.legalMoves(state).contains(SeotdaBot.move(for: state, level: level, using: &random)))
        }
    }

    @Test("남의 패와 더미를 바꿔도 같은 수를 고른다", arguments: BotLevel.allCases)
    func 숨은_정보(level: BotLevel) {
        for (index, state) in sampleStates(count: 600).enumerated() {
            guard let seat = Seotda.currentSeat(state) else { continue }
            // 내 패를 뺀 나머지 패를 남의 손과 더미에 다시 섞어 나눈다.
            var hidden = (state.hands.indices.filter { $0 != seat }.flatMap { state.hands[$0] } + state.deck).reversed() as [HwatuCard]
            var swapped = state
            for other in state.hands.indices where other != seat {
                swapped.hands[other] = Array(hidden.prefix(state.hands[other].count))
                hidden.removeFirst(state.hands[other].count)
            }
            swapped.deck = hidden
            var a = SplitMix(seed: UInt64(index)), b = SplitMix(seed: UInt64(index))
            #expect(SeotdaBot.move(for: state, level: level, using: &a) == SeotdaBot.move(for: swapped, level: level, using: &b))
        }
    }

    @Test("둘·셋·넷이 단계를 섞어 앉은 300경기가 끝난다")
    func 끝까지() {
        let all = BotLevel.allCases
        for game in 0..<300 {
            let players = 2 + game % 3
            let levels = (0..<players).map { all[($0 + game) % all.count] }
            #expect(playOut(seed: UInt64(10_000 + game), levels: levels, dealer: game % players) >= 0)
        }
    }

    /// `strong`가 좌석과 선을 번갈아 가며 둘이서 `weak`를 이긴 비율.
    private func winRate(_ strong: BotLevel, over weak: BotLevel, games: Int) -> Double {
        var wins = 0
        for game in 0..<games {
            let seat = game % 2
            var levels = [weak, weak]
            levels[seat] = strong
            if playOut(seed: UInt64(50_000 + game), levels: levels, dealer: (game / 2) % 2) == seat { wins += 1 }
        }
        return Double(wins) / Double(games)
    }

    @Test("어려움이 쉬움을 60% 이상 이긴다")
    func 어려움() {
        #expect(winRate(.hard, over: .easy, games: 200) >= 0.6)
    }

    @Test("보통이 쉬움을 55% 이상 이긴다")
    func 보통() {
        #expect(winRate(.normal, over: .easy, games: 200) >= 0.55)
    }
}
