import Foundation
import Testing
@testable import GameCore

@Suite("여는 수")
struct OpeningTests {
    @Test func 판정() {
        let expected: [[Int?]] = [[nil, 1, 0], [0, nil, 1], [1, 0, nil]]
        for a in Hand.allCases { for b in Hand.allCases {
            #expect(Hand.winner(a, b) == expected[a.rawValue][b.rawValue])
        } }
    }

    @Test func 여는_수_전에는_수를_받지_않는다() throws {
        var log = MoveLog<Omok>.awaitingOpening()
        #expect(log.needsOpening)
        let rejected = log.append(.init(x: 7, y: 7))
        let invalid = log.open(Opening(firstSeat: 2, seed: 7))
        #expect(!rejected && !invalid)
        #expect(try MoveLog<Omok>.decoded(from: log.encoded()).needsOpening)
        let opened = log.open(Opening(firstSeat: 1, seed: 7))
        let again = log.open(.standard)
        let accepted = log.append(.init(x: 7, y: 7))
        #expect(opened && !again && accepted)
        let data = try log.encoded()
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let opening = try #require(json["opening"] as? [String: Int])
        #expect(opening == ["firstSeat": 1, "seed": 7])
        #expect(json["rulesVersion"] as? Int == Omok.rulesVersion)
        #expect(try MoveLog<Omok>.decoded(from: data) == log)
        for json in [#"{"rulesVersion":3,"moves":[{"x":7,"y":7}]}"#,
                     #"{"rulesVersion":3,"opening":{"firstSeat":2,"seed":0},"moves":[]}"#] {
            #expect(throws: (any Error).self) { try MoveLog<Omok>.decoded(from: Data(json.utf8)) }
        }
    }

    @Test func 이전_로그를_다시_저장해도_버전과_선공이_같다() throws {
        var omok = try MoveLog<Omok>.decoded(from: Data(#"{"rulesVersion":2,"moves":[{"x":7,"y":7}]}"#.utf8))
        #expect(omok.isLegacy && !omok.needsOpening && omok.state.stone(x: 7, y: 7) == 1)
        let reopened = omok.open(.init(firstSeat: 1, seed: 7))
        #expect(!reopened)
        let json = try #require(JSONSerialization.jsonObject(with: omok.encoded()) as? [String: Any])
        #expect(json["rulesVersion"] as? Int == 2 && json["opening"] == nil)
        let alkkagi = try MoveLog<Alkkagi>.decoded(from: Data(#"{"rulesVersion":4,"moves":[]}"#.utf8))
        #expect(alkkagi.isLegacy && alkkagi.state.nextSeat == 0)
        let other = try #require(JSONSerialization.jsonObject(with: alkkagi.encoded()) as? [String: Any])
        #expect(other["rulesVersion"] as? Int == 4 && other["opening"] == nil)
        let cup = try MoveLog<CupPong>.decoded(from: Data(#"{"rulesVersion":2,"moves":[]}"#.utf8))
        #expect(cup.isLegacy && cup.state.nextSeat == 0)
        #expect(throws: (any Error).self) { try MoveLog<Archery>.decoded(from: Data(#"{"rulesVersion":1,"moves":[]}"#.utf8)) }
    }

    @Test func 선공_좌석이_흑이고_승자_좌석은_그대로다() {
        var state = Omok.initial(Opening(firstSeat: 1, seed: 0))
        #expect(state.nextSeat == 1 && state.stone(forSeat: 1) == 1 && state.stone(forSeat: 0) == 2)
        for x in 0..<4 {
            state = Omok.apply(.init(x: x, y: 0), to: state)
            state = Omok.apply(.init(x: x, y: 2), to: state)
        }
        state = Omok.apply(.init(x: 4, y: 0), to: state)
        #expect(state.stone(x: 0, y: 0) == 1 && state.stone(x: 0, y: 2) == 2)
        #expect(state.outcome == .win(seat: 1))
        #expect(CupPong.initial(Opening(firstSeat: 1, seed: 0)).nextSeat == 1)
    }

    @Test func 알까기_선공은_배치와_라운드에_이어진다() throws {
        var state = Alkkagi.initial(Opening(firstSeat: 1, seed: 0))
        #expect(state.nextSeat == 1)
        state = Alkkagi.apply(.setup(Alkkagi.defaultPlacement(seat: 1)), to: state)
        #expect(state.nextSeat == 0)
        state = Alkkagi.apply(.setup(Alkkagi.defaultPlacement(seat: 0)), to: state)
        #expect(state.nextSeat == 1)
        for seat in [0, 1] {
            state.roundOutcome = .win(seat: seat)
            state = Alkkagi.apply(.nextRound, to: state)
            #expect(state.nextSeat == seat && state.firstSeat == 1)
        }
        let data = try JSONEncoder().encode(Alkkagi.initial())
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "firstSeat")
        let old = try JSONDecoder().decode(Alkkagi.State.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.firstSeat == 0 && old.startingSeat == 0)
    }
}
