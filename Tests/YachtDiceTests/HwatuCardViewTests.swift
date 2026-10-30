import GameCore
import Testing
@testable import YachtDice

@Suite("화투 패 보기")
@MainActor
struct HwatuCardViewTests {
    @Test("모든 앞면은 규칙 카드의 이름을 읽는다")
    func 앞면_이름() {
        for card in HwatuCard.allCases {
            for state in HwatuCardView.State.allCases {
                #expect(HwatuCardView(card: card, state: state).accessibilityName == card.spokenName)
            }
        }
    }

    @Test("뒷면은 숨은 카드의 이름을 읽지 않는다")
    func 뒷면_이름() {
        #expect(HwatuCardView().accessibilityName == "뒷면")
    }

    @Test("상태와 배지는 이름을 덮지 않고 값으로 읽는다")
    func 상태와_배지() {
        let view = HwatuCardView(card: .m09Yeol, state: .playable, badge: .ssangpi)
        #expect(view.accessibilityName == "9월 열끗")
        #expect(view.accessibilityState == "낼 수 있음, 쌍피로 씀")
        #expect(HwatuCardView(card: .m01Gwang, state: .lifted).accessibilityState == "선택됨")
        #expect(HwatuCardView(card: .m01Gwang, state: .dimmed).accessibilityState == "낼 수 없음")
        #expect(HwatuCardView(badge: .init(text: "20", spokenName: "20장")).accessibilityState == "20장")
    }
}
