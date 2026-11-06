import Foundation
import Testing
import GameCore
import YachtBot
@testable import YachtDice

@MainActor
@Suite("온라인 섯다 세션")
struct SeotdaOnlineMatchTests {
    private let man = 10_000
    private let players = [SeotdaSession.Seat(name: "나", avatarStyle: 0, isComputer: false),
                           SeotdaSession.Seat(name: "하늘", avatarStyle: 1, isComputer: false)]

    private func deck(_ prefix: [HwatuCard]) -> [HwatuCard] { prefix + Seotda.deck.filter { !prefix.contains($0) } }

    /// 서버 대역과 그 서버를 보는 내 세션(좌석 0). `attach`가 거짓이면 서버가 바뀌어도 세션에 알리지 않는다.
    private func session(_ server: InMemorySeotdaServer, players: [SeotdaSession.Seat]? = nil, attach: Bool = true)
        async -> (SeotdaOnlineMatch, InMemoryTurnTransport) {
        let (mine, theirs) = InMemoryTurnTransport.pair()
        if attach {
            await server.attach(mine, seat: 0)
            await server.attach(theirs, seat: 1)
        }
        let match = SeotdaOnlineMatch(matchID: UUID(), mySeat: 0, players: players ?? self.players, stake: man, held: 30 * man,
                                      transport: mine, backend: await server.backend(seat: 0), groupSeats: nil,
                                      needsOpening: false, pollInterval: .seconds(30))
        match.start()
        return (match, mine)
    }

    private func until(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func dealt(_ prefix: [HwatuCard] = [.m08Gwang, .m05Yeol]) async -> InMemorySeotdaServer {
        let server = InMemorySeotdaServer(chips: [30 * man, 30 * man], ante: man, house: [false, false])
        await server.deal(dealer: 0, clockwise: true, deck: deck(prefix))
        return server
    }

    @Test("선이 정해진 뒤 내 패만 보이고 상대는 장수만 보이며, 수를 보내면 상태 번호와 모형이 바뀐다")
    func 내_패와_수() async throws {
        let (match, _) = await session(await dealt())
        await until { match.model != nil }
        let model = try #require(match.model)
        #expect(model.myCards == [.m08Gwang] && model.seats[1].cardCount == 1 && model.seats[1].revealed == nil)
        #expect(model.isMyTurn && model.online?.stake == man && model.online?.held == 30 * man)
        await match.perform(.bet(.check))
        #expect(match.revision == 2 && match.lastError == nil && match.model?.isMyTurn == false)
    }

    @Test("낡은 상태 번호로 거절되면 오류 없이 최신 상태를 다시 읽는다")
    func staleRevisionRefetches() async throws {
        let server = await dealt()
        let (match, _) = await session(server, attach: false)
        await until { match.model != nil }
        var s = await server.state!
        s = Seotda.apply(.check, to: s)
        s = Seotda.apply(.check, to: s)
        await server.replace(s, revisionJump: 3)
        await match.perform(.bet(.check))
        #expect(match.lastError == nil && match.revision == 4)
        #expect(match.model?.round == 2)
    }

    @Test("서버 컴퓨터가 이어 둔 수는 상태 번호가 한 칸 올라도 사건이 차례대로 모형에 있다")
    func botChainPlaysAllEvents() async throws {
        // 사람 0·3과 컴퓨터 1·2. 내가 체크하면 컴퓨터 둘이 이어 두고 좌석 3의 차례가 된다.
        let server = InMemorySeotdaServer(chips: [30 * man, 30 * man, 30 * man, 30 * man], ante: man, house: [false, true, true, false])
        await server.deal(dealer: 0, clockwise: true, deck: deck([.m08Gwang, .m05Yeol, .m06Yeol, .m07Yeol]))
        let seats = [players[0], SeotdaSession.Seat(name: "컴퓨터 1", avatarStyle: 1, isComputer: true),
                     SeotdaSession.Seat(name: "컴퓨터 2", avatarStyle: 2, isComputer: true), players[1]]
        let (match, _) = await session(server, players: seats)
        await until { match.model != nil }
        await match.perform(.bet(.check))
        let model = try #require(match.model)
        #expect(match.revision == 2)
        let bets = model.events.compactMap { e -> Int? in if case .bet(let seat, _, _) = e { seat } else { nil } }
        #expect(bets == [0, 1, 2])
        #expect(match.currentSeat == 3 && !model.isMyTurn)
    }

    @Test("내가 일어나면 끝났다고 알리고 결과에 정산한 손익을 보인다")
    func 일어나면_결과() async throws {
        let server = await dealt()
        let (match, _) = await session(server)
        await until { match.model != nil }
        var finished = false
        match.onFinished = { finished = true }
        await server.leave(seat: 0)
        await until { finished }
        // 정산을 받기 전에는 "짐"·"한 판 더"가 아니라 결과를 아직 보이지 않는다.
        #expect(match.isFinished && match.model != nil && match.model?.result == nil)
        match.settledNet = -man
        #expect(match.model?.result == .init(won: false, reward: nil, net: -man))
    }

    @Test("서버가 시간 초과로 끝내면 serverEnd를 들고 끝났다고 알린다")
    func 서버_끝() async throws {
        let (match, transport) = await session(await dealt())
        await until { match.model != nil }
        var finished = false
        match.onFinished = { finished = true }
        var clock = MatchClock()
        clock.phase = .play
        clock.started = true
        clock.end = .init(reason: .timeout, winner: 1)
        transport.emitClock(ClockUpdate(clock: clock, status: "finished", winnerSeat: 1, serverNow: Date(), endReason: .timeout))
        await until { finished }
        #expect(match.serverEnd?.winnerSeat == 1 && match.model?.result == nil)
        match.settledNet = 30 * man
        #expect(match.model?.result == .init(won: true, reward: nil, net: 30 * man))
    }

    @Test("화면이 쓰기를 건너뛰면 그 사이 사건을 최근 쓰기에서 이어 받아 차례대로 재생한다")
    func 놓친_쓰기의_사건을_차례대로_재생한다() async throws {
        let server = await dealt()
        let (match, _) = await session(server, attach: false)
        await until { match.model != nil }
        await server.timeout()
        await server.timeout()
        match.refresh()
        await until { match.revision == 3 }
        let model = try #require(match.model)
        let bets = model.events.compactMap { e -> Int? in if case .bet(let seat, _, _) = e { seat } else { nil } }
        #expect(bets == [0, 1])
        #expect(model.round == 2)
    }

    @Test("이어 붙여 재생한 뒤 같은 상태 번호를 다시 읽어도 사건을 그대로 둔다")
    func 같은_상태_번호를_다시_읽어도_이어_붙인_사건을_그대로_둔다() async throws {
        let server = await dealt()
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

    @Test("나가기는 leave_match로 보낸다")
    func 나가기() async throws {
        let (match, transport) = await session(await dealt())
        await until { match.model != nil }
        await match.perform(.leave)
        #expect(transport.leaveCount == 1)
    }

    @Test("나누기 전이면 모형이 없고, 시계 읽기는 좌석마다 남은 시간을 준다")
    func 나누기_전() async throws {
        let server = InMemorySeotdaServer(chips: [30 * man, 30 * man], ante: man, house: [false, false])
        let (match, _) = await session(server)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(match.model == nil)
        #expect(match.clock.turn(0) == nil && match.clock.away(1) == nil)
    }
}
