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
}
