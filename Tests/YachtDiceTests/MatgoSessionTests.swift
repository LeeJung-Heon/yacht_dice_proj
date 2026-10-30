import Testing
import GameCore
@testable import YachtDice

@Suite("맞고 화면 모형 옮기기")
struct MatgoSessionTests {
    private let players = [MatgoSession.Seat(name: "나", avatarStyle: 1, money: 1_000_000),
                           MatgoSession.Seat(name: "컴퓨터", avatarStyle: 2, money: nil)]

    private func state(h0: [HwatuCard], h1: [HwatuCard], floor: [HwatuCard], deck: [HwatuCard] = [.m12Yeol]) -> Matgo.State {
        Matgo.State(dealer: 0, hands: [h0, h1], floor: floor, deck: deck, rng: 1)
    }

    @Test("내 차례에는 바닥과 같은 월인 손패만 강조하고 흔들기·폭탄을 표시한다")
    func 손패() {
        let s = state(h0: [.m01Gwang, .m01Pi1, .m01Pi2, .m02Pi1, .m03Pi1, .m03Pi2, .m03Gwang], h1: [.m05Pi1],
                      floor: [.m02Pi2, .m03Hongdan])
        let model = MatgoSession.model(s, mySeat: 0, players: players)
        #expect(model.isMyTurn)
        let byCard = Dictionary(uniqueKeysWithValues: model.hand.map { ($0.card, $0) })
        #expect(byCard[.m02Pi1]!.matchesFloor && !byCard[.m01Gwang]!.matchesFloor)
        #expect(byCard[.m01Gwang]!.canShake && !byCard[.m03Pi1]!.canShake)
        #expect(byCard[.m03Pi1]!.canBomb && !byCard[.m02Pi1]!.canBomb)
    }

    @Test("상대 차례에는 강조하지 않고, 상대 손패는 장수만 보인다")
    func 상대_차례() {
        var s = state(h0: [.m02Pi1], h1: [.m05Pi1, .m06Pi1], floor: [.m02Pi2])
        s.turn = 1
        let model = MatgoSession.model(s, mySeat: 0, players: players)
        #expect(!model.isMyTurn && model.hand.allSatisfy { !$0.matchesFloor })
        #expect(model.opponentHandCount == 2 && model.opponent.isTurn && !model.me.isTurn)
    }

    @Test("바닥은 월별 자리로 묶고 뻑 자리를 표시한다")
    func 바닥() {
        var s = state(h0: [.m05Pi1], h1: [.m06Pi1], floor: [.m03Pi1, .m01Gwang, .m01Pi1, .m01Pi2, .m03Pi2])
        s.ppeok = [1]
        let model = MatgoSession.model(s, mySeat: 0, players: players)
        #expect(model.floor.map(\.month) == [1, 3])
        #expect(model.floor[0].cards.count == 3 && model.floor[0].isPpeok && !model.floor[1].isPpeok)
        #expect(model.deckCount == 1)
    }

    @Test("먹은 패를 네 칸으로 나누고 쌍피로 쓴 국진은 피 칸에 든다")
    func 먹은_패() {
        var s = state(h0: [.m05Pi1], h1: [.m06Pi1], floor: [])
        s.captured[0] = [.m01Gwang, .m09Yeol, .m02Yeol, .m01Hongdan, .m02Hongdan, .m03Hongdan, .m11Ssangpi, .m04Pi1]
        s.gukjinAsPi[0] = true
        let mine = MatgoSession.model(s, mySeat: 0, players: players).me.captured
        #expect(mine.gwang == [.m01Gwang] && mine.yeol == [.m02Yeol] && mine.tti.count == 3)
        #expect(Set(mine.pi) == [.m09Yeol, .m11Ssangpi, .m04Pi1] && mine.piCount == 5 && mine.gukjinAsPi)
        #expect(mine.sets == [.hongdan])
    }

    @Test("엔진의 물음을 내 좌석일 때만 화면 물음으로 옮긴다")
    func 물음() {
        var s = state(h0: [.m05Pi1], h1: [.m06Pi1], floor: [.m01Gwang, .m01Pi1])
        s.phase = .chooseFloor(seat: 0, played: .m01Hongdan, options: [.m01Gwang, .m01Pi1])
        #expect(MatgoSession.model(s, mySeat: 0, players: players).prompt == .chooseFloor(played: .m01Hongdan, options: [.m01Gwang, .m01Pi1]))
        #expect(MatgoSession.model(s, mySeat: 1, players: players.reversed()).prompt == MatgoTableModel.Prompt.none)
        s.phase = .gukjin(seat: 0)
        #expect(MatgoSession.model(s, mySeat: 0, players: players).prompt == .gukjin)
        s.phase = .chongtong(seat: 0, month: 7)
        #expect(MatgoSession.model(s, mySeat: 0, players: players).prompt == .chongtong(month: 7))
        s.phase = .goStop(seat: 0)
        s.captured[0] = [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m01Hongdan, .m02Hongdan, .m03Hongdan]
        s.goCount[0] = 1
        // 1고 +1점, 상대 광 0장 → 광박 2배: 스톱하면 16점. 컴퓨터 대전은 돈 없이 점수만 보인다.
        #expect(MatgoSession.model(s, mySeat: 0, players: players, pointValue: 1000).prompt
                == .goStop(score: 7, stopPoints: 16, stopAmount: 16_000, goCount: 1))
        #expect(MatgoSession.model(s, mySeat: 0, players: players).prompt
                == .goStop(score: 7, stopPoints: 16, stopAmount: nil, goCount: 1))
    }

    @Test("엔진 사건을 화면 사건으로 옮긴다")
    func 사건() {
        var s = state(h0: [.m05Pi1], h1: [.m06Pi1], floor: [])
        s.events = [.played(seat: 0, cards: [.m01Pi1]), .flipped(seat: 0, card: .m02Pi1), .captured(seat: 0, cards: [.m01Pi1, .m01Gwang]),
                    .ppeok(seat: 0, month: 1), .jjok(seat: 1), .ttadak(seat: 0), .sseul(seat: 0),
                    .stolePi(from: 1, card: .m04Pi1), .shake(seat: 1, cards: [.m07Pi1]), .bomb(seat: 0, month: 3),
                    .go(seat: 0, count: 2), .nagari(multiplier: 4)]
        #expect(MatgoSession.model(s, mySeat: 0, players: players).events == [
            .played(seat: 0, cards: [.m01Pi1]), .flipped(seat: 0, card: .m02Pi1), .captured(seat: 0, cards: [.m01Pi1, .m01Gwang]),
            .ppeok(seat: 0), .jjok(seat: 1), .ttadak(seat: 0), .sseul(seat: 0), .stolePi(from: 1, card: .m04Pi1),
            .shake(seat: 1, cards: [.m07Pi1]), .bomb(seat: 0), .go(seat: 0, count: 2), .nagari(multiplier: 4)])
    }

    @Test("끝난 판은 점수·배수 배지·전체 배수를 결과로 보인다")
    func 결과() {
        var s = state(h0: [], h1: [], floor: [], deck: [])
        s.captured = [[.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m01Hongdan, .m02Hongdan, .m03Hongdan], [.m06Pi1]]
        s.goCount = [3, 0]
        s.shakes = [1, 0]
        s.nagari = 2
        s.phase = .finished(winner: 0, chongtong: false)
        let result = MatgoSession.model(s, mySeat: 0, players: players, pointValue: 1000).result!
        // 곱하기 전 점수 7 + 3고 가산 2 = 9, 배수는 3고 2배 × 광박·흔들기 4배 × 나가리 2배 = 16, 돈은 9 × 16 × 1000
        #expect(result.winner == 0 && result.points == 9 && result.totalMultiplier == 16)
        #expect(result.multipliers == [.gwangBak, .shake, .go, .nagari])
        #expect(result.goFactor == 2 && result.nagariFactor == 2)
        #expect(result.money == 144_000)
        #expect(MatgoSession.model(s, mySeat: 1, players: players.reversed(), pointValue: 1000).result!.money == -144_000)
        #expect(MatgoSession.model(s, mySeat: 0, players: players).result!.money == nil)
    }
}
