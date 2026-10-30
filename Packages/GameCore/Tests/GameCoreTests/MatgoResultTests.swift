import Testing
@testable import GameCore

@Suite("맞고 결과와 배수")
struct MatgoResultTests {
    /// 7점(4광 4 + 홍단 3)을 낸 좌석 0의 끝난 판. 피 점수·열끗 점수는 없다.
    static let sevenPoints: [HwatuCard] = [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m01Hongdan, .m02Hongdan, .m03Hongdan]
    static let tenPi: [HwatuCard] = [.m01Pi1, .m01Pi2, .m02Pi1, .m02Pi2, .m03Pi1, .m03Pi2, .m04Pi1, .m04Pi2, .m05Pi1, .m05Pi2]

    private func finished(_ mine: [HwatuCard], _ theirs: [HwatuCard], go: Int = 0, theirGo: Int = 0,
                          shakes: Int = 0, bombs: Int = 0, nagari: Int = 1) -> Matgo.State {
        var s = Matgo.State(dealer: 0, hands: [[], []], floor: [], deck: [], nagari: nagari, rng: 1)
        s.captured = [mine, theirs]
        s.goCount = [go, theirGo]
        s.shakes = [shakes, 0]
        s.bombs = [bombs, 0]
        s.phase = .finished(winner: 0, chongtong: false)
        return s
    }

    /// 상대가 광 한 장과 피 여덟 장을 가져 광박·피박이 없는 판.
    private let safe: [HwatuCard] = [.m12Gwang, .m06Pi1, .m06Pi2, .m07Pi1, .m07Pi2, .m08Pi1, .m08Pi2, .m09Pi1, .m09Pi2]

    @Test("고 가산: 1고 +1, 2고 +2, 3고부터 +2에 2배·4배·8배")
    func 고_가산() {
        let points = (0...5).map { Matgo.result(finished(Self.sevenPoints, safe, go: $0))!.points }
        #expect(points == [7, 8, 9, 18, 36, 72])
        let three = Matgo.result(finished(Self.sevenPoints, safe, go: 3))!
        #expect(three.base == 7 && three.goAdd == 2 && three.goMultiplier == 2 && three.multipliers.isEmpty)
    }

    @Test("피박: 이긴 사람이 피로 점수를 냈고 진 사람 피가 7장 이하(0장 포함)면 2배")
    func 피박() {
        let mine = Self.sevenPoints + Self.tenPi
        let seven: [HwatuCard] = [.m12Gwang, .m06Pi1, .m06Pi2, .m07Pi1, .m07Pi2, .m08Pi1, .m08Pi2, .m09Pi1]
        #expect(Matgo.result(finished(mine, seven))!.multipliers == [.piBak])
        #expect(Matgo.result(finished(mine, [.m12Gwang]))!.multipliers == [.piBak])
        #expect(Matgo.result(finished(mine, safe))!.multipliers.isEmpty)
        #expect(Matgo.result(finished(Self.sevenPoints, seven))!.multipliers.isEmpty)
    }

    @Test("광박: 이긴 사람이 광으로 점수를 냈고 진 사람 광이 없으면 2배")
    func 광박() {
        let noGwang: [HwatuCard] = [.m06Pi1, .m06Pi2, .m07Pi1, .m07Pi2, .m08Pi1, .m08Pi2, .m09Pi1, .m09Pi2]
        #expect(Matgo.result(finished(Self.sevenPoints, noGwang))!.multipliers == [.gwangBak])
        let danOnly: [HwatuCard] = [.m01Hongdan, .m02Hongdan, .m03Hongdan, .m06Cheongdan, .m09Cheongdan, .m10Cheongdan, .m04Yeol]
        #expect(Matgo.result(finished(danOnly, noGwang))!.multipliers.isEmpty)
    }

    @Test("멍따: 이긴 사람 열끗이 7장 이상이면 2배")
    func 멍따() {
        let yeol: [HwatuCard] = [.m02Yeol, .m04Yeol, .m05Yeol, .m06Yeol, .m07Yeol, .m08Yeol, .m10Yeol]
        let r = Matgo.result(finished(yeol, safe))!
        #expect(r.base == 8 && r.multipliers == [.meongTta] && r.points == 16)
    }

    @Test("흔들기·폭탄은 한 번마다 2배, 고박 2배, 나가리 배수를 곱한다")
    func 곱하기() {
        let shaken = Matgo.result(finished(Self.sevenPoints, safe, shakes: 2, bombs: 1))!
        #expect(shaken.multipliers == [.shake, .shake, .bomb] && shaken.points == 56)
        let goBak = Matgo.result(finished(Self.sevenPoints, safe, theirGo: 1))!
        #expect(goBak.multipliers == [.goBak] && goBak.points == 14)
        let nagari = Matgo.result(finished(Self.sevenPoints, safe, nagari: 4))!
        #expect(nagari.nagari == 4 && nagari.points == 28)
        let all = Matgo.result(finished(Self.sevenPoints + Self.tenPi, [], go: 3, theirGo: 1, shakes: 1, nagari: 2))!
        // 기본 7 + 피 1 = 8, 3고 → (8+2)×2 = 20, 피박·광박·흔들기·고박 2^4, 나가리 2
        #expect(all.base == 8 && all.points == 20 * 16 * 2)
        #expect(Set(all.multipliers) == [.piBak, .gwangBak, .shake, .goBak])
    }

    @Test("총통은 10점에 나가리 배수만 곱한다")
    func 총통() {
        var s = finished([], safe, shakes: 1, nagari: 2)
        s.phase = .finished(winner: 0, chongtong: true)
        let r = Matgo.result(s)!
        #expect(r.chongtong && r.base == 10 && r.multipliers.isEmpty && r.points == 20)
    }

    @Test("끝나지 않은 판은 결과가 없고, 스톱 미리보기는 지금 스톱한 결과와 같다")
    func 미리보기() {
        var s = finished(Self.sevenPoints, safe, go: 1)
        s.phase = .goStop(seat: 0)
        s.turn = 0
        #expect(Matgo.result(s) == nil)
        let preview = Matgo.stopPreview(s, seat: 0)
        s.phase = .finished(winner: 0, chongtong: false)
        #expect(preview == Matgo.result(s))
    }
}
