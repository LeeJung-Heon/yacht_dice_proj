import Foundation
import Testing
import GameCore
@testable import YachtDice

@MainActor
@Suite("온라인 뱀주사위 세션")
struct SnakesOnlineMatchTests {
    private let man = 10_000
    private let pair = [SnakesSession.Seat(name: "나", isComputer: false), SnakesSession.Seat(name: "하늘", isComputer: false)]

    /// 처음 굴림들이 더블이 아닌 씨앗.
    private func plainSeed(rolls: Int) -> UInt64 {
        var seed: UInt64 = 1
        while true {
            var r = seed
            if (0..<rolls).allSatisfy({ _ in !Snakes.dice(&r).isDouble }) { return seed }
            seed += 1
        }
    }

    private func server(players: Int = 2, bots: [Bool]? = nil, autoplay: Set<Int> = [], rolls: Int = 12, begun: Bool = true) async -> InMemorySnakesServer {
        let server = InMemorySnakesServer(map: .gym, players: players, bots: bots, seed: plainSeed(rolls: rolls), autoplay: autoplay)
        if begun { await server.begin(first: 0, clockwise: true) }
        return server
    }

    /// 서버 대역과 그 서버를 보는 내 세션(좌석 0). `attach`가 거짓이면 서버가 바뀌어도 세션에 알리지 않는다.
    private func session(_ server: InMemorySnakesServer, players: [SnakesSession.Seat]? = nil, attach: Bool = true, needsOpening: Bool = false)
        async -> (SnakesOnlineMatch, InMemoryTurnTransport) {
        let (mine, theirs) = InMemoryTurnTransport.pair()
        if attach {
            await server.attach(mine, seat: 0)
            await server.attach(theirs, seat: 1)
        }
        let match = SnakesOnlineMatch(matchID: UUID(), mySeat: 0, players: players ?? pair, stake: man, transport: mine,
                                      backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: needsOpening,
                                      pollInterval: .seconds(30))
        match.start()
        return (match, mine)
    }

    private func until(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func 선이_정해지기_전에는_모형이_없고_가위바위보가_있다() async {
        let (match, _) = await session(await server(begun: false), needsOpening: true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(match.model == nil && match.opening != nil && match.clock.turn(0) == nil)
    }

    @Test func 굴리면_상태_번호와_칸이_바뀐다() async throws {
        let (match, _) = await session(await server())
        await until { match.model != nil }
        #expect(match.model?.showsIntro == true && match.model?.canRoll == false)
        await match.perform(.dismissIntro)
        #expect(match.model?.canRoll == true && match.model?.online?.stake == man)
        await match.perform(.roll)
        let model = try #require(match.model)
        #expect(match.revision == 2 && match.lastError == nil && model.seats[0].cell != 1 && match.currentSeat == 1 && !model.canRoll)
    }

    @Test func staleRevisionRefetches() async throws {
        let server = await server()
        let (match, _) = await session(server, attach: false)
        await until { match.model != nil }
        await match.perform(.dismissIntro)
        var s = try #require(await server.state)
        s = Snakes.roll(Snakes.roll(s))
        await server.replace(s, revisionJump: 3)
        await match.perform(.roll)
        #expect(match.lastError == nil && match.revision == 4 && match.model?.seats.map(\.cell) == s.positions)
    }

    @Test func botChainPlaysAllEvents() async throws {
        // 사람 0·3과 컴퓨터 1·2. 내가 굴리면 컴퓨터 둘이 이어 굴리고 좌석 3의 차례가 된다.
        let server = await server(players: 4, bots: [false, true, true, false], autoplay: [1, 2])
        let seats = [pair[0], SnakesSession.Seat(name: "컴퓨터 1", isComputer: true), SnakesSession.Seat(name: "컴퓨터 2", isComputer: true), pair[1]]
        let (match, _) = await session(server, players: seats)
        await until { match.model != nil }
        await match.perform(.dismissIntro)
        await match.perform(.roll)
        let model = try #require(match.model)
        let rolled = model.events.compactMap { e -> Int? in if case .rolled(let seat, _) = e { seat } else { nil } }
        #expect(match.revision == 2 && rolled == [0, 1, 2] && match.currentSeat == 3 && !model.canRoll)
    }

    @Test func 놓친_쓰기의_사건을_차례대로_재생한다() async throws {
        let server = await server()
        let (match, _) = await session(server, attach: false)
        await until { match.model != nil }
        await server.timeout()
        await server.timeout()
        match.refresh()
        await until { match.revision == 3 }
        let rolled = try #require(match.model).events.compactMap { e -> Int? in if case .rolled(let seat, _) = e { seat } else { nil } }
        #expect(rolled == [0, 1])
    }

    @Test func 같은_상태_번호를_다시_읽어도_이어_붙인_사건을_그대로_둔다() async throws {
        let server = await server()
        let (match, _) = await session(server, attach: false)
        await until { match.model != nil }
        await server.timeout()
        await server.timeout()
        match.refresh()
        await until { match.revision == 3 }
        let stitched = try #require(match.model).events
        match.refresh()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(match.revision == 3 && match.model?.events == stitched)
    }

    @Test func 사람_셋_판에서_내가_빠진_뒤에는_남이_굴려도_결과_판이_그대로다() async throws {
        let server = await server(players: 4, bots: [false, false, false, true], autoplay: [3])
        let seats = [pair[0], pair[1], SnakesSession.Seat(name: "바다", isComputer: false), SnakesSession.Seat(name: "컴퓨터", isComputer: true)]
        let (match, _) = await session(server, players: seats)
        await until { match.model != nil }
        await match.perform(.leave)
        await until { match.isFinished }
        match.settledNet = -man
        let frozen = try #require(match.model)
        #expect(frozen.seats[0].left && frozen.result?.net == -man)
        await server.timeout()
        await server.timeout()
        match.refresh()
        try? await Task.sleep(for: .milliseconds(150))
        let after = try #require(match.model)
        #expect(after.seats.map(\.cell) == frozen.seats.map(\.cell) && after.events == frozen.events && after.result == frozen.result)
    }

    @Test func 컴퓨터가_선이라_판을_연_쓰기에서_굴렸어도_시작_팝업이_뜬다() async throws {
        let server = InMemorySnakesServer(map: .ice, players: 4, bots: [false, true, true, false], seed: plainSeed(rolls: 12), autoplay: [1, 2])
        await server.begin(first: 1, clockwise: true)
        let seats = [pair[0], SnakesSession.Seat(name: "컴퓨터 1", isComputer: true), SnakesSession.Seat(name: "컴퓨터 2", isComputer: true), pair[1]]
        let (match, _) = await session(server, players: seats)
        await until { match.model != nil }
        let model = try #require(match.model)
        #expect((match.view?.rolls ?? 0) > 0 && match.revision == 1 && model.showsIntro && !match.introSeen)
    }

    @Test func 여덟_쓰기보다_많이_놓치면_최신_칸에_놓는다() async throws {
        let server = await server()
        let (match, _) = await session(server, attach: false)
        await until { match.model != nil }
        for _ in 0..<9 { await server.timeout() }
        match.refresh()
        await until { match.revision == 10 }
        let s = try #require(await server.state)
        let model = try #require(match.model)
        #expect(model.seats.map(\.cell) == s.positions && model.events == s.events)
    }

    @Test func 시작_팝업은_남이_굴려도_닫을_때까지_남는다() async throws {
        let server = await server()
        let (match, _) = await session(server)
        await until { match.model != nil }
        #expect(match.model?.showsIntro == true)
        await server.timeout()
        await until { match.revision == 2 }
        #expect(match.model?.showsIntro == true)
        await match.perform(.dismissIntro)
        #expect(match.model?.showsIntro == false)
    }

    @Test func 다시_연_판에는_시작_팝업이_없다() async throws {
        let server = await server()
        await server.timeout()
        let (match, _) = await session(server)
        await until { match.model != nil }
        #expect(match.model?.showsIntro == false && match.introSeen)
    }

    @Test func 정산을_받기_전에는_결과가_없다() async throws {
        let server = await server()
        let (match, _) = await session(server)
        await until { match.model != nil }
        var finished = false
        match.onFinished = { finished = true }
        await server.leave(seat: 1)
        await until { finished }
        #expect(match.isFinished && match.model != nil && match.model?.result == nil)
        match.settledNet = man
        #expect(match.model?.result?.won == true && match.model?.result?.net == man && match.model?.result?.ranking.first?.seat == 0)
    }

    @Test func 나가면_판_화면에_남아_잃은_판돈을_결과로_본다() async throws {
        let (match, transport) = await session(await server())
        await until { match.model != nil }
        await match.perform(.leave)
        await until { match.isFinished }
        #expect(transport.leaveCount == 1 && match.model != nil && match.model?.seats[0].left == true && match.model?.canRoll == false)
        match.settledNet = -man
        #expect(match.model?.result?.net == -man && match.model?.result?.won == false)
    }

    @Test func 서버가_시간_초과로_끝내면_serverEnd를_들고_끝났다고_알린다() async throws {
        let (match, transport) = await session(await server())
        await until { match.model != nil }
        var finished = false
        match.onFinished = { finished = true }
        var clock = MatchClock()
        clock.phase = .play
        clock.started = true
        clock.end = .init(reason: .timeout, winner: 1)
        transport.emitClock(ClockUpdate(clock: clock, status: "finished", winnerSeat: 1, serverNow: Date(), endReason: .timeout))
        await until { finished }
        #expect(match.serverEnd?.winnerSeat == 1 && match.model?.result == nil && match.model?.canRoll == false)
        match.settledNet = -man
        #expect(match.model?.result?.won == false)
    }

    /// 2좌석 판을 서버가 끝냈다(시간 초과·계정 삭제)는 시계 방송.
    private func serverEnded(winner: Int) -> ClockUpdate {
        var clock = MatchClock()
        clock.phase = .play
        clock.started = true
        clock.end = .init(reason: .timeout, winner: winner)
        return ClockUpdate(clock: clock, status: "finished", winnerSeat: winner, serverNow: Date(), endReason: .timeout)
    }

    @Test("서버가 끝낸 판에 엔진의 이긴 사람이 없으면 서버의 이긴 사람이 1등이다(계정 삭제)")
    func 서버가_끝낸_판은_서버의_승자가_1등이다() async throws {
        let (match, transport) = await session(await server())
        await until { match.model != nil }
        transport.emitClock(serverEnded(winner: 1))
        await until { match.isFinished }
        match.settledNet = -man
        #expect(match.model?.result?.ranking.first == .init(seat: 1, rank: 1, cell: 1))
        #expect(match.model?.result?.ranking.last?.seat == 0 && match.model?.result?.ranking.last?.rank == 2)
    }

    @Test("시계가 끝을 먼저 알리면 마지막 view를 다시 읽는다(행 방송을 놓쳐도)")
    func 시계가_끝을_알리면_view를_다시_읽는다() async throws {
        let server = await server()
        let (match, transport) = await session(server, attach: false)
        await until { match.model != nil }
        await server.leave(seat: 1)
        transport.emitClock(serverEnded(winner: 0))
        await until { match.view?.left == [1] }
        #expect(match.view?.left == [1])
    }

    @Test("끝났지만 정산을 기다리는 동안 모형은 끝남을 싣는다(뒤로 단추가 판돈 확인 없이 대기실로 간다)")
    func 정산_전에도_모형은_끝남을_싣는다() async throws {
        let (match, _) = await session(await server())
        await until { match.model != nil }
        #expect(match.model?.online?.isFinished == false)
        await match.perform(.leave)
        await until { match.isFinished }
        #expect(match.model?.result == nil && match.model?.online?.isFinished == true)
    }

    @Test func 나가기는_leave_match로_보낸다() async throws {
        let (match, transport) = await session(await server())
        await until { match.model != nil }
        await match.perform(.leave)
        #expect(transport.leaveCount == 1)
    }
}
