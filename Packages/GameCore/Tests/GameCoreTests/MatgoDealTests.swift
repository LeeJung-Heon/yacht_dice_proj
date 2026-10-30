import Testing
@testable import GameCore

@Suite("맞고 나누기")
struct MatgoDealTests {
    @Test("같은 씨앗이면 같은 판이고 손패 10·10, 바닥 8, 더미 20이다")
    func 나누기() {
        let a = Matgo.initial(Opening(firstSeat: 1, seed: 42))
        let b = Matgo.initial(Opening(firstSeat: 1, seed: 42))
        #expect(a == b)
        #expect(a != Matgo.initial(Opening(firstSeat: 1, seed: 43)))
        #expect(a.hands[0].count == 10 && a.hands[1].count == 10 && a.floor.count == 8 && a.deck.count == 20)
        #expect(a.dealer == 1 && MatgoFixture.isWhole(a))
        #expect(Matgo.id == "matgo" && Matgo.rulesVersion == 1 && Matgo.seatCount == 2)
    }

    @Test("선이 먼저 두고 아무도 총통이 아니면 내기 단계다")
    func 첫_차례() {
        for seed in UInt32(1)...40 {
            let s = Matgo.initial(Opening(firstSeat: 0, seed: seed))
            if case .play = s.phase { #expect(Matgo.currentSeat(s) == 0) }
        }
    }

    @Test("바닥에 같은 월 넉 장이 깔리면 다시 섞는다")
    func 바닥_넉_장() {
        let order = [HwatuCard.m01Gwang, .m01Hongdan, .m01Pi1, .m01Pi2] // 바닥 첫 넉 장이 1월
        let rest = HwatuCard.allCases.filter { !order.contains($0) }
        let deck = Array(rest.prefix(20)) + order + Array(rest.dropFirst(20))
        let s = Matgo.deal(deck: deck, dealer: 0, nagari: 1, rng: 7)
        #expect(s.floor.count == 8 && MatgoFixture.isWhole(s))
        let months = Dictionary(grouping: s.floor, by: \.month).values.map(\.count)
        #expect(!months.contains(4))
    }

    @Test("손패에 같은 월 넉 장이면 총통을 묻고, 바로 이기면 끝난다")
    func 총통_승리() {
        let hand: [HwatuCard] = [.m07Yeol, .m07Chodan, .m07Pi1, .m07Pi2, .m01Pi1, .m02Pi1, .m03Pi1, .m04Pi1, .m05Pi1, .m06Pi1]
        let rest = HwatuCard.allCases.filter { !hand.contains($0) }
        let s = Matgo.deal(deck: hand + rest, dealer: 0, nagari: 1, rng: 1)
        #expect(s.phase == .chongtong(seat: 0, month: 7))
        #expect(Set(Matgo.legalMoves(s)) == [.chongtong(win: true), .chongtong(win: false)])
        let won = MatgoFixture.play(s, .chongtong(win: true))
        #expect(won.phase == .finished(winner: 0, chongtong: true))
        #expect(Matgo.outcome(won) == .win(seat: 0))
    }

    @Test("총통을 쓰지 않으면 그대로 친다")
    func 총통_계속() {
        let hand: [HwatuCard] = [.m07Yeol, .m07Chodan, .m07Pi1, .m07Pi2, .m01Pi1, .m02Pi1, .m03Pi1, .m04Pi1, .m05Pi1, .m06Pi1]
        let rest = HwatuCard.allCases.filter { !hand.contains($0) }
        let s = MatgoFixture.play(Matgo.deal(deck: hand + rest, dealer: 0, nagari: 1, rng: 1), .chongtong(win: false))
        #expect(s.phase == .play && Matgo.currentSeat(s) == 0)
    }
}
