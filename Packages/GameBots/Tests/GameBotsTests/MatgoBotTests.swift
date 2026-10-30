import Testing
import GameCore
@testable import GameBots

@Suite("맞고 컴퓨터")
struct MatgoBotTests {
    /// 두 좌석에 단계를 주고 한 판(나가리면 이어서)을 끝까지 둔다. 이긴 좌석을 돌려준다.
    private func playOut(seed: UInt32, levels: [BotLevel], firstSeat: Int) -> Int {
        var state = Matgo.initial(Opening(firstSeat: firstSeat, seed: seed))
        var random = SplitMix(seed: UInt64(seed))
        var steps = 0
        while Matgo.outcome(state) == nil {
            let seat = Matgo.currentSeat(state)!
            let move = MatgoBot.move(for: state, level: levels[seat], using: &random)
            precondition(Matgo.canApply(move, to: state), "둘 수 없는 수 \(move)")
            state = Matgo.apply(move, to: state)
            steps += 1
            precondition(steps < 5000, "끝나지 않는다")
        }
        guard case .win(let seat) = Matgo.outcome(state)! else { return -1 }
        return seat
    }

    @Test("세 단계 모두 합법 수만 골라 300판을 끝까지 둔다", arguments: BotLevel.allCases)
    func 끝까지(level: BotLevel) {
        for seed in UInt32(1)...100 {
            #expect(playOut(seed: seed, levels: [level, .easy], firstSeat: Int(seed % 2)) >= 0)
            #expect(playOut(seed: seed &+ 1000, levels: [.normal, level], firstSeat: 0) >= 0)
            #expect(playOut(seed: seed &+ 2000, levels: [level, .hard], firstSeat: 1) >= 0)
        }
    }

    /// `strong`가 좌석과 선을 번갈아 가며 `weak`를 이긴 비율.
    private func winRate(_ strong: BotLevel, over weak: BotLevel, games: Int) -> Double {
        var wins = 0
        for game in 0..<games {
            let seat = game % 2
            var levels = [weak, weak]
            levels[seat] = strong
            if playOut(seed: UInt32(5000 + game), levels: levels, firstSeat: (game / 2) % 2) == seat { wins += 1 }
        }
        return Double(wins) / Double(games)
    }

    @Test("어려움은 쉬움을 65% 넘게, 보통은 쉬움을 55% 넘게 이긴다")
    func 세기() {
        let hard = winRate(.hard, over: .easy, games: 200)
        let normal = winRate(.normal, over: .easy, games: 200)
        #expect(hard >= 0.65, "어려움 \(hard)")
        #expect(normal >= 0.55, "보통 \(normal)")
    }

    @Test("상대 손패와 더미의 내용을 바꿔도 같은 수를 고른다(보이는 것만 본다)", arguments: BotLevel.allCases)
    func 숨긴_정보(level: BotLevel) {
        for seed in UInt32(1)...30 {
            var state = Matgo.initial(Opening(firstSeat: 0, seed: seed))
            var random = SplitMix(seed: 9)
            // 몇 수 두어 판 중간으로 간다.
            for _ in 0..<Int(seed % 9) where Matgo.outcome(state) == nil {
                state = Matgo.apply(MatgoBot.move(for: state, level: .normal, using: &random), to: state)
            }
            guard let seat = Matgo.currentSeat(state) else { continue }
            let other = 1 - seat
            // 상대가 흔들어 보인 패는 그대로 두고, 나머지 상대 손패와 더미를 서로 섞는다.
            let shown = state.hands[other].filter { state.shown[other].contains($0) }
            var unknown = state.hands[other].filter { !shown.contains($0) } + state.deck
            unknown.reverse()
            var swapped = state
            let handCount = state.hands[other].count - shown.count
            swapped.hands[other] = shown + Array(unknown.prefix(handCount))
            swapped.deck = Array(unknown.dropFirst(handCount))
            var a = SplitMix(seed: UInt64(seed)), b = SplitMix(seed: UInt64(seed))
            #expect(MatgoBot.move(for: state, level: level, using: &a) == MatgoBot.move(for: swapped, level: level, using: &b))
        }
    }

    @Test("보통·어려움은 바닥 석 장을 넉 장으로 먹을 수 있으면 먹는다", arguments: [BotLevel.normal, .hard])
    func 넉_장(level: BotLevel) {
        var state = Matgo.State(dealer: 0, hands: [[.m01Hongdan, .m05Pi1], [.m06Pi1]],
                                floor: [.m01Gwang, .m01Pi1, .m01Pi2, .m02Pi1], deck: [.m03Pi1, .m04Pi1], rng: 1)
        state.captured = [[], HwatuCard.allCases.filter { ![.m01Hongdan, .m05Pi1, .m06Pi1, .m01Gwang, .m01Pi1, .m01Pi2, .m02Pi1, .m03Pi1, .m04Pi1].contains($0) }]
        var random = SplitMix(seed: 1)
        #expect(MatgoBot.move(for: state, level: level, using: &random) == .play(.m01Hongdan, shake: false))
    }
}
