import Foundation
import Testing
@testable import GameCore

@Suite("뱀주사위 전송 형식")
struct SnakesWireTests {
    private let all: [Snakes.Event] = [
        .turn(seat: 1), .rolled(seat: 1, dice: Snakes.Dice(2, 3)), .walked(seat: 1, path: [2, 3]), .bounced(seat: 0),
        .iceSlid(seat: 0, path: [28, 29]), .climbed(seat: 0, from: 6, to: 27), .descended(seat: 2, from: 30, to: 9),
        .conveyed(seat: 0, path: [33, 34]), .cratered(seat: 1, from: 33, to: 32), .stacked(cell: 5, seats: [0, 1]),
        .double(seat: 0), .roundEnded(round: 3), .wave(pushes: [Snakes.Push(seat: 0, from: 24, to: 23)]), .won(seat: 3),
        .left(seat: 2), .lastStanding(seat: 0),
    ]

    private func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    @Test func 사건_열여섯은_왕복한다() throws {
        #expect(Set(all.map { SnakesWire.Event($0).type }).count == 16)
        for event in all {
            let wire = SnakesWire.Event(event)
            #expect(wire.event == event)
            #expect(try JSONDecoder().decode(SnakesWire.Event.self, from: Data(json(wire).utf8)).event == event)
        }
        #expect(SnakesWire.Event(type: "nope").event == nil && SnakesWire.Event(type: "won").event == nil)
    }

    @Test func 사건은_쓰는_키만_정한_이름으로_적는다() throws {
        #expect(try json(SnakesWire.Event(.rolled(seat: 1, dice: Snakes.Dice(2, 3)))) == #"{"dice":{"a":2,"b":3},"seat":1,"type":"rolled"}"#)
        #expect(try json(SnakesWire.Event(.wave(pushes: [Snakes.Push(seat: 0, from: 24, to: 23)]))) == #"{"pushes":[{"from":24,"seat":0,"to":23}],"type":"wave"}"#)
        #expect(try json(SnakesWire.Event(.iceSlid(seat: 0, path: [28]))) == #"{"path":[28],"seat":0,"type":"iceSlid"}"#)
    }

    @Test func 상태는_씨앗을_빼고_되돌아온다() throws {
        var s = Snakes.start(map: .pool, players: 4, first: 1, clockwise: false, seed: 77, bots: [false, true, false, true])
        for _ in 0..<9 { s = Snakes.roll(s) }
        s = Snakes.leave(2, from: s)
        let wire = SnakesWire.State(s)
        let text = try json(wire)
        #expect(!text.contains("rng") && text.contains(#""map":"pool""#))
        #expect(wire.state(rng: s.rng) == s)
        #expect(try JSONDecoder().decode(SnakesWire.State.self, from: Data(text.utf8)) == wire)
    }
}
