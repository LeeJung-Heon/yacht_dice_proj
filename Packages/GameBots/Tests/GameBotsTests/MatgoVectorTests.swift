import Foundation
import Testing
import GameCore
@testable import GameBots

/// 서버 맞고 판정(plpgsql)이 수마다 같은 답을 내는지 맞춰 볼 기준 수열을 만든다. 저장소의
/// `Tools/SQLTests/matgo_vectors.json`과 같아야 통과하고, `MATGO_WRITE_VECTORS=1`이면 파일을 다시 쓴다.
@Suite("맞고 기준 수열")
struct MatgoVectorTests {
    struct Card: Codable, Equatable {
        var id: String
        var ord: Int
        var month: Int
        var kind: String
        var dan: String?
    }

    struct Step: Codable, Equatable {
        var seat: Int
        var move: MatgoWire.Move
        /// 수 직전 상태의 합법 수 개수.
        var legalCount: Int
        /// 이 수가 나가리를 낳았을 때 다음 판을 나눈 48장 순서.
        var redeal: [HwatuCard]?
        var state: MatgoWire.State
        var view: MatgoWire.View
        var scores: [Int]
    }

    struct Game: Codable, Equatable {
        var name: String
        var dealer: Int
        var deck: [HwatuCard]
        var initial: MatgoWire.State
        var steps: [Step]
        var result: MatgoWire.Result
    }

    struct Vectors: Codable, Equatable {
        var rulesVersion: Int
        var cards: [Card]
        var games: [Game]
    }

    /// 기준 수열이 꼭 덮어야 하는 판의 특징.
    static let required: [String] = [
        "event.ppeok", "event.jjok", "event.ttadak", "event.sseul", "event.stolePi", "event.shake", "event.bomb",
        "event.go", "event.nagari", "nagari.2", "nagari.4", "nagari.8",
        "chongtong.win", "chongtong.continue", "choose.played", "choose.flipped", "gukjin.pi", "gukjin.yeol",
        "mult.piBak", "mult.gwangBak", "mult.meongTta", "mult.shake", "mult.bomb", "mult.goBak",
        "go3", "autostop", "flip",
        // 19b 최종 검토가 짚은, 처음 고른 판들이 덮지 못한 갈래. 마지막 차례의 뻑은 넣지 않는다: 같은 월 패는 둘이나 넷씩만
        // 먹은 패로 빠져 남은 장수가 늘 짝수인데, 그 뻑은 바닥·손·더미에 석 장이 남아야 하므로 일어날 수 없다.
        "steal.ssangpi", "steal.gukjin", "shake4", "chongtong.win.second", "last.jjok", "last.ttadak",
    ]

    static let maxSeeds: UInt32 = 50_000
    static let maxGames = 32
    /// `search()`가 고른 씨앗. 엔진이 바뀌어 파일을 다시 쓸 때(`MATGO_WRITE_VECTORS=1`) 새로 찾고 출력된 목록으로 고친다.
    static let seeds: [UInt32] = [1, 2, 3, 4, 6, 11, 15, 25, 26, 37, 40, 43, 47, 48, 90, 187, 195, 236, 397, 421, 476, 1098, 17019, 18081]

    /// 씨앗 하나로 한 경기(나가리면 이어서)를 끝까지 둔다. 총통·국진은 씨앗 동전으로 고른다.
    static func play(seed: UInt32) -> (Game, Set<String>) {
        let levels = [BotLevel.allCases[Int(seed % 3)], BotLevel.allCases[Int((seed / 3) % 3)]]
        var state = Matgo.initial(Opening(firstSeat: Int(seed % 2), seed: seed))
        let initial = state
        var random = SplitMix(seed: UInt64(seed))
        var coin = SplitMix(seed: UInt64(seed) ^ 0xC0FFEE)
        var steps: [Step] = []
        var features: Set<String> = []
        while Matgo.outcome(state) == nil {
            let seat = Matgo.currentSeat(state)!
            let move: Matgo.Move
            switch state.phase {
            case .chongtong: move = .chongtong(win: coin.next() % 2 == 0)
            case .gukjin: move = .gukjin(asPi: coin.next() % 2 == 0)
            default: move = MatgoBot.move(for: state, level: levels[seat], using: &random)
            }
            precondition(Matgo.canApply(move, to: state), "둘 수 없는 수 \(move)")
            if case .chooseFloor = state.phase, let stage = state.pending?.stage {
                features.insert(stage == .flipped ? "choose.flipped" : "choose.played")
            }
            switch move {
            case .chongtong(let win):
                features.insert(win ? "chongtong.win" : "chongtong.continue")
                if win, seat != state.dealer { features.insert("chongtong.win.second") }
            case .gukjin(let asPi): features.insert(asPi ? "gukjin.pi" : "gukjin.yeol")
            case .flip: features.insert("flip")
            default: break
            }
            let legalCount = Matgo.legalMoves(state).count
            let next = Matgo.apply(move, to: state)
            var redeal: [HwatuCard]?
            // 마지막 패를 뒤집은 수다. 아무도 스톱하지 못했으면 같은 수에 나가리로 새로 나누므로 그 경우도 넣는다.
            let lastFlip = state.deck.count == 1 && (next.deck.isEmpty || next.events.contains { if case .nagari = $0 { true } else { false } })
            for event in next.events {
                features.insert("event." + MatgoWire.Event(event).type)
                switch event {
                case .stolePi(_, let card) where card.kind == .ssangpi: features.insert("steal.ssangpi")
                case .stolePi(_, let card) where card.isGukjin: features.insert("steal.gukjin")
                case .shake(_, let cards) where cards.count == 4: features.insert("shake4")
                case .jjok where lastFlip: features.insert("last.jjok")
                case .ttadak where lastFlip: features.insert("last.ttadak")
                default: break
                }
                if case .nagari(let multiplier) = event {
                    features.insert("nagari.\(multiplier)")
                    redeal = Matgo.dealtOrder(next)
                }
                if case .go(_, let count) = event, count >= 3 { features.insert("go3") }
            }
            let wire = MatgoWire.State(next)
            steps.append(Step(seat: seat, move: MatgoWire.Move(move), legalCount: legalCount, redeal: redeal,
                              state: wire, view: MatgoWire.view(wire),
                              scores: [Matgo.score(next, seat: 0).total, Matgo.score(next, seat: 1).total]))
            state = next
            precondition(steps.count < 5000, "끝나지 않는다")
        }
        let result = Matgo.result(state)!
        for kind in result.multipliers { features.insert("mult." + kind.rawValue) }
        if state.deck.isEmpty, let last = steps.last?.move.type, last != "stop", last != "chongtong" {
            features.insert("autostop")
        }
        let game = Game(name: "seed-\(seed)", dealer: initial.dealer, deck: Matgo.dealtOrder(initial),
                        initial: MatgoWire.State(initial), steps: steps, result: MatgoWire.Result(result))
        return (game, features)
    }

    /// 씨앗 순서대로 새 특징을 더하는 판만 골라 모든 특징을 덮는 씨앗 목록.
    static func search() -> [UInt32] {
        var covered: Set<String> = []
        var chosen: [UInt32] = []
        var seed: UInt32 = 1
        while seed <= maxSeeds, !Set(required).isSubset(of: covered) {
            let features = play(seed: seed).1
            if !features.subtracting(covered).intersection(required).isEmpty {
                chosen.append(seed)
                covered.formUnion(features)
            }
            seed += 1
        }
        return chosen
    }

    /// 씨앗 목록의 판으로 기준 수열을 만든다. 덮지 못한 특징을 함께 돌려준다.
    static func generate(seeds: [UInt32]) -> (Vectors, missing: [String]) {
        var covered: Set<String> = []
        var games: [Game] = []
        for seed in seeds {
            let (game, features) = play(seed: seed)
            games.append(game)
            covered.formUnion(features)
        }
        let cards = HwatuCard.allCases.enumerated().map { index, card in
            Card(id: card.rawValue, ord: index, month: card.month, kind: card.kind.rawValue, dan: card.dan?.rawValue)
        }
        return (Vectors(rulesVersion: Matgo.rulesVersion, cards: cards, games: games),
                required.filter { !covered.contains($0) })
    }

    static var fileURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tools/SQLTests/matgo_vectors.json")
    }

    @Test("기준 수열이 규칙의 특징을 모두 덮고 저장소 파일과 같다")
    func 기준_수열() throws {
        let write = ProcessInfo.processInfo.environment["MATGO_WRITE_VECTORS"] == "1"
        let seeds = write ? Self.search() : Self.seeds
        if write { print("맞고 기준 수열 씨앗: \(seeds)") }
        let (vectors, missing) = Self.generate(seeds: seeds)
        #expect(missing.isEmpty, "덮지 못한 특징: \(missing)")
        #expect(vectors.games.count <= Self.maxGames, "고른 판이 \(vectors.games.count)판이다")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(vectors)
        if write { try data.write(to: Self.fileURL) }
        let saved = try? Data(contentsOf: Self.fileURL)
        #expect(saved == data, "Tools/SQLTests/matgo_vectors.json이 엔진과 다르다. MATGO_WRITE_VECTORS=1로 다시 만든다.")
    }
}
