import Testing
import GameCore
@testable import YachtDice

@Suite("섯다 화면 모형 옮기기")
struct SeotdaSessionTests {
    private let man = 10_000
    private let players = [SeotdaSession.Seat(name: "나", avatarStyle: 1, isComputer: false),
                           SeotdaSession.Seat(name: "컴퓨터 1", avatarStyle: 2, isComputer: true),
                           SeotdaSession.Seat(name: "컴퓨터 2", avatarStyle: 3, isComputer: true)]

    private func deck(_ prefix: [HwatuCard]) -> [HwatuCard] { prefix + Seotda.deck.filter { !prefix.contains($0) } }

    @Test("내 패만 앞면이고 남의 패는 장수만 보인다")
    func 숨김() {
        let s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: deck([.m05Yeol, .m06Yeol, .m07Yeol]))
        let model = SeotdaSession.model(s, mySeat: 0, players: players)
        #expect(model.myCards == [.m05Yeol])
        #expect(model.myHand == nil)
        #expect(model.seats.map(\.cardCount) == [1, 1, 1])
        #expect(model.seats.allSatisfy { $0.revealed == nil && $0.hand == nil })
        #expect(model.seats.map(\.chips) == [19 * man, 19 * man, 19 * man])
        #expect(model.seats.map(\.bet) == [man, man, man])
        #expect(model.pot == 3 * man)
        #expect(model.seats[0].isDealer && model.seats[0].isTurn)
        #expect(model.seats[1].isComputer && !model.seats[0].isComputer)
        #expect(model.showdown == nil)
    }

    @Test("단추 다섯의 금액과 켜짐은 엔진과 같고 내 차례가 아니면 모두 꺼진다")
    func 단추() {
        var s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true, deck: deck([]))
        var model = SeotdaSession.model(s, mySeat: 0, players: players)
        #expect(model.isMyTurn)
        #expect(model.buttons.map(\.move) == Seotda.Move.allCases)
        for button in model.buttons {
            #expect(button.amount == Seotda.amount(button.move, in: s))
            #expect(button.isEnabled == Seotda.legalMoves(s).contains(button.move))
        }
        s = Seotda.apply(.ttadang, to: s)
        model = SeotdaSession.model(s, mySeat: 0, players: players)
        #expect(!model.isMyTurn)
        #expect(model.buttons.allSatisfy { !$0.isEnabled })
        #expect(model.events == s.events)
    }

    @Test("공개한 사람의 패만 드러나고 다이한 패는 끝까지 감춘다")
    func 공개() {
        var s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: deck([.m10Yeol, .m02Hongdan, .m05Yeol, .m10Cheongdan, .m08Pi1]))
        for move: Seotda.Move in [.check, .check, .die, .check, .check] { s = Seotda.apply(move, to: s) }
        let model = SeotdaSession.model(s, mySeat: 0, players: players)
        #expect(model.showdown?.outcome == .win(seat: 0, caught: nil))
        #expect(model.showdown?.pot == 3 * man)
        #expect(model.showdown?.hands[0]?.name == "장땡")
        #expect(model.showdown?.hands[1]?.name == "망통")
        #expect(model.showdown?.hands[2] == nil)
        #expect(model.seats[1].revealed == [.m02Hongdan, .m08Pi1])
        #expect(model.seats[2].revealed == nil)
        // 다음 판이 이미 시작됐으므로 판 정보는 새 판이다.
        #expect(model.handNumber == 2)
        #expect(model.myCards.count == 1)
    }

    @Test("두 장을 받으면 내 족보가 생기고 일어난 사람은 앉아 있지 않다")
    func 내_족보와_일어남() {
        var s = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: deck([.m01Gwang, .m05Yeol, .m02Yeol, .m06Yeol]))
        s = Seotda.apply(.check, to: Seotda.apply(.check, to: s))
        let model = SeotdaSession.model(s, mySeat: 0, players: Array(players.prefix(2)))
        #expect(model.myHand?.name == "알리")
        #expect(model.round == 2)
        var gone = Seotda.start(chips: [20 * man, man], ante: man, dealer: 0, clockwise: true,
                                deck: deck([.m10Yeol, .m02Hongdan, .m10Cheongdan, .m08Pi1]))
        for _ in 0..<4 { gone = Seotda.apply(.check, to: gone) }
        let over = SeotdaSession.model(gone, mySeat: 0, players: Array(players.prefix(2)),
                                       result: .init(won: true, reward: 25_000))
        #expect(!over.seats[1].isSeated)
        #expect(over.result == .init(won: true, reward: 25_000))
        #expect(over.buttons.allSatisfy { !$0.isEnabled })
    }

    @Test("화면의 내기 동작은 그 수가 된다")
    func 동작() {
        for move in Seotda.Move.allCases { #expect(SeotdaSession.move(for: .bet(move)) == move) }
        #expect(SeotdaSession.move(for: .leave) == nil)
    }
}
