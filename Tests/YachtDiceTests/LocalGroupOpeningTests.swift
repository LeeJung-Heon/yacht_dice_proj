import Testing
import GameCore
@testable import YachtDice

/// 기기 안 여럿 가위바위보 심판은 서버 `group_rps_settle`·`group_rps_choose`와 같은 판정을 한다(컴퓨터 대전 섯다).
@Suite("기기 안 여럿 가위바위보")
struct LocalGroupOpeningTests {
    private func referee(_ bots: [Int: Hand]) -> LocalGroupOpeningTransport {
        LocalGroupOpeningTransport(seats: 3, bots: [1, 2], hands: { _, seat in bots[seat] ?? .rock })
    }

    @Test("처음부터 컴퓨터는 이미 냈고 사람만 기다린다")
    func 컴퓨터는_바로_낸다() {
        let t = referee([1: .rock, 2: .paper])
        #expect(t.current.thrown == [false, true, true] && t.current.active == [0, 1, 2] && t.current.round == 1)
    }

    @Test("셋이 모두 같으면 allSame으로 다시 내고, 셋이 다 나오면 allThree로 다시 낸다")
    func 다시_내기() async throws {
        let same = try await referee([1: .rock, 2: .rock]).throwHand(.rock)
        #expect(same.round == 2 && same.redo == "allSame" && same.lastHands == [0, 0, 0] && same.thrown == [false, true, true])
        let three = try await referee([1: .paper, 2: .scissors]).throwHand(.rock)
        #expect(three.round == 2 && three.redo == "allThree" && three.lastHands == [0, 1, 2])
    }

    @Test("이긴 손이 둘이면 그 둘만 다시 낸다")
    func 둘만_다시() async throws {
        let next = try await referee([1: .rock, 2: .scissors]).throwHand(.rock)
        #expect(next.round == 2 && next.active == [0, 1] && next.redo == nil && next.thrown == [false, true, false])
        #expect(next.lastHands == [0, 0, 2])
    }

    @Test("사람이 마지막에 남으면 사람이 방향을 고르고 고른 방향이 붙는다")
    func 사람이_고른다() async throws {
        let t = referee([1: .scissors, 2: .scissors])
        let chooser = try await t.throwHand(.rock)
        #expect(chooser.chooser == 0 && chooser.firstSeat == nil)
        let decided = try await t.chooseDirection(false)
        #expect(decided.firstSeat == 0 && decided.direction == -1 && decided.seed != nil)
    }

    @Test("컴퓨터가 마지막에 남으면 시계 방향으로 바로 정해진다")
    func 컴퓨터가_고른다() async throws {
        let decided = try await referee([1: .rock, 2: .scissors]).throwHand(.scissors)
        #expect(decided.chooser == 1 && decided.firstSeat == 1 && decided.direction == 1 && decided.seed != nil)
    }

    @Test("정해진 뒤나 차례가 아닐 때 내면 상태를 바꾸지 않는다")
    func 정해진_뒤() async throws {
        let t = referee([1: .rock, 2: .scissors])
        let decided = try await t.throwHand(.scissors)
        #expect(try await t.throwHand(.rock) == decided)
        #expect(try await t.chooseDirection(false) == decided)
    }
}
