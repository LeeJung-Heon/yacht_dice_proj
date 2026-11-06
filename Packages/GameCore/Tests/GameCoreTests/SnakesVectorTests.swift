import Foundation
import Testing
@testable import GameCore

/// 서버 뱀주사위 판정(plpgsql)이 굴림마다 같은 답을 내는지 맞춰 볼 기준 수열을 만든다. 저장소의
/// `Tools/SQLTests/snakes_vectors.json`과 같아야 통과하고, `SNAKES_WRITE_VECTORS=1`이면 파일을 다시 쓴다.
@Suite("뱀주사위 기준 수열")
struct SnakesVectorTests {
    struct Map: Codable, Equatable {
        var id: String
        var ups: [[Int]]
        var downs: [[Int]]
        var iceRuns: [[Int]]
        var water: [[Int]]
        var conveyors: [Int]
        var craters: [Int]
    }
    struct Walk: Codable, Equatable { var from: Int; var steps: Int; var path: [Int] }
    struct Step: Codable, Equatable {
        var seat: Int
        /// 이 걸음에 서버가 넣을 눈(굴림 걸음). 나가기 걸음은 nil이다.
        var dice: Snakes.Dice?
        var leave: Bool?
        var state: SnakesWire.State
        var ranks: [Int]
    }
    struct Game: Codable, Equatable {
        var name: String
        var map: String
        var players: Int
        var first: Int
        var clockwise: Bool
        var bots: [Bool]?
        var initial: SnakesWire.State
        var steps: [Step]
    }
    struct Vectors: Codable, Equatable {
        var rulesVersion: Int
        var maps: [Map]
        var walks: [Walk]
        var games: [Game]
    }

    /// 기준 수열이 꼭 덮어야 하는 판의 특징.
    static let required: [String] = [
        "two_seats", "three_seats", "four_seats", "counterclockwise", "climb", "descend", "bounce", "bounce_then_path", "double",
        "double_chain3", "exact_win", "double_win", "stacked", "ice_slide", "ice_slide_path", "ice_end_stop", "wave_push", "wave_empty",
        "conveyor", "conveyor_skips_path", "crater", "path_onto_crater", "computer_wins", "leave_on_turn", "leave_off_turn",
        "leave_first_seat", "leave_ends_round", "last_standing_with_bots", "last_standing_humans",
    ]
    static let maxSeeds: UInt64 = 20_000
    static let maxGames = 30

    static func maps() -> [Map] {
        Snakes.MapID.allCases.map { id in
            let m = SnakesMap.of(id)
            return Map(id: id.rawValue, ups: m.ups.sorted { $0.key < $1.key }.map { [$0.key, $0.value] },
                       downs: m.downs.sorted { $0.key < $1.key }.map { [$0.key, $0.value] }, iceRuns: m.iceRuns,
                       water: m.water.map { [$0.lowerBound, $0.upperBound] }, conveyors: m.conveyors.sorted(), craters: m.craters.sorted())
        }
    }

    static func walks() -> [Walk] {
        var all = (90...99).flatMap { from in (2...12).map { Walk(from: from, steps: $0, path: Snakes.walkPath(from: from, steps: $0)) } }
        var coin: UInt64 = 0x51A4_E500
        for _ in 0..<40 {
            let from = 1 + Int(Snakes.next(&coin) % 89), steps = 2 + Int(Snakes.next(&coin) % 11)
            all.append(Walk(from: from, steps: steps, path: Snakes.walkPath(from: from, steps: steps)))
        }
        return all
    }

    /// 씨앗 하나로 한 판을 끝까지 둔다. 굴림마다 1/40로 남은 사람 하나가 나간다.
    static func play(seed: UInt64) -> (Game, Set<String>) {
        var coin = seed ^ 0x5A4E_4B45
        let map = Snakes.MapID.allCases[Int(seed % 5)]
        let players = 2 + Int(Snakes.next(&coin) % 3)
        // 2좌석 판은 서버도 늘 시계 방향이다.
        let turnsClockwise = Snakes.next(&coin) % 2 == 0
        let clockwise = players == 2 ? true : turnsClockwise
        var bots: [Bool]? = nil
        if players > 2 {
            let humans = 2 + Int(Snakes.next(&coin) % UInt64(players - 1))
            var order = Array(0..<players)
            for i in stride(from: players - 1, to: 0, by: -1) { order.swapAt(i, Int(Snakes.next(&coin) % UInt64(i + 1))) }
            var flags = Array(repeating: false, count: players)
            for seat in order.dropFirst(humans) { flags[seat] = true }
            bots = flags
        }
        let first = Int(Snakes.next(&coin) % UInt64(players))
        let board = SnakesMap.of(map)
        var state = Snakes.start(map: map, players: players, first: first, clockwise: clockwise, seed: seed, bots: bots)
        let initial = SnakesWire.State(state)
        var steps: [Step] = []
        var features: Set<String> = []
        features.insert(["two_seats", "three_seats", "four_seats"][players - 2])
        if !clockwise { features.insert("counterclockwise") }
        var chain = 0
        while Snakes.winner(state) == nil, steps.count < 3000 {
            let humans = Snakes.active(state).filter { bots?[$0] != true }
            if Snakes.next(&coin) % 40 == 0, !humans.isEmpty {
                let who = humans[Int(Snakes.next(&coin) % UInt64(humans.count))]
                let turn = state.turn
                state = Snakes.leave(who, from: state)
                features.insert(who == turn ? "leave_on_turn" : "leave_off_turn")
                if who == first { features.insert("leave_first_seat") }
                if state.events.contains(where: { if case .roundEnded = $0 { true } else { false } }) { features.insert("leave_ends_round") }
                chain = 0
                steps.append(Step(seat: who, dice: nil, leave: true, state: SnakesWire.State(state), ranks: Snakes.ranks(state)))
            } else {
                guard let seat = state.turn else { break }
                var r = state.rng
                let dice = Snakes.dice(&r)
                state = Snakes.roll(state)
                let events = state.events
                func has(_ test: (Snakes.Event) -> Bool) -> Bool { events.contains(where: test) }
                let path = has { if case .climbed = $0 { true } else if case .descended = $0 { true } else { false } }
                if has({ if case .climbed = $0 { true } else { false } }) { features.insert("climb") }
                if has({ if case .descended = $0 { true } else { false } }) { features.insert("descend") }
                if has({ $0 == .bounced(seat: seat) }) { features.insert("bounce"); if path { features.insert("bounce_then_path") } }
                if has({ $0 == .double(seat: seat) }) { chain += 1; features.insert("double"); if chain >= 3 { features.insert("double_chain3") } }
                else { chain = 0 }
                if has({ $0 == .won(seat: seat) }) {
                    features.insert("exact_win")
                    if dice.isDouble { features.insert("double_win") }
                    if bots?[seat] == true { features.insert("computer_wins") }
                }
                if has({ if case .stacked = $0 { true } else { false } }) { features.insert("stacked") }
                if has({ if case .iceSlid = $0 { true } else { false } }) { features.insert("ice_slide"); if path { features.insert("ice_slide_path") } }
                else if map == .ice, case .walked(_, let walked)? = events.first(where: { if case .walked = $0 { true } else { false } }),
                        let end = walked.last, board.iceRun(containing: end)?.last == end { features.insert("ice_end_stop") }
                for event in events {
                    switch event {
                    case .wave(let pushes): features.insert(pushes.isEmpty ? "wave_empty" : "wave_push")
                    case .conveyed(_, let moved):
                        features.insert("conveyor")
                        if let end = moved.last, board.path(at: end) != nil { features.insert("conveyor_skips_path") }
                    case .cratered: features.insert("crater")
                    case .climbed(_, _, let to), .descended(_, _, let to): if board.craters.contains(to) { features.insert("path_onto_crater") }
                    default: break
                    }
                }
                steps.append(Step(seat: seat, dice: dice, leave: nil, state: SnakesWire.State(state), ranks: Snakes.ranks(state)))
            }
            if case .lastStanding? = state.events.last {
                features.insert(bots?.contains(true) == true ? "last_standing_with_bots" : "last_standing_humans")
            }
        }
        return (Game(name: "seed-\(seed)", map: map.rawValue, players: players, first: first, clockwise: clockwise, bots: bots,
                     initial: initial, steps: steps), features)
    }

    /// 특징을 새로 덮는 판만 씨앗 순서대로 모은다.
    static func vectors() -> (Vectors, missing: [String]) {
        var covered: Set<String> = [], games: [Game] = []
        var seed: UInt64 = 1
        while seed <= maxSeeds, games.count < maxGames, !Set(required).isSubset(of: covered) {
            let (game, features) = play(seed: seed)
            if !features.subtracting(covered).isEmpty, Snakes.MapID(rawValue: game.map) != nil {
                games.append(game)
                covered.formUnion(features)
            }
            seed += 1
        }
        return (Vectors(rulesVersion: Snakes.rulesVersion, maps: maps(), walks: walks(), games: games),
                required.filter { !covered.contains($0) })
    }

    static var file: URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        return url.appendingPathComponent("Tools/SQLTests/snakes_vectors.json")
    }

    @Test func 기준_수열은_모든_특징을_덮고_저장소_파일과_같다() throws {
        let (vectors, missing) = Self.vectors()
        #expect(missing.isEmpty, "덮지 못한 특징: \(missing)")
        #expect(vectors.games.count <= Self.maxGames)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let text = String(decoding: try encoder.encode(vectors), as: UTF8.self)
        if ProcessInfo.processInfo.environment["SNAKES_WRITE_VECTORS"] == "1" {
            try (text + "\n").write(to: Self.file, atomically: true, encoding: .utf8)
        }
        let saved = (try? String(contentsOf: Self.file, encoding: .utf8))?.trimmingCharacters(in: .newlines)
        #expect(saved == text, "기준 수열 파일이 엔진과 다르다(SNAKES_WRITE_VECTORS=1로 다시 쓴다)")
    }

    @Test func 기준_수열의_걸음은_엔진으로_다시_두면_같다() throws {
        let (vectors, _) = Self.vectors()
        for game in vectors.games {
            var state = try #require(game.initial.state())
            for step in game.steps {
                state = if step.leave == true { Snakes.leave(step.seat, from: state) } else { Snakes.apply(try #require(step.dice), to: state) }
                #expect(SnakesWire.State(state) == step.state && Snakes.ranks(state) == step.ranks, "\(game.name)")
            }
        }
    }
}
