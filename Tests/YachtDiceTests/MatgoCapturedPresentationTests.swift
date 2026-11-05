import Testing
import GameCore
@testable import YachtDice

struct MatgoCapturedPresentationTests {
    @Test func 먹은_패는_족보끼리_붙이고_그_안에서_월순으로_놓는다() {
        let captured = MatgoTableModel.Captured(
            gwang: [.m12Gwang, .m08Gwang, .m01Gwang, .m11Gwang, .m03Gwang],
            yeol: [.m12Yeol, .m05Yeol, .m08Yeol, .m04Yeol, .m02Yeol],
            tti: [.m12Tti, .m07Chodan, .m10Cheongdan, .m03Hongdan, .m01Hongdan, .m04Chodan, .m06Cheongdan],
            pi: [.m03Pi2, .m12Ssangpi, .m01Pi1, .m09Yeol, .m11Ssangpi, .m03Pi1],
            piCount: 9, gukjinAsPi: true)
        #expect(MatgoCapturedGroup.gwang.cards(in: captured) == [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m12Gwang])
        #expect(MatgoCapturedGroup.yeol.cards(in: captured) == [.m02Yeol, .m04Yeol, .m08Yeol, .m05Yeol, .m12Yeol])
        #expect(MatgoCapturedGroup.tti.cards(in: captured) == [.m01Hongdan, .m03Hongdan, .m06Cheongdan, .m10Cheongdan, .m04Chodan, .m07Chodan, .m12Tti])
        #expect(MatgoCapturedGroup.pi.cards(in: captured) == [.m09Yeol, .m11Ssangpi, .m12Ssangpi, .m01Pi1, .m03Pi1, .m03Pi2])
    }
}
