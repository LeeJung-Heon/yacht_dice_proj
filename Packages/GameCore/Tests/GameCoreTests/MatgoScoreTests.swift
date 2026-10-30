import Testing
@testable import GameCore

@Suite("맞고 점수")
struct MatgoScoreTests {
    private func score(_ cards: [HwatuCard], gukjinAsPi: Bool = false) -> MatgoScore {
        MatgoScore.score(cards, gukjinAsPi: gukjinAsPi)
    }

    @Test("광: 3장 3점, 비광이 들면 2점, 4장 4점, 5장 15점")
    func 광() {
        #expect(score([.m01Gwang, .m03Gwang]).gwang == 0)
        #expect(score([.m01Gwang, .m03Gwang, .m08Gwang]).gwang == 3)
        #expect(score([.m01Gwang, .m03Gwang, .m12Gwang]).gwang == 2)
        #expect(score([.m01Gwang, .m03Gwang, .m08Gwang, .m12Gwang]).gwang == 4)
        #expect(score([.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m12Gwang]).gwang == 15)
        #expect(score([.m01Gwang, .m03Gwang, .m12Gwang]).gwangCount == 3)
    }

    @Test("열끗: 4장 0점, 5장 1점, 7장 3점")
    func 열끗() {
        let yeol: [HwatuCard] = [.m02Yeol, .m04Yeol, .m05Yeol, .m06Yeol, .m07Yeol, .m09Yeol, .m10Yeol]
        #expect(score(Array(yeol.prefix(4))).yeol == 0)
        #expect(score([.m05Yeol, .m06Yeol, .m07Yeol, .m09Yeol, .m10Yeol]).yeol == 1)
        #expect(score(yeol).yeol == 3)
        #expect(score(yeol).yeolCount == 7)
    }

    @Test("띠: 4장 0점, 5장 1점이고 12월 띠도 장수에 든다")
    func 띠() {
        #expect(score([.m01Hongdan, .m04Chodan, .m06Cheongdan, .m12Tti]).tti == 0)
        #expect(score([.m01Hongdan, .m04Chodan, .m06Cheongdan, .m10Cheongdan, .m12Tti]).tti == 1)
    }

    @Test("피: 9장 0점, 10장 1점, 쌍피는 두 장으로 센다")
    func 피() {
        let nine: [HwatuCard] = [.m01Pi1, .m01Pi2, .m02Pi1, .m02Pi2, .m03Pi1, .m03Pi2, .m04Pi1, .m04Pi2, .m05Pi1]
        #expect(score(nine).pi == 0 && score(nine).piCount == 9)
        #expect(score(nine + [.m05Pi2]).pi == 1)
        #expect(score(nine + [.m11Ssangpi]).piCount == 11)
        #expect(score(nine + [.m11Ssangpi]).pi == 2)
    }

    @Test("국진은 열끗이거나 쌍피이고 둘로 함께 세지 않는다")
    func 국진() {
        let base: [HwatuCard] = [.m02Yeol, .m04Yeol, .m05Yeol, .m06Yeol, .m09Yeol,
                                 .m01Pi1, .m01Pi2, .m02Pi1, .m02Pi2, .m03Pi1, .m03Pi2, .m04Pi1, .m04Pi2]
        let asYeol = score(base)
        #expect(asYeol.yeolCount == 5 && asYeol.yeol == 1 && asYeol.piCount == 8 && asYeol.pi == 0)
        let asPi = score(base, gukjinAsPi: true)
        #expect(asPi.yeolCount == 4 && asPi.yeol == 0 && asPi.piCount == 10 && asPi.pi == 1)
    }

    @Test("고도리 5점, 홍단·청단·초단 각 3점, 12월 띠는 단이 아니다")
    func 족보() {
        let godori = score([.m02Yeol, .m04Yeol, .m08Yeol])
        #expect(godori.godori == 5 && godori.sets == [.godori])
        #expect(score([.m01Hongdan, .m02Hongdan, .m03Hongdan]).dan == 3)
        #expect(score([.m06Cheongdan, .m09Cheongdan, .m10Cheongdan]).dan == 3)
        #expect(score([.m04Chodan, .m05Chodan, .m07Chodan]).dan == 3)
        #expect(score([.m04Chodan, .m05Chodan, .m12Tti]).dan == 0)
        let all = score([.m01Hongdan, .m02Hongdan, .m03Hongdan, .m06Cheongdan, .m09Cheongdan, .m10Cheongdan])
        #expect(all.dan == 6 && all.tti == 2 && all.sets == [.hongdan, .cheongdan])
    }

    @Test("합계는 모든 항목의 합이다")
    func 합계() {
        let cards: [HwatuCard] = [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang,
                                  .m01Hongdan, .m02Hongdan, .m03Hongdan, .m01Pi1, .m01Pi2, .m02Pi1]
        let s = score(cards)
        #expect(s.gwang == 4 && s.dan == 3 && s.total == 7)
    }
}
