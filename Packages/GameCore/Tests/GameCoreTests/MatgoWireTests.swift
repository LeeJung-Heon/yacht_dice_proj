import Foundation
import Testing
@testable import GameCore

@Suite("맞고 전송 형식")
struct MatgoWireTests {
    private func json<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: try JSONEncoder().encode(value))
    }

    @Test("수 여덟 가지가 전송 형식으로 오가고 키 이름이 서버와 같다")
    func 수() throws {
        let moves: [Matgo.Move] = [.play(.m03Gwang, shake: false), .play(.m05Pi1, shake: true), .bomb(month: 4), .flip,
                                   .choose(.m09Yeol), .gukjin(asPi: true), .go, .stop, .chongtong(win: false)]
        for move in moves {
            let wire = MatgoWire.Move(move)
            #expect(try roundTrip(wire).move == move)
        }
        #expect(try json(MatgoWire.Move(.play(.m03Gwang, shake: false))) == #"{"card":"03-gwang","shake":false,"type":"play"}"#)
        #expect(try json(MatgoWire.Move(.bomb(month: 4))) == #"{"month":4,"type":"bomb"}"#)
        #expect(try json(MatgoWire.Move(.flip)) == #"{"type":"flip"}"#)
        #expect(try json(MatgoWire.Move(.gukjin(asPi: true))) == #"{"asPi":true,"type":"gukjin"}"#)
        #expect(try json(MatgoWire.Move(.chongtong(win: true))) == #"{"type":"chongtong","win":true}"#)
        #expect(MatgoWire.Move(type: "teleport").move == nil)
        #expect(MatgoWire.Move(type: "play").move == nil)
    }

    @Test("단계 여섯과 사건 열둘, 차례 중간 값 셋이 오간다")
    func 단계와_사건() throws {
        let phases: [Matgo.Phase] = [.chongtong(seat: 1, month: 3), .play,
                                     .chooseFloor(seat: 0, played: .m03Pi1, options: [.m03Gwang, .m03Hongdan]),
                                     .gukjin(seat: 1), .goStop(seat: 0), .finished(winner: 1, chongtong: true)]
        for phase in phases { #expect(try roundTrip(MatgoWire.Phase(phase)).phase == phase) }
        #expect(try json(MatgoWire.Phase(.goStop(seat: 0))) == #"{"seat":0,"type":"goStop"}"#)

        let events: [Matgo.Event] = [.played(seat: 0, cards: [.m01Gwang]), .flipped(seat: 1, card: .m02Pi1),
                                     .captured(seat: 0, cards: [.m01Gwang, .m01Pi1]), .ppeok(seat: 1, month: 5),
                                     .jjok(seat: 0), .ttadak(seat: 1), .sseul(seat: 0),
                                     .stolePi(from: 1, card: .m11Ssangpi), .shake(seat: 0, cards: [.m07Yeol, .m07Pi1, .m07Pi2]),
                                     .bomb(seat: 1, month: 8), .go(seat: 0, count: 2), .nagari(multiplier: 4)]
        for event in events { #expect(try roundTrip(MatgoWire.Event(event)).event == event) }
        #expect(try json(MatgoWire.Event(.stolePi(from: 1, card: .m11Pi1))) == #"{"card":"11-pi-1","from":1,"type":"stolePi"}"#)

        let pendings = [
            Matgo.Pending(stage: .played, played: .m03Pi1, floorMatches: 2, steals: 1),
            Matgo.Pending(stage: .flipped, played: .m04Pi1, floorMatches: 1, target: .m04Yeol, flipped: .m06Pi2),
            Matgo.Pending(stage: .gukjin, played: .m09Pi1, floorMatches: 1, target: .m09Yeol, tookGukjin: true),
        ]
        for pending in pendings { #expect(try roundTrip(MatgoWire.Pending(pending)).pending == pending) }
    }

    @Test("공개 투영에는 손패와 더미의 패가 없고 장수만 있다")
    func 공개_투영() throws {
        let s = Matgo.deal(deck: HwatuCard.allCases, dealer: 0, nagari: 1, rng: 1)
        let view = MatgoWire.view(MatgoWire.State(s))
        #expect(view.handCounts == [10, 10] && view.deckCount == 20)
        let text = try json(view)
        for card in s.hands.flatMap({ $0 }) + s.deck { #expect(!text.contains("\"\(card.rawValue)\""), "\(card) 이 새어 나간다") }
        for card in s.floor { #expect(text.contains("\"\(card.rawValue)\"")) }
        #expect(!text.contains("rng") && !text.contains("hands") && !text.contains("\"deck\""))
    }

    @Test("총통 물음의 공개 투영에는 월이 없다")
    func 총통_월_숨김() throws {
        var s = Matgo.deal(deck: HwatuCard.allCases, dealer: 0, nagari: 1, rng: 1)
        s.phase = .chongtong(seat: 0, month: 1)
        let view = MatgoWire.view(MatgoWire.State(s))
        #expect(view.phase.type == "chongtong" && view.phase.seat == 0 && view.phase.month == nil)
        #expect(MatgoWire.State(s).phase.month == 1)
    }

    @Test("끝난 판의 전송 상태에 결과가 있고 점수는 points와 같다")
    func 결과() throws {
        var s = Matgo.deal(deck: HwatuCard.allCases, dealer: 0, nagari: 2, rng: 1)
        s.phase = .finished(winner: 1, chongtong: true)
        let wire = MatgoWire.State(s)
        let result = try #require(Matgo.result(s))
        #expect(wire.result == MatgoWire.Result(result) && wire.result?.points == result.points)
        #expect(try roundTrip(MatgoWire.Result(result)).result == result)
        #expect(MatgoWire.State(Matgo.deal(deck: HwatuCard.allCases, dealer: 0, nagari: 1, rng: 1)).result == nil)
    }

    @Test("나눈 순서를 다시 나누면 같은 손패·바닥·더미다")
    func 나눈_순서() {
        for seed in UInt32(1)...30 {
            let s = Matgo.initial(Opening(firstSeat: Int(seed % 2), seed: seed))
            let again = Matgo.deal(deck: Matgo.dealtOrder(s), dealer: s.dealer, nagari: 1, rng: 0)
            #expect(again.hands == s.hands && again.floor == s.floor && again.deck == s.deck && again.phase == s.phase)
        }
    }

    @Test("공개 투영과 내 손패로 만든 그리기 상태가 점수·결과·차례·내 합법 수에서 원래 상태와 같다")
    func 그리기_상태() {
        for seed in UInt32(1)...20 {
            var s = Matgo.initial(Opening(firstSeat: Int(seed % 2), seed: seed))
            var step = 0
            while true {
                for seat in 0..<2 {
                    let drawn = Matgo.State(view: MatgoWire.view(MatgoWire.State(s)), hand: s.hands[seat], seat: seat)
                    #expect(drawn.hands[seat] == s.hands[seat] && drawn.hands[1 - seat].count == s.hands[1 - seat].count)
                    #expect(drawn.deck.count == s.deck.count && drawn.floor == s.floor && drawn.captured == s.captured)
                    #expect(Matgo.currentSeat(drawn) == Matgo.currentSeat(s) && drawn.events == s.events)
                    #expect(Matgo.score(drawn, seat: seat) == Matgo.score(s, seat: seat))
                    #expect(Matgo.stopPreview(drawn, seat: seat) == Matgo.stopPreview(s, seat: seat))
                    #expect(Matgo.result(drawn) == Matgo.result(s))
                    if Matgo.currentSeat(s) == seat { #expect(Matgo.legalMoves(drawn) == Matgo.legalMoves(s)) }
                }
                if Matgo.outcome(s) != nil { break }
                let legal = Matgo.legalMoves(s)
                s = Matgo.apply(legal[(step * 7 + Int(seed)) % legal.count], to: s)
                step += 1
            }
        }
    }
}
