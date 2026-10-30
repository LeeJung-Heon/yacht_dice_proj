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

    @Test func 특수_선택의_고정_패가_조건에_맞는다() {
        let shake = MatgoFixtureScene.shake.deal.model
        #expect(shake.hand.filter { $0.card.month == 1 && $0.canShake }.count == 3)
        #expect(!shake.floor.contains { $0.month == 1 })
        let bomb = MatgoFixtureScene.bomb.deal.model
        #expect(bomb.hand.filter { $0.card.month == 1 && $0.canBomb }.count == 3)
        #expect(bomb.floor.first { $0.month == 1 }?.cards.count == 1)
        let nagari = MatgoFixtureScene.nagari.deal.model
        #expect(nagari.hand.isEmpty && nagari.deckCount == 0 && nagari.opponentHandCount == 0)
        if case .chooseFloor(_, let options) = MatgoFixtureScene.chooseFloor.deal.model.prompt {
            #expect(options.map(\.kind) == [.gwang, .pi])
        } else { Issue.record("바닥 선택 장면에 물음이 없다") }
    }
}
