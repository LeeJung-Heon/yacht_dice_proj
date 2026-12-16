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

    @Test func 다른_공동_1등은_서버처럼_사람_판돈의_합을_나누고_내_금액은_덮어쓰지_않는다() {
        // 사람 셋(나간 사람 포함)의 판돈 3만 원을 1등 둘이 나눠 1만 5천 원씩 받으므로 각자 +5천 원이다.
        let rows = [row(0, rank: 1, me: true), row(1, rank: 1), row(3, rank: 3, bot: true), row(2, rank: 4, dropped: true)]
        let result = GroupResultPresentation.standings(rows, money: .init(state: .settled, stake: 10_000, amount: 5_000, balanceAfter: nil), isOnline: true)
        #expect(result.rows.map(\.money) == [5_000, 5_000, nil, -10_000])
        #expect(result.rows.map(\.rank) == [1, 1, 3, 4])
    }

    /// 서버 `settle_ranked`(2좌석은 `settle_pay`)가 사람마다 주는 증감. 내 금액도 이 값으로 두어 합이 0인지 함께 본다.
    struct Split: Sendable, CustomTestStringConvertible {
        let name: String
        let stake: Int
        /// 화면에 오는 순서(순위 순)의 좌석, 순위, 나감.
        let seats: [(seat: Int, rank: Int, dropped: Bool)]
        let me: Int
        let expected: [Int]
        var testDescription: String { name }
    }

    static let splits: [Split] = [
        Split(name: "2인 1등 1명", stake: 10_000, seats: [(1, 1, false), (0, 2, false)], me: 0, expected: [10_000, -10_000]),
        Split(name: "4인 1등 1명", stake: 10_000, seats: [(1, 1, false), (0, 2, false), (2, 3, false), (3, 4, false)], me: 0,
              expected: [30_000, -10_000, -10_000, -10_000]),
        Split(name: "4인 1등 2명", stake: 10_000, seats: [(0, 1, false), (1, 1, false), (2, 3, false), (3, 4, false)], me: 0,
              expected: [10_000, 10_000, -10_000, -10_000]),
        // 4만 원을 셋이 나누면 1원이 남아 좌석 순서로 앞인 좌석 0이 1원 더 받는다(화면 순서와 상관없다).
        Split(name: "4인 1등 3명", stake: 10_000, seats: [(2, 1, false), (0, 1, false), (1, 1, false), (3, 4, false)], me: 3,
              expected: [3_333, 3_334, 3_333, -10_000]),
        // 20만 원을 셋이 나누면 2원이 남아 좌석 0과 1이 1원씩 더 받는다.
        Split(name: "나누어떨어지지 않는 판돈", stake: 50_000, seats: [(1, 1, false), (2, 1, false), (0, 1, false), (3, 4, false)], me: 1,
              expected: [16_667, 16_666, 16_667, -50_000]),
        Split(name: "3인 1등 2명", stake: 10_000, seats: [(0, 1, false), (1, 1, false), (2, 3, false)], me: 2,
              expected: [5_000, 5_000, -10_000]),
        // 나간 사람의 판돈도 나누는 돈에 들어간다.
        Split(name: "나간 사람이 있는 판", stake: 10_000, seats: [(0, 1, false), (1, 1, false), (2, 3, false), (3, 4, true)], me: 2,
              expected: [10_000, 10_000, -10_000, -10_000]),
    ]

    @Test(arguments: splits)
    func 다른_사람의_금액은_서버_정산과_같다(split: Split) {
        let rows = split.seats.map { row($0.seat, rank: $0.rank, me: $0.seat == split.me, dropped: $0.dropped) }
        let mine = split.expected[split.seats.firstIndex { $0.seat == split.me }!]
        let money = MatchMoney(state: .settled, stake: split.stake, amount: mine, balanceAfter: nil)
        let result = GroupResultPresentation.standings(rows, money: money, isOnline: true)
        #expect(result.rows.map(\.money) == split.expected)
        #expect(split.expected.reduce(0, +) == 0)
    }

    @Test func 사람이_모두_공동_1등이면_환불이라_모두_0원이다() {
        let rows = [row(0, rank: 1, me: true), row(1, rank: 1), row(2, rank: 1), row(3, rank: 1)]
        let result = GroupResultPresentation.standings(rows, money: .init(state: .refunded, stake: 10_000, amount: 0, balanceAfter: nil), isOnline: true)
        #expect(result.settled && result.rows.map(\.money) == [0, 0, 0, 0])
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
