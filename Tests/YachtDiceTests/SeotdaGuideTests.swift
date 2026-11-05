import Testing
import GameCore
@testable import YachtDice

@Suite("섯다 족보 안내")
struct SeotdaGuideTests {
    @Test("사다리 28줄의 예시 두 장은 그 줄의 단계와 이름이다")
    func 사다리() {
        #expect(SeotdaGuide.ladder.count == 28)
        #expect(SeotdaGuide.ladder.map(\.step) == Array(1...28))
        for row in SeotdaGuide.ladder {
            #expect(row.cards.count == 2)
            let hand = SeotdaHand.evaluate(row.cards[0], row.cards[1])
            #expect(hand.step == row.step, "\(row.name)")
            #expect(hand.special == nil, "\(row.name)의 예시는 특수패가 아니어야 한다")
            #expect(row.name == SeotdaHand.ladder[row.step - 1].name)
        }
    }

    @Test("특수패 넷의 예시와 잡기·재경기 설명은 엔진 판정과 같다")
    func 특수패() {
        #expect(SeotdaGuide.specials.map(\.special) == [.amhaengeosa, .ttaengjabi, .gusa, .meongteongguriGusa])
        for row in SeotdaGuide.specials {
            let mine = SeotdaHand.evaluate(row.cards[0], row.cards[1])
            #expect(mine.special == row.special)
            #expect(mine.name == row.name)
            let works = SeotdaHand.evaluate(row.worksAgainst[0], row.worksAgainst[1])
            let fails = SeotdaHand.evaluate(row.failsAgainst[0], row.failsAgainst[1])
            switch row.special {
            case .amhaengeosa, .ttaengjabi:
                #expect(SeotdaShowdown.resolve([0: mine, 1: works]) == .win(seat: 0, caught: row.special))
                #expect(SeotdaShowdown.resolve([0: mine, 1: fails]) == .win(seat: 1, caught: nil))
            case .gusa, .meongteongguriGusa:
                #expect(SeotdaShowdown.resolve([0: mine, 1: works]) == .rematch(seats: [0, 1], reason: .gusa))
                #expect(SeotdaShowdown.resolve([0: mine, 1: fails]) == .win(seat: 1, caught: nil))
            }
        }
    }

    @Test("내 패의 자리는 사다리 단계다")
    func 자리() {
        #expect(SeotdaGuide.position(of: SeotdaHand.evaluate(.m10Yeol, .m10Cheongdan)) == 3)
        #expect(SeotdaGuide.position(of: SeotdaHand.evaluate(.m04Yeol, .m07Yeol)) == 27)
    }
}
