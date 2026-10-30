import Testing
import GameCore
@testable import YachtDice

struct MatgoFixtureTests {
    @Test func 피를_가져오는_방향과_쪽_알림을_함께_읽는다() {
        let mine = MatgoEventPresentation.make([.jjok(seat: 0), .stolePi(from: 1, card: .m11Pi1)], mySeat: 0)
        #expect(mine.count == 1)
        #expect(mine.first?.spoken == "쪽, 상대 피 한 장")
        #expect(mine.first?.towardMe == true)
        let theirs = MatgoEventPresentation.make([.stolePi(from: 0, card: .m11Pi1)], mySeat: 0)
        #expect(theirs.first?.spoken == "내 피 한 장을 상대에게 준다")
        #expect(theirs.first?.towardMe == false)
    }

    @Test func 모든_장면은_중복_없이_48장을_배정한다() {
        for scene in MatgoFixtureScene.allCases {
            let deal = scene.deal
            #expect(deal.allCards.count == 48, "\(scene.rawValue)")
            #expect(Set(deal.allCards) == Set(HwatuCard.allCases), "\(scene.rawValue)")
            #expect(deal.model.deckCount == deal.deck.count)
            #expect(deal.model.opponentHandCount == deal.opponentCards.count)
            #expect(Set(deal.model.opponentShown).isSubset(of: Set(deal.opponentCards)))
        }
    }
}
