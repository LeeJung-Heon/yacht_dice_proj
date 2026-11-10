import Foundation
import Testing
@testable import GameCore
@testable import GameBots

/// 서버 섯다 판정(plpgsql)이 수마다 같은 답을 내는지 맞춰 볼 기준 수열을 만든다. 저장소의
/// `Tools/SQLTests/seotda_vectors.json`과 같아야 통과하고, `SEOTDA_WRITE_VECTORS=1`이면 파일을 다시 쓴다.
@Suite("섯다 기준 수열")
struct SeotdaVectorTests {
    struct Pair: Codable, Equatable {
        var a: String
        var b: String
        var step: Int
        var name: String
        var special: String?
    }

    struct BotPair: Codable, Equatable { var a: String; var b: String; var equity: Double }
    struct BotFirst: Codable, Equatable { var card: String; var equity: Double }
    struct BotTables: Codable, Equatable { var pairs: [BotPair]; var first: [BotFirst] }

    struct Step: Codable, Equatable {
        var seat: Int
        var move: String?
        var leave: Bool?
        /// 시간 초과로 서버가 대신 고른 수다(`seotda_default_move`와 같아야 한다).
        var timeout: Bool?
        /// 수 직전 차례 좌석의 고를 수.
        var options: [SeotdaWire.Option]
        /// 이 수가 낳은 새 섞기(다음 판·재경기)의 더미 순서, 차례대로.
        var decks: [[String]]?
        var state: SeotdaWire.State
        var view: SeotdaWire.View
    }

    struct Game: Codable, Equatable {
        var name: String
        var players: Int
        var chips: [Int]
        var ante: Int
        var dealer: Int
        var clockwise: Bool
        var house: [Bool]?
        var deck: [String]
        var initial: SeotdaWire.State
        var steps: [Step]
    }

    struct Vectors: Codable, Equatable {
        var rulesVersion: Int
        var deck: [String]
        var pairs: [Pair]
        var bot: BotTables
        var games: [Game]
    }

    /// 기준 수열이 꼭 덮어야 하는 판의 특징.
    static let required: [String] = [
        "two_seats", "four_seats", "counterclockwise", "gusa_rematch", "meongteongguri_rematch", "tie_rematch", "double_rematch",
        "amhaeng_catch", "ttaengjabi_catch", "uncontested_round1", "uncontested_round2", "cap_clamp", "stood_up", "match_over",
        "house_human_win", "house_bot_win", "leave_on_turn", "leave_off_turn", "default_check", "default_die",
        // 나간 사람은 그 판에 살아 있으면 상한까지 채워 내고, 이미 다이했으면 더 내지 않는다(P22a).
        "leave_alive", "leave_folded",
    ]

    static let maxSeeds: UInt32 = 20_000
    static let maxGames = 24
    /// `search()`가 고른 씨앗. 엔진이 바뀌어 파일을 다시 쓸 때(`SEOTDA_WRITE_VECTORS=1`) 새로 찾고 출력된 목록으로 고친다.
    static let seeds: [UInt32] = [1, 2, 3, 4, 5, 21, 29, 465, 733]

    /// `rng`로 차례대로 섞은 더미 `count`개.
    static func decks(from rng: UInt64, count: Int) -> [[HwatuCard]] {
        var r = rng
        return (0..<count).map { _ in Seotda.shuffled(&r) }
    }

    /// 지금 차례가 그 수로 낼 돈이 판 한도에 잘렸는가.
    static func clamped(_ move: Seotda.Move, in s: Seotda.State) -> Bool {
        guard let seat = s.turn else { return false }
        let call = Seotda.callAmount(seat, in: s)
        let free: Int = switch move {
        case .die, .check: 0
        case .call: call
        case .ttadang:
            Seotda.roundUp((Seotda.highestRoundBet(in: s) == 0 ? s.ante * 2 : Seotda.highestRoundBet(in: s) * 2) - s.roundBets[seat])
        case .half: call + Seotda.roundUp((s.pot + call) / 2)
        }
        return free > Seotda.amount(move, in: s)
    }

    /// 씨앗 하나로 한 경기를 끝까지 둔다. 사람 좌석은 가끔 나가거나 시간을 넘긴다(서버가 대신 고른다).
    static func play(seed: UInt32) -> (Game, Set<String>) {
        var coin = SplitMix(seed: UInt64(seed) ^ 0x5E07_DA00)
        var random = SplitMix(seed: UInt64(seed))
        let players = 2 + Int(coin.next() % 3)
        // 2좌석 판은 서버도 늘 시계 방향이다(두 사람이면 나누는 순서가 같지만 상태의 방향 값을 맞춘다).
        let turnsClockwise = coin.next() % 2 == 0
        let clockwise = players == 2 ? true : turnsClockwise
        var house = Array(repeating: false, count: players)
        if players > 2 {
            let humans = 2 + Int(coin.next() % UInt64(players - 1))
            var order = Array(0..<players)
            for i in stride(from: players - 1, to: 0, by: -1) { order.swapAt(i, Int(coin.next() % UInt64(i + 1))) }
            for seat in order.dropFirst(humans) { house[seat] = true }
        }
        let ante = [10_000, 20_000, 50_000, 100_000][Int(coin.next() % 4)]
        let chips = (0..<players).map { house[$0] ? ante * 50 : ante * (10 + Int(coin.next() % 41)) }
        let dealer = Int(coin.next() % UInt64(players))
        let levels = (0..<players).map { _ in BotLevel.allCases[Int(coin.next() % 3)] }
        var firstRng = UInt64(seed)
        let deck = Seotda.shuffled(&firstRng)
        var state = Seotda.start(chips: chips, ante: ante, dealer: dealer, clockwise: clockwise, seed: UInt64(seed), house: house)
        let initial = state
        var features: Set<String> = []
        if players == 2 { features.insert("two_seats") }
        if players == 4 { features.insert("four_seats") }
        if !clockwise { features.insert("counterclockwise") }
        var steps: [Step] = []
        var rematches: [Int: Int] = [:]
        while let turn = Seotda.currentSeat(state) {
            let roll = coin.next() % 100
            let humans = (0..<players).filter { state.seated[$0] && !house[$0] }
            var seat = turn
            var move: Seotda.Move?
            var timeout: Bool?
            let next: Seotda.State
            if roll < 2, !humans.isEmpty {
                seat = humans[Int(coin.next() % UInt64(humans.count))]
                features.insert(seat == turn ? "leave_on_turn" : "leave_off_turn")
                features.insert(state.alive[seat] ? "leave_alive" : "leave_folded")
                next = Seotda.leave(seat, from: state)
            } else {
                if roll < 8, !house[turn] {
                    move = Seotda.defaultMove(state)
                    timeout = true
                    features.insert(move == .check ? "default_check" : "default_die")
                } else {
                    move = SeotdaBot.move(for: state, level: levels[turn], using: &random)
                }
                if Self.clamped(move!, in: state) { features.insert("cap_clamp") }
                next = Seotda.apply(move!, to: state)
                precondition(next != state, "둘 수 없는 수 \(move!)")
            }
            var shuffles = 0
            var showdownHands: [SeotdaHand] = []
            for event in next.events {
                switch event {
                case .ante: shuffles += 1
                case .rematch(_, let reason):
                    shuffles += 1
                    rematches[state.handNumber, default: 0] += 1
                    if rematches[state.handNumber] == 2 { features.insert("double_rematch") }
                    if reason == .tie { features.insert("tie_rematch") }
                    if reason == .gusa {
                        features.insert(showdownHands.contains { $0.special == .meongteongguriGusa } ? "meongteongguri_rematch" : "gusa_rematch")
                    }
                case .showdown(let hands, let result):
                    showdownHands = hands.values.map { SeotdaHand.evaluate($0[0], $0[1]) }
                    if case .win(_, let caught) = result {
                        if caught == .amhaengeosa { features.insert("amhaeng_catch") }
                        if caught == .ttaengjabi { features.insert("ttaengjabi_catch") }
                    }
                case .uncontested: features.insert(state.round == 1 ? "uncontested_round1" : "uncontested_round2")
                case .stoodUp(let who) where move != nil || who != seat: features.insert("stood_up")
                case .matchOver: features.insert("match_over")
                case .vanished: features.insert("house_human_win")
                case .refunded: features.insert("house_bot_win")
                default: break
                }
            }
            let drawn = Self.decks(from: state.rng, count: shuffles).map { $0.map(\.rawValue) }
            steps.append(Step(seat: seat, move: move?.rawValue, leave: move == nil ? true : nil, timeout: timeout,
                              options: SeotdaWire.view(state).options, decks: drawn.isEmpty ? nil : drawn,
                              state: SeotdaWire.State(next), view: SeotdaWire.view(next)))
            state = next
            precondition(steps.count < 5000, "끝나지 않는다")
        }
        let game = Game(name: "seed-\(seed)", players: players, chips: chips, ante: ante, dealer: dealer, clockwise: clockwise,
                        house: house, deck: deck.map(\.rawValue), initial: SeotdaWire.State(initial), steps: steps)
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

    static func generate(seeds: [UInt32]) -> (Vectors, missing: [String]) {
        var covered: Set<String> = []
        var games: [Game] = []
        for seed in seeds {
            let (game, features) = play(seed: seed)
            games.append(game)
            covered.formUnion(features)
        }
        let deck = Seotda.deck
        var pairs: [Pair] = []
        var botPairs: [BotPair] = []
        for i in deck.indices {
            for j in deck.indices where j > i {
                let hand = SeotdaHand.evaluate(deck[i], deck[j])
                pairs.append(Pair(a: deck[i].rawValue, b: deck[j].rawValue, step: hand.step, name: hand.name, special: hand.special?.rawValue))
                botPairs.append(BotPair(a: deck[i].rawValue, b: deck[j].rawValue, equity: SeotdaBot.equity([deck[i], deck[j]])))
            }
        }
        let first = deck.map { BotFirst(card: $0.rawValue, equity: SeotdaBot.equity([$0])) }
        return (Vectors(rulesVersion: Seotda.rulesVersion, deck: deck.map(\.rawValue), pairs: pairs,
                        bot: BotTables(pairs: botPairs, first: first), games: games),
                required.filter { !covered.contains($0) })
    }

    static var fileURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tools/SQLTests/seotda_vectors.json")
    }

    @Test("기준 수열이 규칙의 특징을 모두 덮고 저장소 파일과 같다")
    func 기준_수열() throws {
        let write = ProcessInfo.processInfo.environment["SEOTDA_WRITE_VECTORS"] == "1"
        let seeds = write ? Self.search() : Self.seeds
        if write { print("섯다 기준 수열 씨앗: \(seeds)") }
        let (vectors, missing) = Self.generate(seeds: seeds)
        #expect(missing.isEmpty, "덮지 못한 특징: \(missing)")
        #expect(!vectors.games.isEmpty && vectors.games.count <= Self.maxGames, "고른 판이 \(vectors.games.count)판이다")
        #expect(vectors.pairs.count == 190 && vectors.bot.pairs.count == 190 && vectors.bot.first.count == 20)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(vectors)
        if write { try data.write(to: Self.fileURL) }
        let saved = try? Data(contentsOf: Self.fileURL)
        #expect(saved == data, "Tools/SQLTests/seotda_vectors.json이 엔진과 다르다. SEOTDA_WRITE_VECTORS=1로 다시 만든다.")
    }

    @Test("수열의 수마다 상태를 다시 두면 같은 상태이고 view는 그 상태의 공개 투영이다")
    func 수열을_다시_둔다() throws {
        let (vectors, _) = Self.generate(seeds: Self.seeds.isEmpty ? [1, 2, 3] : Array(Self.seeds.prefix(4)))
        for game in vectors.games {
            var state = Seotda.start(chips: game.chips, ante: game.ante, dealer: game.dealer, clockwise: game.clockwise,
                                     seed: UInt64(game.name.dropFirst(5))!, house: game.house)
            #expect(SeotdaWire.State(state) == game.initial)
            for step in game.steps {
                #expect(SeotdaWire.view(state).options == step.options)
                state = step.leave == true ? Seotda.leave(step.seat, from: state)
                    : Seotda.apply(Seotda.Move(rawValue: step.move!)!, to: state)
                #expect(SeotdaWire.State(state) == step.state)
                #expect(SeotdaWire.view(state) == step.view)
            }
        }
    }
}
