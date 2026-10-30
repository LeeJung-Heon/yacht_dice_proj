import Testing
import GameCore
@testable import YachtDice

struct MatgoFixtureTests {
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
