import Foundation
import Testing
import GameCore
@testable import YachtDice

@MainActor
@Suite("온라인 사과 게임 한 판")
struct AppleOnlineMatchTests {
    private let man = 10_000
    /// 3·7, 1·9, 4·6 세 수를 지우면 모두 비는 판.
    private let small = AppleGame.State(columns: 6, rows: 1, cells: [3, 7, 1, 9, 4, 6])!
    /// 몇 수를 지워도 둘 수가 남는 판.
    private let wide = AppleGame.State(columns: 10, rows: 1, cells: [3, 7, 1, 9, 4, 6, 2, 8, 5, 5])!

    /// 2+3+5, 1+9, 4+6: 셋·둘·둘을 지우는 판.
    private let triple = AppleGame.State(columns: 7, rows: 1, cells: [2, 3, 5, 1, 9, 4, 6])!
    /// 1+2+3+4, 5+5: 넷·둘을 지우는 판.
    private let four = AppleGame.State(columns: 6, rows: 1, cells: [1, 2, 3, 4, 5, 5])!

    private func rect(_ from: Int, _ to: Int) -> AppleGame.Rect { .init(.init(column: from, row: 0), .init(column: to, row: 0)) }

    private func started(_ board: AppleGame.State? = nil, seats: Int = 2, seconds: TimeInterval = 90) -> InMemoryAppleServer {
        InMemoryAppleServer(board: board ?? wide, seats: seats, startsAt: Date().addingTimeInterval(-1), seconds: seconds)
    }

    /// 가짜 서버에 붙은 한 좌석의 판. 화면에 보이는 상태로 시작한다.
    private func session(_ server: InMemoryAppleServer, seat: Int = 0, transport: InMemoryTurnTransport? = nil,
                         names: [String] = ["나", "하늘"], latency: Duration = .zero) async -> (AppleOnlineMatch, InMemoryTurnTransport) {
        let transport = transport ?? InMemoryTurnTransport.pair().0
        await server.attach(transport, seat: seat)
        let match = AppleOnlineMatch(matchID: UUID(), mySeat: seat, names: names, stake: man, transport: transport,
                                     backend: await server.backend(seat: seat, latency: latency),
                                     clockTiming: .init(heartbeat: .seconds(60)), pollInterval: .seconds(30), retryDelay: .milliseconds(10))
        match.start()
        match.setOnScreen(true)
        return (match, transport)
    }

    private func until(_ seconds: Double = 4, _ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func 먼저_지운_뒤_서버가_확인한다() async {
        let server = started()
        let (match, _) = await session(server, latency: .milliseconds(150))
        defer { match.stop() }
        await until { match.stage == .playing }
        #expect(match.board == wide && match.seconds == 90 && match.startsIn == nil)
        #expect(match.play(rect(0, 1)))
        #expect(match.board.score == 2 && match.pending == [rect(0, 1)])
        #expect(!match.play(rect(0, 2)))
        await until { match.pending.isEmpty }
        let boards = await server.boards
        #expect(boards[0] == match.board && match.snapshot?.scores == [2, 0] && match.lastError == nil)
    }

    @Test func 큐는_앞의_응답을_받은_뒤에_다음_것을_보낸다() async {
        let server = started()
        let (match, _) = await session(server, latency: .milliseconds(120))
        defer { match.stop() }
        await until { match.stage == .playing }
        #expect(match.play(rect(0, 1)) && match.play(rect(2, 3)) && match.play(rect(4, 5)))
        try? await Task.sleep(for: .milliseconds(50))
        let sent = await server.clears.count
        #expect(sent == 1 && match.pending.count == 3)
        await until { match.pending.isEmpty }
        let clears = await server.clears
        #expect(clears.map(\.rect) == [rect(0, 1), rect(2, 3), rect(4, 5)])
        #expect(clears.allSatisfy(\.applied) && match.board.score == 6)
    }

    @Test func 거절이_있어도_큐를_끝까지_보내고_빌_때_서버_판으로_바꾼다() async {
        let server = started()
        await server.rejectNext(1)
        let (match, _) = await session(server, latency: .milliseconds(80))
        defer { match.stop() }
        await until { match.stage == .playing }
        #expect(match.play(rect(0, 1)) && match.play(rect(2, 3)))
        await until { match.pending.count == 1 }
        // 큐가 남아 있는 동안에는 먼저 지운 판을 그대로 둔다.
        #expect(match.board.score == 4)
        await until { match.pending.isEmpty }
        let clears = await server.clears, boards = await server.boards
        #expect(clears.map(\.applied) == [false, true])
        #expect(match.board.score == 2 && Array(match.board.cells.prefix(4)) == [3, 7, 0, 0] && match.board == boards[0])
    }

    @Test func 통신이_끊기면_같은_사각형을_다시_보낸다() async {
        let server = started()
        await server.failNext(2)
        let (match, _) = await session(server)
        defer { match.stop() }
        await until { match.stage == .playing }
        #expect(match.play(rect(0, 1)))
        await until { match.pending.isEmpty }
        let clears = await server.clears
        #expect(clears == [.init(seat: 0, rect: rect(0, 1), applied: true)])
        #expect(match.board.score == 2 && match.lastError == nil)
    }

    @Test func 처리한_뒤_응답을_잃으면_다시_보내도_한_번만_지운다() async {
        let server = started()
        await server.failNext(1, afterApplying: true)
        let (match, _) = await session(server)
        defer { match.stop() }
        await until { match.stage == .playing }
        #expect(match.play(rect(0, 1)))
        await until { match.pending.isEmpty }
        let clears = await server.clears, scores = await server.scores, boards = await server.boards
        #expect(clears.map(\.applied) == [true, false] && scores == [2, 0])
        #expect(match.board.score == 2 && match.board == boards[0])
    }

    @Test func 끝_시각에_입력을_막고_여유_안의_큐는_처리한다() async {
        // 끝 시각은 1초 뒤다. 첫 응답이 끝 시각 뒤에 오므로 둘째 지우기는 끝 시각과 여유 1초 사이에 처리된다.
        let server = started(seconds: 2)
        let (match, _) = await session(server, latency: .milliseconds(1200))
        defer { match.stop() }
        var finished = 0
        match.onFinished = { finished += 1 }
        await until { match.stage == .playing }
        #expect(match.play(rect(0, 1)) && match.play(rect(2, 3)))
        await until { match.stage == .waiting }
        #expect(match.stage == .waiting && !match.play(rect(4, 5)) && match.pending.count == 2)
        await until { match.pending.isEmpty }
        let clears = await server.clears
        #expect(clears.map(\.applied) == [true, true] && match.board.score == 4)
        // 둘째 응답이 닿은 때에는 여유도 지났다. 앱의 match_tick·clock_sweep 대신 끝을 부른다.
        await server.tick()
        await until { match.result != nil }
        #expect(match.result?.reason == .timeUp && match.result?.standings.map(\.total) == [4, 0] && finished == 1)
        #expect(match.remaining == 0)
    }

    @Test func 끝_시각_더하기_여유가_지나면_남은_큐를_버리고_서버_판으로_돌린다() async {
        let server = started(seconds: 1.3)
        let (match, _) = await session(server, latency: .milliseconds(1500))
        defer { match.stop() }
        await until { match.stage == .playing }
        #expect(match.play(rect(0, 1)) && match.play(rect(2, 3)))
        #expect(match.board.score == 4)
        await until { match.pending.isEmpty && match.board.score == 2 }
        let clears = await server.clears, boards = await server.boards
        #expect(clears.count == 1 && match.board.score == 2 && match.board == boards[0])
    }

    @Test func 막히면_큐를_비운_뒤_한_번만_신고하고_기다린다() async {
        let server = started(small)
        let (match, _) = await session(server, latency: .milliseconds(40))
        defer { match.stop() }
        await until { match.stage == .playing }
        #expect(match.play(rect(0, 1)) && match.play(rect(2, 3)) && match.play(rect(4, 5)))
        await until { !(match.stage == .playing) }
        #expect(match.stage == .waiting)
        await until { match.done[0] }
        match.refresh()
        try? await Task.sleep(for: .milliseconds(100))
        let clears = await server.clears, reports = await server.reports
        #expect(clears.map(\.applied) == [true, true, true] && reports == [0])
        #expect(match.stage == .waiting && match.result == nil && match.board.score == 6)
    }

    @Test func 모두_막히면_done으로_끝난다() async {
        let server = started(small)
        let (a, b) = InMemoryTurnTransport.pair()
        let (mine, _) = await session(server, seat: 0, transport: a)
        let (theirs, _) = await session(server, seat: 1, transport: b)
        defer { mine.stop(); theirs.stop() }
        await until { mine.stage == .playing && theirs.stage == .playing }
        for match in [mine, theirs] { _ = match.play(rect(0, 1)); _ = match.play(rect(2, 3)); _ = match.play(rect(4, 5)) }
        await until { mine.result != nil && theirs.result != nil }
        #expect(mine.result?.reason == .noMoves && theirs.result?.reason == .noMoves)
        let reports = await server.reports
        #expect(mine.result?.standings.map(\.rank) == [1, 1] && reports.sorted() == [0, 1])
    }

    @Test func 상대_점수는_행_방송으로_바뀐다() async throws {
        let server = started()
        let (match, _) = await session(server)
        defer { match.stop() }
        await until { match.stage == .playing }
        _ = try await server.clear(seat: 1, rect: rect(0, 1))
        await until { match.rivals.first?.score == 2 }
        #expect(match.rivals == [AppleRival(seat: 1, name: "하늘", score: 2, left: false, present: true)])
        #expect(match.board.score == 0 && match.revision == 1)
    }

    @Test func 다시_들어오면_서버_판과_점수로_시작한다() async throws {
        let server = started()
        _ = try await server.clear(seat: 0, rect: rect(0, 1))
        _ = try await server.clear(seat: 1, rect: rect(2, 3))
        _ = try await server.clear(seat: 1, rect: rect(4, 5))
        let (match, _) = await session(server)
        defer { match.stop() }
        await until { match.stage == .playing }
        let boards = await server.boards
        #expect(match.board == boards[0] && match.board.score == 2 && match.rivals.first?.score == 4)
        #expect(match.pending.isEmpty && match.revision == 3)
    }

    @Test func 신고한_뒤_다시_들어오면_다시_신고하지_않고_기다린다() async throws {
        let server = started(small)
        for r in [rect(0, 1), rect(2, 3), rect(4, 5)] { _ = try await server.clear(seat: 0, rect: r) }
        _ = try await server.reportDone(seat: 0)
        let (match, _) = await session(server)
        defer { match.stop() }
        await until { match.stage == .waiting }
        try? await Task.sleep(for: .milliseconds(100))
        let reports = await server.reports
        #expect(match.stage == .waiting && reports == [0])
    }

    @Test func 끝_시각이_지난_판에_다시_들어오면_결과만_보인다() async throws {
        let server = InMemoryAppleServer(board: wide, startsAt: Date().addingTimeInterval(-100))
        await server.tick()
        let (match, _) = await session(server)
        defer { match.stop() }
        await until { match.result != nil }
        let result = try #require(match.result)
        #expect(result.reason == .timeUp && match.stage == .finished(result) && !match.play(rect(0, 1)))
    }

    @Test func 연결이_끊긴_동안에는_입력을_막는다() async {
        let server = started()
        let (match, _) = await session(server)
        defer { match.stop() }
        await until { match.stage == .playing }
        match.setOnScreen(false)
        #expect(match.stage == .connecting && !match.play(rect(0, 1)))
        match.setOnScreen(true)
        #expect(match.stage == .connecting)
        // 돌아온 뒤 새 시계가 오면 다시 받는다.
        await server.setPresent(true, seat: 0)
        await until { match.stage == .playing }
        #expect(match.play(rect(0, 1)))
    }

    @Test func 나가기가_실패하면_판이_이어지고_오류가_다음_성공까지_남는다() async {
        let server = started()
        let (match, transport) = await session(server)
        defer { match.stop() }
        await until { match.stage == .playing }
        transport.failNextLeaves(1)
        #expect(await match.leave() == false)
        #expect(match.stage == .playing && match.result == nil && match.lastError == "나가지 못했다. 다시 해 주세요")
        // 받은 지우기 응답이 오류를 지운다.
        #expect(match.play(rect(0, 1)))
        await until { match.pending.isEmpty }
        #expect(match.lastError == nil)
        // 사용자가 닫아도 지운다.
        transport.failNextLeaves(1)
        #expect(await match.leave() == false && match.lastError != nil)
        match.dismissError()
        #expect(match.lastError == nil)
        // 나가기가 성공하면 지운다.
        transport.failNextLeaves(1)
        #expect(await match.leave() == false && match.lastError != nil)
        #expect(await match.leave() == true)
        #expect(match.lastError == nil && transport.leaveCount == 1)
        await until { match.result != nil }
        #expect(match.result?.reason == .iLeft)
    }

    /// 첫 스냅샷이 서버 시각보다 먼저 오고 기기 시계가 서버보다 많이 빠르면, 기기 시각으로는 끝 시각 + 여유가 지난 것처럼 보인다.
    /// 서버 시각이 오면 다시 재서 지우기를 서버에 보낸다.
    @Test func 기기_시계가_빨라도_서버_시각이_오면_지우기를_보낸다() async {
        // 기기 시각으로는 200초 전에 시작해 110초 전에 끝난 판이다. 서버 시각은 기기보다 150초 늦어 끝까지 40초 남았다.
        let server = InMemoryAppleServer(board: wide, startsAt: Date().addingTimeInterval(-200), seconds: 90)
        let transport = InMemoryTurnTransport.pair().0
        let match = AppleOnlineMatch(matchID: UUID(), mySeat: 0, names: ["나", "하늘"], stake: man, transport: transport,
                                     backend: await server.backend(seat: 0), clockTiming: .init(heartbeat: .seconds(60)),
                                     pollInterval: .seconds(30), retryDelay: .milliseconds(10))
        defer { match.stop() }
        match.start()
        match.setOnScreen(true)
        await until { match.snapshot != nil }
        #expect(match.stage == .connecting)
        let serverNow = Date().addingTimeInterval(-150)
        let endsAt = await server.endsAt
        let clock = MatchClock(phase: .play, actors: [], limitMs: 90_000, deadline: endsAt, misses: [0, 0], present: [true, true],
                               seen: [serverNow, serverNow], awayUsedMs: [0, 0], awaySince: [nil, nil], started: true, end: nil)
        transport.emitClock(ClockUpdate(clock: clock, status: "playing", winnerSeat: nil, serverNow: serverNow, eventCount: 0,
                                        revision: serverNow, endReason: nil))
        await until { match.stage == .playing }
        #expect(match.stage == .playing && match.play(rect(0, 1)))
        await until { match.pending.isEmpty }
        let clears = await server.clears
        #expect(clears.map(\.rect) == [rect(0, 1)])
    }

    /// 서버는 나가기가 닿은 시각을 시작 시각과 비교하므로, 시작이 가까우면 무효 안내를 띄우지도 보내지도 않는다.
    @Test func 시작까지_여유보다_짧게_남으면_무효_나가기를_보내지_않는다() async {
        let soon = InMemoryAppleServer(board: wide, startsAt: Date().addingTimeInterval(1.3))
        let (near, _) = await session(soon)
        defer { near.stop() }
        await until { near.stage != .connecting }
        #expect(near.stage == .countdown && (near.startsIn ?? 0) < AppleOnlineMatch.voidLeaveMargin)
        #expect(!near.canLeaveBeforeStart)
        let later = InMemoryAppleServer(board: wide, startsAt: Date().addingTimeInterval(30))
        let (far, _) = await session(later)
        defer { far.stop() }
        await until { far.stage == .countdown }
        #expect(far.canLeaveBeforeStart)
        // 시작 뒤에는 무효 나가기가 아니다.
        let (playing, _) = await session(started())
        defer { playing.stop() }
        await until { playing.stage == .playing }
        #expect(!playing.canLeaveBeforeStart)
    }

    @Test func 시작_전에는_카운트다운이고_나가면_무효다() async throws {
        let server = InMemoryAppleServer(board: wide, startsAt: Date().addingTimeInterval(30))
        let (match, transport) = await session(server)
        defer { match.stop() }
        await until { match.stage == .countdown }
        #expect(match.stage == .countdown && (match.startsIn ?? 0) > 25 && match.remaining == 90 && !match.play(rect(0, 1)))
        await match.leave()
        await until { match.result != nil }
        let result = try #require(match.result)
        #expect(transport.leaveCount == 1 && result.reason == .void && !result.presentation.showsRanks && !result.presentation.settled)
        match.money = MatchMoney(state: .refunded, stake: man, amount: 0, balanceAfter: nil)
        #expect(match.result?.presentation.settled == true && match.result?.presentation.rows.map(\.money) == [0, 0])
    }

    @Test func 두_좌석은_시작_뒤에_나가면_판돈을_잃고_상대가_이긴다() async {
        let server = started()
        let (a, b) = InMemoryTurnTransport.pair()
        let (mine, transport) = await session(server, seat: 0, transport: a)
        let (theirs, _) = await session(server, seat: 1, transport: b)
        defer { mine.stop(); theirs.stop() }
        await until { mine.stage == .playing && theirs.stage == .playing }
        await mine.leave()
        await until { mine.result != nil && theirs.result != nil }
        #expect(transport.leaveCount == 1 && mine.result?.reason == .iLeft && theirs.result?.reason == .opponentLeft)
        // 운영 서버(`apple_leave`)처럼 2인 판도 나간 좌석의 `left`를 쓴다.
        #expect(theirs.snapshot?.left == [true, false] && theirs.rivals.first?.left == true)
        mine.money = MatchMoney(state: .settled, stake: man, amount: -man, balanceAfter: nil)
        let rows = mine.result?.presentation.rows
        #expect(rows?.map(\.id) == [1, 0] && rows?.map(\.money) == [man, -man])
        let own = mine.result.map(AppleOnlineResult.table)
        #expect(own?.rows.map(\.id) == [0] && own?.rows.map(\.score) == [nil] && own?.rows.map(\.money) == [-man])
        // 결과에서는 나간 사람의 점수와 순위를 빼고 돈은 그대로 둔다.
        theirs.money = MatchMoney(state: .settled, stake: man, amount: man, balanceAfter: nil)
        let visible = theirs.result.map(AppleOnlineResult.table)
        #expect(visible?.rows.map(\.dropped) == [false, true])
        #expect(visible?.rows.map(\.score) == [0, nil] && visible?.rows.map(\.money) == [man, -man])
    }

    @Test func 세_좌석은_시작_뒤에_나가면_나만_빠지고_남은_사람은_이어_한다() async {
        let server = started(seats: 3)
        let (a, b) = InMemoryTurnTransport.pair()
        let (c, _) = InMemoryTurnTransport.pair()
        let names = ["나", "하늘", "바다"]
        let (mine, _) = await session(server, seat: 0, transport: a, names: names)
        let (other, _) = await session(server, seat: 1, transport: b, names: names)
        let (third, _) = await session(server, seat: 2, transport: c, names: names)
        defer { mine.stop(); other.stop(); third.stop() }
        await until { [mine, other, third].allSatisfy { $0.stage == .playing } }
        var finished = 0
        mine.onFinished = { finished += 1 }
        await mine.leave()
        await until { mine.result != nil && other.rivals.first?.left == true }
        #expect(mine.result?.reason == .iLeft && finished == 1 && other.result == nil && !mine.play(rect(0, 1)))
        #expect(other.rivals.map(\.left) == [true, false] && other.play(rect(0, 1)))
        mine.money = MatchMoney(state: .settled, stake: man, amount: -man, balanceAfter: nil)
        // 순위가 아직 없으므로 내 돈만 보인다.
        let rows = mine.result?.presentation.rows ?? []
        #expect(rows.first { $0.isMe }?.money == -man && rows.filter { !$0.isMe }.allSatisfy { $0.money == nil })
        await third.leave()
        await until { other.result != nil }
        #expect(other.result?.reason == .lastStanding && other.result?.standings.first?.seat == 1)
    }

    @Test func 두_좌석이_같은_때에_지워도_둘_다_받아들인다() async {
        let server = started()
        let (a, b) = InMemoryTurnTransport.pair()
        let (mine, _) = await session(server, seat: 0, transport: a, latency: .milliseconds(30))
        let (theirs, _) = await session(server, seat: 1, transport: b, latency: .milliseconds(30))
        defer { mine.stop(); theirs.stop() }
        await until { mine.stage == .playing && theirs.stage == .playing }
        #expect(mine.play(rect(0, 1)) && theirs.play(rect(0, 1)) && mine.play(rect(2, 3)) && theirs.play(rect(4, 5)))
        await until { mine.pending.isEmpty && theirs.pending.isEmpty && mine.rivals.first?.score == 4 && theirs.rivals.first?.score == 4 }
        let revision = await server.revision, scores = await server.scores, boards = await server.boards
        #expect(revision == 4 && scores == [4, 4])
        #expect(mine.board == boards[0] && theirs.board == boards[1])
        #expect(mine.rivals.first?.score == 4 && theirs.rivals.first?.score == 4)
    }

    @Test func 끝나면_서버_점수와_순위와_돈을_결과에_싣는다() async {
        let server = started()
        let (a, b) = InMemoryTurnTransport.pair()
        let (mine, _) = await session(server, seat: 0, transport: a)
        let (theirs, _) = await session(server, seat: 1, transport: b)
        defer { mine.stop(); theirs.stop() }
        await until { mine.stage == .playing && theirs.stage == .playing }
        _ = mine.play(rect(0, 1)); _ = mine.play(rect(2, 3)); _ = theirs.play(rect(0, 1))
        await until { mine.pending.isEmpty && theirs.pending.isEmpty }
        await server.move(startsAt: Date().addingTimeInterval(-100), endsAt: Date().addingTimeInterval(-2))
        await server.tick()
        await until { mine.result != nil && theirs.result != nil }
        let result = mine.result
        #expect(result?.reason == .timeUp && result?.standings.map(\.seat) == [0, 1] && result?.standings.map(\.rank) == [1, 2])
        #expect(result?.standings.map(\.total) == [4, 2] && result?.presentation.settled == false)
        mine.money = MatchMoney(state: .settled, stake: man, amount: man, balanceAfter: nil)
        #expect(mine.result?.presentation.settled == true && mine.result?.presentation.rows.map(\.money) == [man, -man])
        theirs.money = MatchMoney(state: .pending, stake: man, amount: 0, balanceAfter: nil)
        #expect(theirs.result?.presentation.settled == false)
    }

    @Test func 이모지에는_상태_번호를_싣고_배지는_지워도_남는다() async {
        let server = started()
        let (a, b) = InMemoryTurnTransport.pair()
        let (mine, _) = await session(server, seat: 0, transport: a)
        let (theirs, transport) = await session(server, seat: 1, transport: b)
        defer { mine.stop(); theirs.stop() }
        await until { mine.stage == .playing && theirs.stage == .playing }
        _ = mine.play(rect(0, 1))
        await until { theirs.revision == 1 }
        #expect(theirs.sendReaction("😀"))
        await until { !transport.sentReactions.isEmpty }
        #expect(transport.sentReactions.last?.eventCount == 1)
        await until { mine.reactions?.badges[1] != nil }
        _ = mine.play(rect(2, 3)); _ = theirs.play(rect(4, 5))
        await until { mine.revision == 3 }
        #expect(mine.reactions?.badges[1]?.emoji == "😀")
    }

    @Test func 시각을_동기화하기_전과_복귀를_기다리는_동안에는_서버_시각을_바꾸지_않는다() async {
        let (transport, _) = InMemoryTurnTransport.pair()
        let session = MatchClockSession(transport: transport, localSeat: 0, timing: .init(heartbeat: .seconds(60)))
        defer { session.stop() }
        #expect(session.serverInstant(for: Date()) == nil)
        session.start()
        session.setOnScreen(true)
        let server = started()
        await server.attach(transport, seat: 0)
        await until { session.serverInstant(for: Date()) != nil }
        let target = Date().addingTimeInterval(5)
        let instant = session.serverInstant(for: target)
        #expect(instant.map { abs(($0 - ContinuousClock.now - .seconds(5)) / .seconds(1)) < 0.5 } == true)
        session.setOnScreen(false)
        #expect(session.serverInstant(for: target) == nil)
    }

    @Test func 서버_판으로_고쳐_점수가_바뀔_때만_고친_횟수를_센다() async {
        let server = started(triple)
        let (match, _) = await session(server)
        defer { match.stop() }
        await until { match.stage == .playing }
        // 첫 판을 받은 것은 고친 것이 아니다.
        #expect(match.corrections == 0)
        #expect(match.play(rect(3, 4)))
        await until { match.pending.isEmpty }
        #expect(match.corrections == 0 && match.board.score == 2)
        await server.rejectNext(1)
        #expect(match.play(rect(0, 2)))
        await until { match.pending.isEmpty }
        #expect(match.corrections == 1 && match.board.score == 2)
    }

    @Test func 결과_머리는_끝난_이유이고_판돈을_돌려받은_동점은_그_이유를_쓴다() {
        func result(_ reason: AppleResult.Reason, _ state: MatchMoney.State? = nil) -> AppleResult {
            AppleResult(reason: reason, standings: [], money: state.map { MatchMoney(state: $0, stake: man, amount: 0, balanceAfter: nil) },
                        isOnline: true)
        }
        #expect(AppleScreen.title(result(.timeUp)) == "시간 끝" && AppleScreen.title(result(.noMoves, .settled)) == "모두 막힘")
        #expect(AppleScreen.title(result(.opponentLeft)) == "상대가 나갔다" && AppleScreen.title(result(.lastStanding)) == "상대가 모두 나갔다")
        #expect(AppleScreen.title(result(.iLeft)) == "내가 나갔다")
        #expect(AppleScreen.title(result(.timeUp, .refunded)) == "동점으로 판돈을 돌려받았다")
        #expect(AppleScreen.title(result(.void, .refunded)) == "무효. 모두 판돈을 돌려받았다")
    }

    // MARK: 미션

    @Test func 서버가_받아들인_지우기만_한_번에_지운_수로_센다() async {
        let server = started(triple)
        await server.rejectNext(1)
        let (match, _) = await session(server)
        defer { match.stop() }
        await until { match.stage == .playing }
        #expect(match.play(rect(0, 2)) && match.play(rect(3, 4)))
        await until { match.pending.isEmpty }
        // 거절된 셋은 세지 않고, 서버 판으로 돌아와 다시 나타난 셋을 다시 지워 받아들여지면 센다.
        #expect(match.bestClear == 2 && match.board.cells.prefix(3) == [2, 3, 5])
        #expect(match.play(rect(0, 2)))
        await until { match.pending.isEmpty }
        #expect(match.bestClear == 3)
    }

    @Test func 끝난_판에서_단독_1등이면_어려움까지_이루고_공동_1등은_어려움이_없다() async {
        let server = started(four, seats: 3)
        let names = ["나", "하늘", "바다"]
        let (a, b) = InMemoryTurnTransport.pair()
        let (c, _) = InMemoryTurnTransport.pair()
        let (mine, _) = await session(server, seat: 0, transport: a, names: names)
        let (other, _) = await session(server, seat: 1, transport: b, names: names)
        let (third, _) = await session(server, seat: 2, transport: c, names: names)
        defer { mine.stop(); other.stop(); third.stop() }
        await until { [mine, other, third].allSatisfy { $0.stage == .playing } }
        #expect(mine.play(rect(0, 3)) && other.play(rect(0, 3)) && third.play(rect(4, 5)))
        await until { [mine, other, third].allSatisfy(\.pending.isEmpty) }
        // 끝나기 전에는 아무것도 없다.
        #expect(MissionReport.apple(mine).isEmpty)
        await server.move(startsAt: Date().addingTimeInterval(-100), endsAt: Date().addingTimeInterval(-2))
        await server.tick()
        await until { [mine, other, third].allSatisfy { $0.result != nil } }
        #expect(mine.result?.reason == .timeUp && mine.bestClear == 4 && third.bestClear == 2)
        #expect(MissionReport.apple(mine) == ["apple.easy"] && MissionReport.apple(third).isEmpty)

        let alone = started(four)
        let (x, y) = InMemoryTurnTransport.pair()
        let (winner, _) = await session(alone, seat: 0, transport: x)
        let (loser, _) = await session(alone, seat: 1, transport: y)
        defer { winner.stop(); loser.stop() }
        await until { winner.stage == .playing && loser.stage == .playing }
        #expect(winner.play(rect(0, 3)) && loser.play(rect(4, 5)))
        await until { winner.pending.isEmpty && loser.pending.isEmpty }
        await alone.move(startsAt: Date().addingTimeInterval(-100), endsAt: Date().addingTimeInterval(-2))
        await alone.tick()
        await until { winner.result != nil && loser.result != nil }
        #expect(MissionReport.apple(winner) == ["apple.easy", "apple.hard"] && MissionReport.apple(loser).isEmpty)
    }

    @Test func 무효인_판과_내가_나간_판은_청구하지_않는다() async {
        let early = InMemoryAppleServer(board: four, startsAt: Date().addingTimeInterval(30))
        let (waiting, _) = await session(early)
        defer { waiting.stop() }
        await until { waiting.stage == .countdown }
        await waiting.leave()
        await until { waiting.result != nil }
        #expect(waiting.result?.reason == .void && MissionReport.apple(waiting).isEmpty)

        // 3인 판에서 넷을 지운 뒤 나가면 판은 이어지고 내 것은 청구하지 않는다.
        let server = started(four, seats: 3)
        let (mine, _) = await session(server, names: ["나", "하늘", "바다"])
        defer { mine.stop() }
        await until { mine.stage == .playing }
        #expect(mine.play(rect(0, 3)))
        await until { mine.pending.isEmpty }
        await mine.leave()
        await until { mine.result != nil }
        #expect(mine.result?.reason == .iLeft && mine.bestClear == 4 && MissionReport.apple(mine).isEmpty)

        // 2인 판에서 시작 뒤 나가면 판은 끝나지만 나간 쪽은 청구하지 않고 남은 쪽은 청구한다.
        let pair = started(four)
        let (a, b) = InMemoryTurnTransport.pair()
        let (gone, _) = await session(pair, seat: 0, transport: a)
        let (stayed, _) = await session(pair, seat: 1, transport: b)
        defer { gone.stop(); stayed.stop() }
        await until { gone.stage == .playing && stayed.stage == .playing }
        #expect(gone.play(rect(0, 3)) && stayed.play(rect(0, 3)))
        await until { gone.pending.isEmpty && stayed.pending.isEmpty }
        await gone.leave()
        await until { gone.result != nil && stayed.result != nil }
        #expect(gone.result?.reason == .iLeft && MissionReport.apple(gone).isEmpty)
        #expect(stayed.result?.reason == .opponentLeft && MissionReport.apple(stayed) == ["apple.easy"])
    }
}
