import Testing
import GameCore
@testable import YachtDice

struct MatgoCapturedPresentationTests {
    @Test func 홍단의_마지막_패를_상대가_먹어도_일반_띠_점수의_장수만_알린다() {
        let mine = MatgoTableModel.Captured(tti: [.m01Hongdan, .m02Hongdan])
        let opponent = MatgoTableModel.Captured(tti: [.m03Hongdan])
        let section = MatgoCapturedSummary(mine, opponent: opponent).sections[2]
        #expect(section.remaining == 3)
        #expect(section.sets.isEmpty)
    }

    @Test func 남은_광을_상대가_모두_먹으면_다음_장수를_보이지_않는다() {
        let mine = MatgoTableModel.Captured(gwang: [.m01Gwang, .m03Gwang])
        let opponent = MatgoTableModel.Captured(gwang: [.m08Gwang, .m11Gwang, .m12Gwang])
        #expect(MatgoCapturedSummary(mine, opponent: opponent).sections[0].remaining == nil)
    }

    @Test func 공개된_남은_열끗과_띠와_피로_점수에_못_닿으면_장수를_숨긴다() {
        let opponent = MatgoTableModel.Captured(
            yeol: [.m02Yeol, .m04Yeol, .m05Yeol, .m06Yeol, .m07Yeol],
            tti: [.m03Hongdan, .m04Chodan, .m05Chodan, .m06Cheongdan, .m07Chodan, .m09Cheongdan, .m10Cheongdan],
            pi: HwatuCard.allCases.filter { $0.kind == .pi || $0.kind == .ssangpi })
        let mine = MatgoTableModel.Captured(tti: [.m01Hongdan, .m02Hongdan])
        let sections = MatgoCapturedSummary(mine, opponent: opponent).sections
        #expect(sections[1].remaining == nil)
        #expect(sections[2].remaining == nil)
        #expect(sections[3].remaining == nil)
    }

    @Test func 다음_장수_점수는_고도리와_홍단_보너스를_섞지_않는다() {
        let empty = MatgoCapturedSummary(.init()).sections
        #expect(empty[1].remaining == 5, "고도리 새 세 장을 아무 열끗 세 장처럼 알리지 않는다")
        #expect(empty[2].remaining == 5)
        let hongdan = MatgoCapturedSummary(.init(tti: [.m01Hongdan, .m02Hongdan])).sections
        #expect(hongdan[2].remaining == 3)
    }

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
