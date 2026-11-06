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

    @Test("view와 내 패로 만든 모형은 같은 상태로 만든 모형과 같다(좌석마다, 무작위 판의 수마다)")
    func view로_만든_모형이_상태로_만든_모형과_같다() {
        for seed in UInt64(1)...40 {
            var rng = seed
            let n = 2 + Int(seed % 3)
            let house = (0..<n).map { $0 >= 2 && seed % 2 == 0 }
            var s = Seotda.start(chips: Array(repeating: 20 * man, count: n), ante: man, dealer: Int(seed % UInt64(n)),
                                 clockwise: seed % 3 != 0, seed: seed, house: house)
            let seats = (0..<n).map { SeotdaSession.Seat(name: "좌석 \($0)", avatarStyle: $0, isComputer: house[$0]) }
            var moves = 0
            while Seotda.currentSeat(s) != nil, moves < 300 {
                let view = SeotdaWire.view(s)
                for me in 0..<n {
                    #expect(SeotdaSession.model(view: view, hand: s.hands[me], mySeat: me, players: seats, result: nil, online: nil)
                            == SeotdaSession.model(s, mySeat: me, players: seats), "씨앗 \(seed) 수 \(moves) 좌석 \(me)")
                }
                rng = rng &* 6364136223846793005 &+ 1442695040888963407
                let legal = Seotda.legalMoves(s)
                s = rng % 23 == 0 ? Seotda.leave(Int(rng >> 33) % n, from: s) : Seotda.apply(legal[Int(rng >> 40) % legal.count], to: s)
                moves += 1
            }
        }
    }

    @Test("단추 금액은 고를 수 있는 수만 엔진 금액이고 나머지는 0원이다")
    func 단추_금액() {
        var s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: deck([.m05Yeol, .m06Yeol, .m07Yeol]))
        s = Seotda.apply(.ttadang, to: s)
        s = Seotda.apply(.call, to: s)
        s = Seotda.apply(.half, to: s)
        let model = SeotdaSession.model(s, mySeat: 0, players: players)
        #expect(model.isMyTurn)
        for button in model.buttons {
            #expect(button.amount == (button.isEnabled ? Seotda.amount(button.move, in: s) : 0))
        }
        #expect(model.buttons.first { $0.move == .ttadang }?.isEnabled == false)
    }

    @Test("공개 순서는 마지막 reveal 사건에서 온다")
    func 공개_순서() {
        var s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 1, clockwise: false,
                             deck: deck([.m05Yeol, .m06Yeol, .m07Yeol, .m01Gwang, .m02Yeol, .m03Gwang]))
        #expect(SeotdaSession.model(s, mySeat: 0, players: players).revealOrder == nil)
        for _ in 0..<6 { s = Seotda.apply(.check, to: s) }
        #expect(SeotdaSession.model(s, mySeat: 0, players: players).revealOrder == [1, 0, 2])
    }

    @Test("온라인 값과 결과의 손익을 그대로 싣는다")
    func 온라인() {
        let s = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true, deck: deck([]))
        let online = SeotdaTableModel.Online(stake: man, present: [0: true, 1: false], held: 20 * man)
        let result = SeotdaTableModel.Result(won: false, reward: nil, net: -3 * man)
        let model = SeotdaSession.model(view: SeotdaWire.view(s), hand: s.hands[0], mySeat: 0, players: [players[0], players[1]],
                                        result: result, online: online)
        #expect(model.online == online)
        #expect(model.result?.net == -3 * man)
        #expect(model.myCards == s.hands[0])
    }
}
