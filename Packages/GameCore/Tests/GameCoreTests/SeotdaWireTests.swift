import Foundation
import Testing
@testable import GameCore

@Suite("섯다 전송 형식")
struct SeotdaWireTests {
    private let man = 10_000

    private func json<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return String(data: try encoder.encode(value), encoding: .utf8)!
    }

    private let samples: [Seotda.Event] = [
        .ante(seats: [0, 1, 2], amount: 10_000), .dealt(seat: 1), .bet(seat: 2, move: .half, amount: 30_000), .secondRound,
        .reveal(order: [2, 0]),
        .showdown(hands: [0: [.m10Yeol, .m10Cheongdan], 2: [.m04Yeol, .m07Yeol]], result: .win(seat: 2, caught: .amhaengeosa)),
        .uncontested(seat: 0), .rematch(seats: [0, 1], reason: .gusa), .won(seat: 0, pot: 90_000), .vanished(amount: 20_000),
        .refunded(seat: 1, amount: 30_000), .stoodUp(seat: 3), .matchOver(winner: 1)
    ]

    @Test("수 다섯은 이름 문자열로 오가고 사건 열셋은 엔진 사건으로 되돌아온다")
    func 수와_사건의_왕복() throws {
        for move in Seotda.Move.allCases {
            #expect(try json(move) == "\"\(move.rawValue)\"")
            #expect(try JSONDecoder().decode(SeotdaWire.Move.self, from: Data(json(move).utf8)) == move)
        }
        #expect(samples.count == 13)
        for event in samples {
            let wire = SeotdaWire.Event(event)
            #expect(wire.event == event)
            #expect(try JSONDecoder().decode(SeotdaWire.Event.self, from: Data(json(wire).utf8)) == wire)
        }
        #expect(SeotdaWire.Event(.showdown(hands: [:], result: .rematch(seats: [0, 1], reason: .tie))).event
                == .showdown(hands: [:], result: .rematch(seats: [0, 1], reason: .tie)))
    }

    @Test("키 이름이 고정이고 nil은 키를 뺀다")
    func 키_이름() throws {
        #expect(try json(SeotdaWire.Event(.bet(seat: 1, move: .call, amount: 10_000))) == #"{"amount":10000,"move":"call","seat":1,"type":"bet"}"#)
        #expect(try json(SeotdaWire.Event(.dealt(seat: 2))) == #"{"seat":2,"type":"dealt"}"#)
        #expect(try json(SeotdaWire.Event(.showdown(hands: [0: [.m10Yeol, .m10Cheongdan]], result: .win(seat: 0, caught: nil))))
                == #"{"hands":{"0":["10-yeol","10-cheongdan"]},"result":{"seat":0,"type":"win"},"type":"showdown"}"#)
        #expect(try json(SeotdaWire.Event(.rematch(seats: [0, 1], reason: .tie))) == #"{"reason":"tie","seats":[0,1],"type":"rematch"}"#)
    }

    private func midHand() -> Seotda.State {
        var s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 1, clockwise: false,
                             deck: seotdaDeck([.m10Yeol, .m02Yeol, .m03Hongdan, .m10Cheongdan, .m07Chodan, .m05Chodan]), rng: 7,
                             house: [false, false, true])
        s = Seotda.apply(.ttadang, to: s)
        return s
    }

    @Test("view에는 공개한 showdown 사건 말고는 패 ID가 없다")
    func view의_숨김() throws {
        let ids = Seotda.deck.map(\.rawValue)
        var s = midHand()
        let mid = try json(SeotdaWire.view(s))
        #expect(!ids.contains { mid.contains($0) })
        while Seotda.currentSeat(s) != nil, !s.events.contains(where: { if case .showdown = $0 { true } else { false } }) {
            s = Seotda.apply(Seotda.legalMoves(s).contains(.call) ? .call : .check, to: s)
        }
        var view = SeotdaWire.view(s)
        #expect(view.events.contains { $0.type == "showdown" })
        view.events = view.events.map { var e = $0; e.hands = nil; return e }
        let rest = try json(view)
        #expect(!ids.contains { rest.contains($0) })
        #expect(view.cardCounts == s.hands.map(\.count))
    }

    @Test("view의 고를 수는 합법 수와 그 금액이다")
    func view의_고를_수() {
        let s = midHand()
        #expect(SeotdaWire.view(s).options == Seotda.legalMoves(s).map { .init(move: $0, amount: Seotda.amount($0, in: s)) })
        #expect(!SeotdaWire.view(s).options.isEmpty)
        var over = s; over.turn = nil
        #expect(SeotdaWire.view(over).options.isEmpty)
    }

    @Test("상태는 씨앗 난수만 빼고 그대로 오간다")
    func 상태_왕복() throws {
        let s = midHand()
        let wire = SeotdaWire.State(s)
        #expect(wire.state(rng: s.rng) == s)
        #expect(try JSONDecoder().decode(SeotdaWire.State.self, from: Data(json(wire).utf8)) == wire)
        #expect(!(try json(wire)).contains("rng"))
    }
}
