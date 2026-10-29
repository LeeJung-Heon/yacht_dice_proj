import Foundation
import Testing
import GameCore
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
