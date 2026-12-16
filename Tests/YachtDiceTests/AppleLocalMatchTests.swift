import Foundation
import Testing
import GameCore
import YachtBot
@testable import YachtDice

/// 테스트가 움직이는 시계.
@MainActor
private final class TestClock {
    var date = Date(timeIntervalSince1970: 1_000_000)
    func advance(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds) }
}

@MainActor
@Suite("사과 게임 기기 안 대전", .serialized)
struct AppleLocalMatchTests {
    private let clock = TestClock()

    private func match(_ computers: [BotDifficulty] = [], seed: UInt64 = 7, columns: Int = 6, rows: Int = 5,
                       seconds: TimeInterval = 120, delay: Duration = .milliseconds(1), fakeClock: Bool = true) -> AppleLocalMatch {
        let clock = clock
        let now: @MainActor () -> Date
        if fakeClock { now = { clock.date } } else { now = { Date() } }
        return AppleLocalMatch(computers: computers, seed: seed, columns: columns, rows: rows, seconds: seconds,
                               now: now, computerDelay: { _ in delay })
    }

    private func until(_ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// 가로 2 × 세로 1 판의 두 사과 합이 10인 씨앗(둘 수 있는 수가 딱 하나다).
    private func oneMoveSeed() -> UInt64 {
        var seed: UInt64 = 0
        while AppleGame.initial(seed: seed, columns: 2, rows: 1).cells.reduce(0, +) != AppleGame.target { seed += 1 }
        return seed
    }

    private func firstMove(_ m: AppleLocalMatch) throws -> AppleGame.Rect {
        try #require(AppleGame.validMoves(in: m.boards[0]).first)
    }

    /// 사과 하나만 든 사각형(합이 1–9라 성립하지 않는다).
    private func singleApple(_ m: AppleLocalMatch) throws -> AppleGame.Rect {
        let index = try #require(m.boards[0].cells.firstIndex { $0 > 0 })
        let cell = AppleGame.Cell(column: index % m.boards[0].columns, row: index / m.boards[0].columns)
        return AppleGame.Rect(cell, cell)
    }

    @Test("모든 좌석이 같은 씨앗의 판을 받고 컴퓨터는 최대 셋이며 씨앗을 주지 않으면 무작위다")
    func 같은_판() {
        let m = match([.easy, .normal, .hard], seed: 7, columns: 6, rows: 5)
        #expect(m.boards == Array(repeating: AppleGame.initial(seed: 7, columns: 6, rows: 5), count: 4))
        #expect(m.levels == [nil, .easy, .normal, .hard] && m.seed == 7)
        #expect(m.names == ["나", "컴퓨터 1", "컴퓨터 2", "컴퓨터 3"] && m.scores == [0, 0, 0, 0])
        #expect(match([.easy, .easy, .easy, .easy, .easy]).levels.count == 4)
        #expect(match([.hard]).names == ["나", "컴퓨터"] && match().names == ["나"])
        let a = AppleLocalMatch(computers: [], columns: 6, rows: 5), b = AppleLocalMatch(computers: [], columns: 6, rows: 5)
        #expect(a.seed != b.seed)
    }

    @Test("시작 전에는 시간이 흐르지 않고 사람도 컴퓨터도 두지 못한다")
    func 시작_전() async throws {
        let m = match([.normal], seconds: 120)
        #expect(m.phase == .ready && m.endsAt == nil && m.remaining == 120)
        clock.advance(50)
        #expect(m.remaining == 120)
        let before = m.boards
        #expect(!m.play(try firstMove(m)))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(m.boards == before && m.phase == .ready)
    }

    @Test("사람의 수는 성립할 때만 적용하고, 같은 사각형을 연달아 두 번 두면 두 번째는 받지 않는다")
    func 사람의_수() throws {
        let m = match()
        m.start()
        defer { m.stop() }
        let single = try singleApple(m)
        #expect(!m.play(single) && m.scores == [0])
        let move = try firstMove(m)
        let removed = AppleGame.apples(in: move, of: m.boards[0]).count
        #expect(m.play(move) && m.scores == [removed])
        #expect(!m.play(move) && m.scores == [removed])
        #expect(m.phase == .playing)
    }

    @Test("남은 시간은 끝나는 시각 기준이라 앱이 멈췄다 돌아와도 틀어지지 않는다")
    func 남은_시간() throws {
        let m = match(seconds: 120)
        m.start()
        defer { m.stop() }
        #expect(m.endsAt == clock.date.addingTimeInterval(120) && m.remaining == 120)
        clock.advance(30)
        #expect(m.remaining == 90)
        clock.advance(200)
        #expect(m.remaining == 0)
        let move = try firstMove(m)
        #expect(!m.play(move) && m.phase == .finished(.timeUp))
    }

    @Test("시간이 다 되는 순간의 수는 받지 않고 판이 끝난다")
    func 시간이_다_되는_순간() throws {
        let m = match(seconds: 60)
        m.start()
        defer { m.stop() }
        clock.advance(60 - 0.001)
        #expect(m.play(try firstMove(m)))
        clock.advance(0.001)
        let late = try firstMove(m)
        #expect(!m.play(late) && m.phase == .finished(.timeUp) && m.remaining == 0)
    }

    @Test("제한 시간이 지나면 시계가 스스로 판을 끝낸다")
    func 시계가_끝낸다() async {
        let m = match(seconds: 0.1, fakeClock: false)
        m.start()
        defer { m.stop() }
        await until { m.phase != .playing }
        #expect(m.phase == .finished(.timeUp))
    }

    @Test("끝난 뒤에는 사람과 컴퓨터의 수를 모두 받지 않는다")
    func 끝난_뒤() async throws {
        let m = match([.easy, .hard], columns: 8, rows: 6)
        m.start()
        defer { m.stop() }
        await until { m.scores[1] > 0 && m.scores[2] > 0 }
        clock.advance(121)
        let move = try firstMove(m)
        #expect(!m.play(move) && m.phase == .finished(.timeUp))
        let after = m.boards
        try? await Task.sleep(for: .milliseconds(40))
        #expect(m.boards == after && !m.play(move))
    }

    @Test("컴퓨터는 자기 판에서만 두고 점수는 지운 사과 수다")
    func 컴퓨터가_둔다() async {
        let m = match([.easy, .normal, .hard], columns: 8, rows: 6)
        m.start()
        defer { m.stop() }
        await until { m.scores.dropFirst().allSatisfy { $0 > 0 } }
        #expect(m.scores.dropFirst().allSatisfy { $0 > 0 })
        #expect(m.boards[0] == AppleGame.initial(seed: 7, columns: 8, rows: 6))
        for board in m.boards { #expect(board.score == board.cells.filter { $0 == 0 }.count) }
    }

    @Test("모든 좌석이 더 둘 수 없으면 시간이 남아도 일찍 끝나고 동점은 같은 순위다")
    func 모두_막힘() async throws {
        let m = match([.normal], seed: oneMoveSeed(), columns: 2, rows: 1, seconds: 120)
        m.start()
        defer { m.stop() }
        #expect(m.play(try firstMove(m)))
        #expect(m.phase == .playing)
        await until { m.phase != .playing }
        #expect(m.phase == .finished(.noMoves) && m.scores == [2, 2] && m.remaining == 120)
        #expect(m.standings.map(\.rank) == [1, 1] && m.standings.map(\.seat) == [0, 1])
    }

    @Test("혼자 하는 판은 내가 막히면 바로 끝나고, 처음부터 둘 수 없는 판은 시작하자마자 끝난다")
    func 혼자_하는_판() throws {
        let solo = match(seed: oneMoveSeed(), columns: 2, rows: 1)
        solo.start()
        let only = try firstMove(solo)
        #expect(solo.play(only) && solo.phase == .finished(.noMoves))
        let empty = match([.hard], columns: 1, rows: 1)
        empty.start()
        #expect(empty.phase == .finished(.noMoves) && !empty.play(AppleGame.Rect(.init(column: 0, row: 0), .init(column: 0, row: 0))))
    }

    @Test("화면 모델로 읽으면 시작 전은 ready, 진행 중은 playing, 끝은 순위를 실은 로컬 결과이고 상대는 컴퓨터 좌석이다")
    func 화면_모델() async throws {
        let m = match([.normal, .hard], seed: oneMoveSeed(), columns: 2, rows: 1, seconds: 120)
        let model: any AppleMatchModel = m
        #expect(model.stage == .ready && model.startsIn == nil && model.board == m.boards[0])
        #expect(model.rivals.map(\.seat) == [1, 2] && model.rivals.map(\.name) == ["컴퓨터 1", "컴퓨터 2"])
        #expect(model.rivals.allSatisfy { !$0.left && $0.present && $0.score == 0 })
        m.start()
        defer { m.stop() }
        #expect(model.stage == .playing)
        #expect(model.play(try firstMove(m)))
        await until { m.phase != .playing }
        guard case .finished(let result) = model.stage else { Issue.record("끝나지 않았다: \(model.stage)"); return }
        #expect(result.reason == .noMoves && !result.isOnline && result.money == nil && result.standings == m.standings)
        #expect(result.presentation.settled && result.presentation.rows.allSatisfy { $0.money == nil })
    }

    @Test("순위는 점수 순이고 동점은 같은 순위(1·2·2·4)이며 결과 줄은 순위·좌석 순이다")
    func 순위() {
        #expect(AppleLocalMatch.ranks([5, 3, 3, 1]) == [1, 2, 2, 4])
        #expect(AppleLocalMatch.ranks([2, 2, 0, 7]) == [2, 2, 4, 1])
        #expect(AppleLocalMatch.ranks([0]) == [1])
        let rows = match([.easy, .hard]).standings
        #expect(rows.map(\.seat) == [0, 1, 2] && rows.map(\.rank) == [1, 1, 1])
        #expect(rows.map(\.isMe) == [true, false, false] && rows.map(\.isBot) == [false, true, true])
        #expect(rows.map(\.name) == ["나", "컴퓨터 1", "컴퓨터 2"] && rows.allSatisfy { !$0.dropped && $0.total == 0 })
    }

    @Test("판을 닫으면 컴퓨터가 더 두지 않고 사람의 수도 받지 않는다")
    func 닫기() async throws {
        let m = match([.easy, .normal], columns: 8, rows: 6, delay: .milliseconds(5))
        m.start()
        await until { m.scores[1] > 0 }
        m.stop()
        let closed = m.boards
        try? await Task.sleep(for: .milliseconds(60))
        #expect(m.boards == closed)
        #expect(!m.play(try firstMove(m)))
    }
}
