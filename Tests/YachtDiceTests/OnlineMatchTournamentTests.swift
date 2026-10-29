import Foundation
import Testing
import GameCore
import GameBots
@testable import YachtDice

/// 토너먼트 대진 판: 사람 기기가 컴퓨터 수를 서버에 올리는 컴퓨터 좌석 판과, 쓰기 없이 보는 관전 판.
@Suite("OnlineMatch - 토너먼트 대진 판", .serialized) @MainActor
struct OnlineMatchTournamentTests {
    private static let firstEmpty: @Sendable (Omok.State) -> Omok.Move = { state in
        let index = state.cells.firstIndex(of: 0)!
        return Omok.Move(x: index % Omok.size, y: index / Omok.size)
    }

    private func wait(_ timeout: Duration = .seconds(2), _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    private func botMatch(_ transport: InMemoryTurnTransport, log: MoveLog<Omok>) -> OnlineMatch<Omok> {
        OnlineMatch(game: Omok.self, mode: .online(matchID: "semi"), participants: [.human(name: "나"), .bot(.normal)], log: log,
                    transport: transport, computer: .init(seat: 1, thinking: 0...0, choose: Self.firstEmpty))
    }

    private func spectator(_ transport: InMemoryTurnTransport, log: MoveLog<Omok>) -> OnlineMatch<Omok> {
        OnlineMatch(game: Omok.self, mode: .online(matchID: "final"),
                    participants: [.remote(playerID: "a", name: "A"), .remote(playerID: "b", name: "B")], log: log,
                    transport: transport, spectating: true)
    }

    @Test func 컴퓨터_좌석_판은_컴퓨터_수를_서버에_올린다() async throws {
        let (mine, server) = InMemoryTurnTransport.pair()
        let match = botMatch(mine, log: MoveLog<Omok>(opening: .init(firstSeat: 1, seed: 1)))
        match.startListening(); match.startComputer()
        defer { match.stop() }
        var updates = server.incoming.makeAsyncIterator()
        let update = try #require(await updates.next())
        #expect(update.eventCount == 1)
        #expect(try MoveLog<Omok>.decoded(from: update.log).moves == [Omok.Move(x: 0, y: 0)])
        await wait { match.currentSeat == 0 }
        #expect(match.isLocalTurn && mine.sent.count == 1 && mine.lastPayload?.turnSeat == 0)
        // 사람이 두면 사람 수와 컴퓨터의 응수가 차례로 올라간다.
        #expect(await match.play(Omok.Move(x: 9, y: 9)))
        await wait { mine.sent.count == 3 }
        #expect(mine.sent.map(\.eventCount) == [1, 2, 3] && match.currentSeat == 0)
    }

    @Test func 컴퓨터_좌석_판의_상대는_늘_자리에_있다() async throws {
        let (mine, _) = InMemoryTurnTransport.pair()
        let match = botMatch(mine, log: MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1)))
        #expect(match.opponentPresent)
        match.startListening()
        defer { match.stop() }
        mine.emitPresence([])
        try await Task.sleep(for: .milliseconds(100))
        #expect(match.opponentPresent && match.reactions == nil)
    }

    @Test func 관전_판은_입력과_전송_없이_원격_수를_재생한다() async throws {
        let (player, watcher) = InMemoryTurnTransport.pair()
        let match = spectator(watcher, log: MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1)))
        match.startListening(); match.startComputer(); match.setOnScreen(true)
        defer { match.stop() }
        #expect(match.isSpectating && match.opening == nil && match.localSeat == nil && !match.isLocalTurn)
        #expect(await match.play(Omok.Move(x: 9, y: 9)) == false)
        #expect(match.sendReaction("👏") == false)
        match.publishLive(Omok.Move(x: 3, y: 3))
        var log = MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1))
        _ = log.append(Omok.Move(x: 4, y: 4))
        try await player.publish(TurnPayload(log: try log.encoded(), eventCount: 1, hints: [], turnSeat: 1, winnerSeat: nil, finished: false))
        await match.waitForIncoming()
        #expect(match.log.moves == [Omok.Move(x: 4, y: 4)] && match.currentSeat == 1 && !match.isLocalTurn)
        try await Task.sleep(for: .milliseconds(150))
        #expect(watcher.sent.isEmpty && watcher.sentLive.isEmpty && watcher.sentReactions.isEmpty)
        #expect(watcher.reportedPresence.isEmpty && watcher.tickCount == 0)
    }

    @Test func 관전_판은_서버_가위바위보_결정으로_연다() async throws {
        let (player, watcher) = InMemoryTurnTransport.pair(seed: 7)
        let match = spectator(watcher, log: .awaitingOpening())
        match.startListening(); match.startComputer()
        defer { match.stop() }
        #expect(match.opening == nil && match.log.needsOpening)
        // 두 대국자가 낸 손을 심판이 받는다. 관전자는 결정만 받는다.
        _ = try await player.throwHand(.rock)
        _ = try await watcher.throwHand(.scissors)
        _ = try await player.chooseFirst(false)
        await wait { match.log.opening != nil }
        #expect(match.log.opening == Opening(firstSeat: 1, seed: 7) && match.currentSeat == 1)
    }

    // MARK: 대신 둔 뒤와 재생 뒤의 컴퓨터 차례

    /// 내 차례 마감이 1.95초 전에 지난 서버 시계. 2초 뒤에 앱이 대신 둔다.
    private func expired(_ transport: InMemoryTurnTransport) throws {
        var clock = try JSONDecoder().decode(MatchClock.self, from: MatchClockFixture.json)
        clock.actors = [0]; clock.deadline = Date().addingTimeInterval(-1.95); clock.seen = [Date(), Date()]
        transport.emitClock(.init(clock: clock, status: "playing", winnerSeat: nil, serverNow: Date(), eventCount: 0, revision: Date()))
    }

    /// 사람이 30초를 넘겨 앱이 대신 두면 다음은 컴퓨터 차례다. 컴퓨터가 이어 두어 판이 멈추지 않아야 한다.
    private func substitutedThenComputer<G: Game>(_ game: G.Type, log: MoveLog<G>,
                                                 choose: @escaping @Sendable (G.State) -> G.Move) async throws {
        let (mine, _) = InMemoryTurnTransport.pair()
        let match = OnlineMatch(game: G.self, mode: .online(matchID: "semi"), participants: [.human(name: "나"), .bot(.normal)], log: log,
                                transport: mine, computer: .init(seat: 1, thinking: 0...0, choose: choose),
                                substitute: choose, clockTiming: .init(heartbeat: .milliseconds(30)))
        match.startListening(); match.setOnScreen(true); match.startComputer()
        defer { match.stop() }
        #expect(match.isLocalTurn)
        try expired(mine)
        await wait(.seconds(4)) { mine.sent.count >= 2 }
        #expect(Array(mine.sent.map(\.eventCount).prefix(2)) == [1, 2], "\(G.id): 대신 둔 뒤 컴퓨터가 두지 않았다")
    }

    nonisolated private static func archeryMove(_ state: Archery.State) -> Archery.Move {
        var random = SplitMix(seed: UInt64(state.turnIndex) + 11)
        return ArcheryBot.move(for: state, level: .easy, using: &random)
    }

    nonisolated private static func alkkagiMove(_ state: Alkkagi.State) -> Alkkagi.Move {
        var random = SplitMix(seed: 5)
        return AlkkagiBot.move(for: state, level: .easy, using: &random)
    }

    @Test func 대신_둔_뒤_컴퓨터가_둔다_오목() async throws {
        try await substitutedThenComputer(Omok.self, log: MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1)), choose: Self.firstEmpty)
    }

    @Test func 대신_둔_뒤_컴퓨터가_둔다_활쏘기() async throws {
        try await substitutedThenComputer(Archery.self, log: MoveLog<Archery>(opening: .init(firstSeat: 0, seed: 7)),
                                          choose: { Self.archeryMove($0) })
    }

    @Test func 대신_둔_뒤_컴퓨터가_둔다_알까기() async throws {
        try await substitutedThenComputer(Alkkagi.self, log: MoveLog<Alkkagi>(opening: .init(firstSeat: 0, seed: 3)),
                                          choose: { Self.alkkagiMove($0) })
    }

    /// 활쏘기는 한 라운드 여섯 발 뒤 다음 라운드를 뒷사람이 먼저 쏘므로, 컴퓨터의 여섯째 발 뒤에도 컴퓨터 차례다.
    /// 그 여섯째 발이 원격 재생으로 들어와도(앱을 다시 연 뒤 서버 행을 따라잡을 때처럼) 컴퓨터가 이어 쏴야 한다.
    @Test func 재생_끝에_컴퓨터_차례면_컴퓨터가_둔다() async throws {
        var log = MoveLog<Archery>(opening: .init(firstSeat: 0, seed: 7))
        for _ in 0..<5 { let shot = Self.archeryMove(log.state); _ = log.append(shot) }
        #expect(log.moves.count == 5)
        #expect(Archery.currentSeat(log.state) == 1)
        var server = log
        _ = server.append(Self.archeryMove(server.state))
        #expect(server.moves.count == 6)
        #expect(Archery.currentSeat(server.state) == 1 && server.state.round == 2)
        let (mine, other) = InMemoryTurnTransport.pair()
        let match = OnlineMatch(game: Archery.self, mode: .online(matchID: "semi"), participants: [.human(name: "나"), .bot(.normal)],
                                log: log, transport: mine,
                                computer: .init(seat: 1, thinking: 0...0, choose: { Self.archeryMove($0) }))
        match.startListening()
        defer { match.stop() }
        try await other.publish(TurnPayload(log: try server.encoded(), eventCount: 6, hints: [], turnSeat: 1, winnerSeat: nil, finished: false))
        await wait(.seconds(4)) { match.log.moves.count == 7 }
        #expect(mine.sent.last?.eventCount == 7 && match.currentSeat == 0, "재생 끝의 컴퓨터 차례에 컴퓨터가 쏘지 않았다")
    }

    @Test func 대진_판에서_나가면_서버에_알린다() async throws {
        let transport = LeaveRecorder()
        let match = OnlineMatch(game: Omok.self, mode: .online(matchID: "semi"), participants: [.human(name: "나"), .remote(playerID: "b", name: "B")],
                                log: MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1)), transport: transport)
        await match.leave()
        #expect(transport.leaves == 1)
    }
}

private final class LeaveRecorder: TurnTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var leaves: Int { lock.withLock { count } }
    func publish(_ payload: TurnPayload) async throws {}
    func leaveMatch() async throws { lock.withLock { count += 1 } }
    var incoming: AsyncStream<RemoteUpdate> { AsyncStream { $0.finish() } }
}
