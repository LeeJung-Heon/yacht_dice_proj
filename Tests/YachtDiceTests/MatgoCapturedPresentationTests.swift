import Testing
import GameCore
@testable import YachtDice

struct MatgoCapturedPresentationTests {
    @Test func 묶음_점수와_진행은_엔진의_족보와_쌍피_계산을_따른다() {
        let deal = MatgoFixtureScene.capturedMany.deal
        let mine = MatgoCapturedSummary(deal.model.me.captured).sections
        #expect(mine.map(\.cards.count) == [2, 4, 3, 6])
        #expect(mine.map(\.points) == [0, 0, 3, 0])
        #expect(mine[0].remaining == 1)
        #expect(mine[1].remaining == 1)
        #expect(mine[2].remaining == 2)
        #expect(mine[3].piCount == 8 && mine[3].remaining == 2)
        #expect(mine[2].sets == [.hongdan])
        let theirs = MatgoCapturedSummary(deal.model.opponent.captured).sections
        #expect(theirs.map(\.cards.count) == [3, 4, 7, 3])
        #expect(theirs.map(\.points) == [2, 5, 9, 0])
        #expect(theirs[1].sets == [.godori])
        #expect(theirs[2].sets == [.cheongdan, .chodan])
    }

    @Test func 비광을_포함한_광과_완성한_묶음도_엔진으로_계산한다() {
        let all = HwatuCard.allCases
        let captured = MatgoTableModel.Captured(gwang: all.filter { $0.kind == .gwang },
                                                yeol: all.filter { $0.kind == .yeol },
                                                tti: all.filter { $0.kind == .tti },
                                                pi: all.filter { $0.kind == .pi || $0.kind == .ssangpi })
        let sections = MatgoCapturedSummary(captured).sections
        #expect(sections.allSatisfy { $0.remaining == nil })
        #expect(sections.reduce(0) { $0 + $1.points } == MatgoScore.score(all, gukjinAsPi: false).total)
        #expect(sections[0].points == 15)
    }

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
