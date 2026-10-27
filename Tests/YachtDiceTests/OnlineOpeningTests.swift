import Foundation
import GameCore
import YachtCore
import DiceTrajectory
import Testing
@testable import YachtDice

@Suite("온라인 가위바위보")
@MainActor
struct OnlineOpeningTests {
    private var timing: OpeningTiming {
        OpeningTiming(pick: .milliseconds(80), choose: .milliseconds(80), reveal: .milliseconds(10),
                      tie: .milliseconds(10), timeoutsEnabled: false)
    }
    private func wait(_ predicate: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while !predicate(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(predicate())
    }
    private func players(_ seat: Int) -> [Participant] {
        seat == 0 ? [.human(name: "A"), .remote(playerID: "b", name: "B")]
                  : [.remote(playerID: "a", name: "A"), .human(name: "B")]
    }
    private func omok(_ seat: Int, _ transport: any TurnTransport) -> OnlineMatch<Omok> {
        let match = OnlineMatch(game: Omok.self, mode: .online(matchID: "rps"), participants: players(seat),
                                log: .awaitingOpening(), transport: transport, openingTiming: timing)
        match.startListening(); match.startComputer()
        return match
    }
    private func payload(_ opening: Opening) throws -> TurnPayload {
        .init(log: try MoveLog<Omok>(opening: opening).encoded(), eventCount: 0, hints: [],
              turnSeat: opening.firstSeat, winnerSeat: nil, finished: false)
    }

    @Test func 한_손은_숨기고_중복과_패자의_선택을_거절한다() async throws {
        let (a, b) = InMemoryTurnTransport.pair(seed: 42)
        let hidden = try await a.throwHand(.rock)
        #expect(hidden.thrown == [true, false] && hidden.last == nil && hidden.winner == nil)
        var peer = b.openingStatus.makeAsyncIterator()
        #expect(await peer.next() == hidden)
        #expect(!String(decoding: try JSONEncoder().encode(hidden), as: UTF8.self).contains("hands"))
        await #expect(throws: (any Error).self) { try await a.throwHand(.paper) }
        let revealed = try await b.throwHand(.scissors)
        #expect(revealed.last?.hands == [0, 2] && revealed.winner == 0)
        await #expect(throws: (any Error).self) { try await b.chooseFirst(true) }
        let decided = try await a.chooseFirst(false)
        #expect(decided.firstSeat == 1 && decided.seed == 42)
        await #expect(throws: (any Error).self) { try await a.chooseFirst(true) }
    }

    @Test func 두_오목은_같은_선공으로_열리고_첫_돌은_흑이다() async throws {
        let (ta, tb) = InMemoryTurnTransport.pair(seed: 51)
        let a = omok(0, ta), b = omok(1, tb)
        defer { a.stop(); b.stop() }
        let sa = try #require(a.opening), sb = try #require(b.opening)
        await wait { sa.pickingSeat == 0 && sb.pickingSeat == 1 }
        sa.pick(.rock); sb.pick(.scissors)
        await wait { sa.choosingHere }
        #expect(!sb.choosingHere)
        sb.choose(first: true)
        #expect(a.log.needsOpening && b.log.needsOpening)
        sa.choose(first: false)
        await wait { a.opening == nil && b.opening == nil }
        #expect(a.log.opening == .init(firstSeat: 1, seed: 51) && a.log.opening == b.log.opening)
        #expect(!a.isLocalTurn && b.isLocalTurn)
        #expect(await b.play(.init(x: 4, y: 4)))
        await wait { a.log.moves.count == 1 }
        #expect(a.state == b.state && a.state.stone(forSeat: 1) == 1)
    }

    @Test func 비기면_둘_다_다음_판으로_가고_낸_손은_재접속해도_못_바꾼다() async throws {
        let (ta, tb) = InMemoryTurnTransport.pair()
        let a = omok(0, ta), b = omok(1, tb)
        defer { a.stop(); b.stop() }
        let sa = try #require(a.opening), sb = try #require(b.opening)
        await wait { sa.pickingSeat == 0 && sb.pickingSeat == 1 }
        sa.pick(.paper); sb.pick(.paper)
        await wait { sa.phase == .picking(round: 2) && sb.phase == .picking(round: 2) }
        #expect(sa.revealedHands == nil && sb.revealedHands == nil)
        sa.pick(.rock)
        await wait { sa.thrown == [true, false] && sb.thrown == [true, false] }
        a.stop()
        let restored = OpeningSession(seatNames: ["A", "B"], mode: .online(localSeat: 0, transport: ta), timing: timing)
        defer { restored.stop() }
        restored.start()
        #expect(restored.pickingSeat == nil) // 서버 복원 전에도 입력을 열지 않는다.
        await wait { restored.thrown == [true, false] }
        #expect(restored.pickingSeat == nil && restored.revealedHands == nil)
        restored.pick(.scissors)
        let result = try await tb.throwHand(.scissors)
        #expect(result.last?.hands == [0, 2])
    }

    @Test func 상태와_로그가_중복으로_와도_한_번_저장하고_다른_선공은_막는다() async throws {
        let (ta, tb) = InMemoryTurnTransport.pair(seed: 88)
        let a = omok(0, ta); defer { a.stop() }
        var saves = 0
        a.onLogChanged = { _ in saves += 1 }
        _ = try await ta.throwHand(.rock); _ = try await tb.throwHand(.scissors)
        // 로그가 상태 스트림보다 먼저 들어온 경우도 같은 여는 수다.
        try await tb.publish(payload(.init(firstSeat: 0, seed: 88)))
        await wait { a.log.opening != nil }
        _ = try await ta.chooseFirst(true)
        try await tb.publish(payload(.init(firstSeat: 0, seed: 88)))
        try await Task.sleep(for: .milliseconds(50))
        #expect(saves == 1 && a.lastTransportError == nil)
        try await tb.publish(payload(.init(firstSeat: 1, seed: 99)))
        await wait { a.lastTransportError != nil }
        #expect(a.log.opening == .init(firstSeat: 0, seed: 88) && a.currentSeat == nil)
        #expect(!(await a.play(.init(x: 0, y: 0))))
    }

    @Test func 로그_뒤에_서로_다른_서버_선공이_와도_입력을_막는다() async throws {
        let (ta, tb) = InMemoryTurnTransport.pair(seed: 2)
        let a = omok(0, ta); defer { a.stop() }
        try await tb.publish(payload(.init(firstSeat: 0, seed: 1)))
        await wait { a.opening == nil }
        _ = try await ta.throwHand(.rock); _ = try await tb.throwHand(.scissors)
        _ = try await ta.chooseFirst(true)
        await wait { a.lastTransportError != nil }
        #expect(a.currentSeat == nil && !a.isLocalTurn)
    }

    @Test func 재생_도중_선공_충돌이_오면_수와_오류를_덮지_않는다() async throws {
        let (ta, tb) = InMemoryTurnTransport.pair(seed: 9)
        let a = omok(0, ta); defer { a.stop() }
        var animating = false
        a.onRemoteMove = { _, _ in
            animating = true
            try? await Task.sleep(for: .milliseconds(100))
        }
        var remote = MoveLog<Omok>(opening: .init(firstSeat: 1, seed: 8))
        remote.append(.init(x: 0, y: 0))
        try await tb.publish(.init(log: remote.encoded(), eventCount: 1, hints: [], turnSeat: 0, winnerSeat: nil, finished: false))
        await wait { animating }
        _ = try await ta.throwHand(.rock); _ = try await tb.throwHand(.scissors)
        _ = try await ta.chooseFirst(false)
        await a.waitForIncoming()
        #expect(a.lastTransportError != nil && a.currentSeat == nil && a.log.moves.isEmpty)
    }

    @Test func 요트도_착지_중_선공_충돌을_유지한다() async throws {
        let (ta, tb) = InMemoryTurnTransport.pair(seed: 9)
        let a = GameSession(driver: LocalDriver(), stage: DiceStage(library: try TrajectoryLibrary.bundled()),
                            record: MatchRecord(mode: .online(matchID: "y"), participants: players(0),
                                                log: .awaitingOpening(playerCount: 2)), transport: ta, openingTiming: timing)
        a.startListening(); defer { a.stop() }
        var remote = MatchLog.awaitingOpening(playerCount: 2)
        remote.open(.init(firstSeat: 1, seed: 8)); remote.append(.rolled([1, 2, 3, 4, 5]))
        try await tb.publish(.init(log: remote.encoded(), eventCount: 1, hints: [], turnSeat: 1, winnerSeat: nil, finished: false))
        await wait { a.isBusy }
        _ = try await ta.throwHand(.rock); _ = try await tb.throwHand(.scissors)
        _ = try await ta.chooseFirst(false)
        await a.waitForIncoming()
        #expect(a.lastTransportError != nil && a.currentSeat == nil && a.record.log.events.isEmpty && !a.isBusy)
    }

    @Test func 상대가_없으면_손과_선공_시계가_멈춘다() async throws {
        let (ta, tb) = InMemoryTurnTransport.pair()
        var fast = timing; fast.timeoutsEnabled = true
        let session = OpeningSession(seatNames: ["A", "B"], mode: .online(localSeat: 0, transport: ta), timing: fast)
        defer { session.stop() }
        session.start()
        await wait { session.pickingSeat == 0 }
        try await Task.sleep(for: .milliseconds(110))
        #expect(session.thrown == [false, false] && session.countdown == nil)
        session.opponentPresent = true
        await wait { session.countdown != nil }
        session.opponentPresent = false
        session.pick(.rock); _ = try await tb.throwHand(.scissors)
        await wait { session.choosingHere }
        try await Task.sleep(for: .milliseconds(110))
        #expect(session.choosingHere && session.countdown == nil)
        session.opponentPresent = true
        await wait { if case .decided = session.phase { true } else { false } }
    }

    @Test func 재접속_시계는_남은_시간과_고리의_전체_길이를_유지한다() async throws {
        let (transport, _) = InMemoryTurnTransport.pair()
        var fast = timing; fast.pick = .milliseconds(300); fast.timeoutsEnabled = true
        let session = OpeningSession(seatNames: ["A", "B"], mode: .online(localSeat: 0, transport: transport), timing: fast)
        defer { session.stop() }
        session.opponentPresent = true; session.start()
        await wait { session.countdown != nil }
        try await Task.sleep(for: .milliseconds(80))
        session.opponentPresent = false
        try await Task.sleep(for: .milliseconds(350))
        #expect(session.thrown == [false, false])
        session.opponentPresent = true
        let resumed = try #require(session.countdown)
        #expect(resumed.total == fast.pick && resumed.deadline - .now < .milliseconds(260))
    }

    @Test func 시간초과_제출이_실패해도_즉시_반복_전송하지_않는다() async throws {
        final class Offline: TurnTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var attempts = 0
            var count: Int { lock.withLock { attempts } }
            func publish(_ payload: TurnPayload) async throws {}
            var incoming: AsyncStream<RemoteUpdate> { AsyncStream { $0.finish() } }
            var openingStatus: AsyncStream<OpeningStatus> { AsyncStream { $0.yield(.initial); $0.finish() } }
            func throwHand(_ hand: Hand) async throws -> OpeningStatus {
                lock.withLock { attempts += 1 }
                throw URLError(.networkConnectionLost)
            }
        }
        let transport = Offline()
        var fast = timing; fast.pick = .milliseconds(150); fast.timeoutsEnabled = true
        let session = OpeningSession(seatNames: ["A", "B"], mode: .online(localSeat: 0, transport: transport), timing: fast)
        defer { session.stop() }
        session.opponentPresent = true; session.start()
        await wait { transport.count >= 1 }
        try await Task.sleep(for: .milliseconds(30))
        #expect(transport.count == 1)
        #expect(session.countdown.map { $0.deadline > .now } == true)
    }

    @Test func 두_요트도_같은_첫_사람으로_굴린다() async throws {
        let (ta, tb) = InMemoryTurnTransport.pair(seed: 123)
        func make(_ seat: Int, _ transport: any TurnTransport) throws -> GameSession {
            let session = GameSession(driver: LocalDriver(), stage: DiceStage(library: try TrajectoryLibrary.bundled()),
                                      record: MatchRecord(mode: .online(matchID: "y"), participants: players(seat),
                                                          log: .awaitingOpening(playerCount: 2)),
                                      transport: transport, openingTiming: timing)
            session.reduceMotion = true; session.startListening(); session.resumeTurnOwner()
            return session
        }
        let a = try make(0, ta), b = try make(1, tb)
        defer { a.stop(); b.stop() }
        let sa = try #require(a.opening), sb = try #require(b.opening)
        await wait { sa.pickingSeat == 0 && sb.pickingSeat == 1 }
        sa.pick(.scissors); sb.pick(.rock)
        await wait { sb.choosingHere }; sb.choose(first: true)
        await wait { a.opening == nil && b.opening == nil }
        #expect(a.record.log.opening == b.record.log.opening && a.record.log.firstPlayer == 1)
        #expect(!a.isLocalTurn && b.isLocalTurn)
        await b.send(.roll)
        await a.waitForIncoming()
        #expect(a.visibleState == b.visibleState && a.record.log.events.count == 1)
    }
}
