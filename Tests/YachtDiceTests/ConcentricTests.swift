import CoreGraphics
import Testing
@testable import YachtDice

@Suite("동심 곡률")
struct ConcentricTests {
    @Test func 안쪽_반지름은_바깥_반지름에서_간격을_뺀_값이다() {
        #expect(Concentric.inner(outer: 18, inset: 4) == 14)
        #expect(Concentric.inner(outer: 6, inset: 10) == 0)
    }

    @Test func 차례_고리는_명패와_동심이고_테두리_안쪽에_있다() {
        #expect(TurnClockMetrics.cardRadius == 18)
        #expect(TurnClockMetrics.ringRadius == Concentric.inner(outer: TurnClockMetrics.cardRadius, inset: TurnClockMetrics.inset))
        // 고리 선의 바깥 가장자리가 명패 테두리보다 안쪽에 떨어져 있다.
        #expect(TurnClockMetrics.inset - TurnClockMetrics.lineWidth / 2 > TurnClockMetrics.borderWidth)
    }

    @Test func 주사위_칸은_우물_받침_주사위_표시가_모두_동심이다() {
        let m = DieChipMetrics(columnWidth: 70)
        #expect(m.dieSize == 48)
        #expect(m.plateRadius == m.dieRadius + m.platePadding)
        #expect(m.wellRadius == m.plateRadius + m.gap)
        // 주사위와 '고정' 표시가 우물에서 같은 간격으로 떨어져 있고 반지름도 그만큼 작다.
        #expect(m.wellRadius - m.inset == m.dieRadius)
        #expect(m.wellRadius - m.inset == m.captionHeight / 2)
        #expect(m.wellWidth == m.dieSize + 2 * m.inset)
        // 명패와 같은 곡률이다.
        #expect(m.wellRadius == TurnClockMetrics.cardRadius)
    }

    @Test func 좁은_칸에서는_주사위가_줄어도_곡률이_유지된다() {
        let m = DieChipMetrics(columnWidth: 58)
        #expect(m.wellWidth <= 58)
        #expect(m.dieSize < 48)
        #expect(m.wellRadius - m.inset == m.dieRadius)
    }

    @Test func 허브_타일은_배지_반지름에_여백을_더한_반지름이다() {
        let card = ConcentricCards.hub
        #expect(card.inset == 16)
        #expect(card.innerRadius == 10)
        #expect(card.outerRadius == card.innerRadius + card.inset)
        #expect(card.outerRadius == 26)
    }

    @Test func 가위바위보_카드는_손_카드와_순서_단추에_동심이다() {
        let card = ConcentricCards.opening
        // 손 카드와 먼저/나중에 단추가 같은 안쪽 반지름을 쓴다.
        #expect(card.innerRadius == ConcentricCards.buttonRadius)
        #expect(card.inset == 14)
        #expect(card.outerRadius == 34)
        #expect(Concentric.inner(outer: card.outerRadius, inset: card.inset) == card.innerRadius)
        // 위쪽 여백만 더 두므로 아래 모서리의 간격은 그대로다.
        #expect(ConcentricCards.openingTitleExtra == 6)
    }

    @Test(arguments: [(CGFloat(12), CGFloat(32)), (14, 34), (20, 40)])
    func 아래_모서리에_단추가_놓인_카드는_단추_반지름에_여백을_더한다(inset: CGFloat, outer: CGFloat) {
        let card = ConcentricCards.button(inset: inset)
        #expect(card.innerRadius == ConcentricCards.buttonRadius)
        #expect(card.inset == inset)
        #expect(card.outerRadius == outer)
        #expect(Concentric.inner(outer: card.outerRadius, inset: card.inset) == ConcentricCards.buttonRadius)
    }

    @Test func 놋쇠_단추의_반지름은_20이다() {
        #expect(ConcentricCards.buttonRadius == 20)
    }

    @Test func 로그인_카드는_Apple_단추와_동심이다() {
        let card = ConcentricCards.apple
        #expect(card.innerRadius == ConcentricCards.appleButtonRadius)
        #expect(card.innerRadius == 6)
        #expect(card.inset == 22)
        #expect(card.outerRadius == 28)
    }

    @Test func 컵_미리보기의_번호_표지는_사진_틀과_동심이다() {
        let card = ConcentricCards.cupPreview
        #expect(card.outerRadius == 24)
        #expect(card.inset == 12)
        #expect(card.innerRadius == Concentric.inner(outer: 24, inset: 12))
    }
}
