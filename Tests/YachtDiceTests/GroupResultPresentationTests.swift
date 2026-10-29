import Testing
@testable import YachtDice

@Suite("다인 판 결과를 화면으로 옮긴다")
struct GroupResultPresentationTests {
    private func row(_ seat: Int, rank: Int?, bot: Bool = false, me: Bool = false, dropped: Bool = false) -> GroupStanding {
        GroupStanding(seat: seat, name: "참가자\(seat)", total: 300 - seat * 10, rank: rank,
                      dropped: dropped, isBot: bot, isMe: me)
    }

    @Test func 내_금액과_아바타는_서버_값을_그대로_옮긴다() {
        let rows = [row(1, rank: 1), row(3, rank: 2, bot: true), row(0, rank: 3, me: true), row(2, rank: 4, dropped: true)]
        let money = MatchMoney(state: .settled, stake: 30_000, amount: -29_999, balanceAfter: 10_000)
        let result = GroupResultPresentation.standings(rows, avatarStyles: [1: 7], money: money, isOnline: true)
        #expect(result.rows.map(\.id) == [1, 3, 0, 2])
        #expect(result.rows.map(\.money) == [60_000, nil, -29_999, -30_000])
        #expect(result.rows[0].avatarStyle == 7)
        #expect(result.rows[3].score == nil && result.rows[3].dropped)
        #expect(result.settled)
    }

    @Test func 컴퓨터가_1등이어도_최고_사람이_돈을_받는다() {
        let rows = [row(3, rank: 1, bot: true), row(1, rank: 2), row(0, rank: 3, me: true), row(2, rank: 4, dropped: true)]
        let result = GroupResultPresentation.standings(rows, money: .init(state: .settled, stake: 10_000, amount: -10_000, balanceAfter: nil), isOnline: true)
        #expect(result.rows.map(\.money) == [nil, 20_000, -10_000, -10_000])
    }

    @Test func 다른_공동_1등은_문서의_식으로_나누고_내_금액은_덮어쓰지_않는다() {
        let rows = [row(0, rank: 1, me: true), row(1, rank: 1), row(3, rank: 3, bot: true), row(2, rank: 4, dropped: true)]
        let result = GroupResultPresentation.standings(rows, money: .init(state: .settled, stake: 10_000, amount: 5_000, balanceAfter: nil), isOnline: true)
        #expect(result.rows.map(\.money) == [5_000, 10_000, nil, -10_000])
        #expect(result.rows.map(\.rank) == [1, 1, 3, 4])
    }

    @Test func 지갑_응답이_없거나_정산_중이면_금액을_확정하지_않는다() {
        let rows = [row(0, rank: 1, me: true), row(1, rank: 2), row(2, rank: 3, bot: true)]
        let pending = MatchMoney(state: .pending, stake: 10_000, amount: 0, balanceAfter: nil)
        for money in [nil, pending] {
            let result = GroupResultPresentation.standings(rows, money: money, isOnline: true)
            #expect(!result.settled)
            #expect(result.rows.allSatisfy { $0.money == nil })
        }
    }

    @Test func 반환된_판돈은_모든_사람의_증감이_0이다() {
        let rows = [row(0, rank: nil, me: true), row(1, rank: nil), row(2, rank: nil, bot: true)]
        for state: MatchMoney.State in [.refunded, .disputed] {
            let result = GroupResultPresentation.standings(rows, money: .init(state: state, stake: 10_000, amount: 0, balanceAfter: nil), isOnline: true)
            #expect(result.rows.map(\.money) == [0, 0, nil])
            #expect(result.settled && !result.showsRanks)
        }
    }

    @Test func 로컬_판은_정산을_기다리지_않고_돈을_표시하지_않는다() {
        let rows = [row(0, rank: 1, me: true), row(1, rank: 2, bot: true), row(2, rank: 3, bot: true)]
        let result = GroupResultPresentation.standings(rows, money: nil, isOnline: false)
        #expect(result.settled && result.rows.allSatisfy { $0.money == nil })
    }
}
