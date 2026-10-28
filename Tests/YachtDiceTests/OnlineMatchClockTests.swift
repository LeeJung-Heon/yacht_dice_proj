import Foundation
import Testing
import GameCore
import YachtCore
import DiceTrajectory
@testable import YachtDice

@Suite("온라인 경기 시계")
@MainActor
struct OnlineMatchClockTests {
    private var participants: [Participant] { [.human(name: "A"), .remote(playerID: "b", name: "B")] }
    private func wait(_ predicate: () -> Bool) async {
        let until = ContinuousClock.now + .seconds(4)
        while !predicate(), ContinuousClock.now < until { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(predicate())
    }
    private func clock(_ actor: Int = 0, after: Double = -1.95) throws -> MatchClock {
        var clock = try JSONDecoder().decode(MatchClock.self, from: MatchClockFixture.json)
        clock.actors = [actor]; clock.deadline = Date().addingTimeInterval(after)
        clock.seen = [Date(), Date()]
        return clock
    }
    private func emit(_ c: MatchClock, to transport: InMemoryTurnTransport, count: Int = 0) {
        transport.emitClock(.init(clock: c, status: c.end == nil ? "playing" : c.end?.reason == .void ? "abandoned" : "finished",
                                 winnerSeat: c.end?.winner, serverNow: Date(), eventCount: count, revision: Date()))
    }
    private func omok(_ t: InMemoryTurnTransport, first: Int = 0) -> OnlineMatch<Omok> {
        let m = OnlineMatch(game: Omok.self, mode: .online(matchID: "clock"), participants: participants,
                            log: .init(opening: .init(firstSeat: first, seed: 1)), transport: t,
                            substitute: { _ in .init(x: 7, y: 7) }, clockTiming: .init(heartbeat: .milliseconds(30)))
        m.startListening(); m.setOnScreen(true)
        return m
    }

    @Test func 앱이_끝냈다는_행이_왔는데_이_기기_판이_아직이면_끝나지_않은_채로_한_번_알린다() async throws {
        let (t, _) = InMemoryTurnTransport.pair()
        let m = OnlineMatch(game: Omok.self, mode: .online(matchID: "clock"), participants: participants,
                            log: .init(opening: .init(firstSeat: 0, seed: 1)), transport: t,
                            substitute: { _ in .init(x: 7, y: 7) },
                            clockTiming: .init(heartbeat: .milliseconds(30), rowFinishedGrace: .milliseconds(20)))
        m.startListening(); m.setOnScreen(true); defer { m.stop() }
        var finished = 0
        m.onFinished = { finished += 1 }
        let c = try clock(after: 20)
        t.emitClock(.init(clock: c, status: "finished", winnerSeat: 0, serverNow: Date(), eventCount: 0, revision: Date()))
        await wait { finished == 1 }
        #expect(m.outcome == nil && m.serverEnd == nil)
        t.emitClock(.init(clock: c, status: "finished", winnerSeat: 0, serverNow: Date(), eventCount: 0, revision: Date()))
        try await Task.sleep(for: .milliseconds(100))
        #expect(finished == 1)
    }

    @Test func 내_마감_2초_뒤_한_수만_대신_둔다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t); defer { m.stop() }
        let c = try clock(); emit(c, to: t)
        await wait { m.log.moves.count == 1 }
        emit(c, to: t)
        try await Task.sleep(for: .milliseconds(100))
        #expect(m.log.moves == [.init(x: 7, y: 7)] && t.sent.count == 1)
    }

    @Test(arguments: [false, true])
    func 자동_수_연출_중_나가면_복귀_확인_뒤_같은_차례를_다시_둔다(returnsDuringAnimation: Bool) async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t); defer { m.stop() }
        var release: CheckedContinuation<Void, Never>?
        var animations = 0
        m.onRemoteMove = { _, _ in
            animations += 1
            if animations == 1 { await withCheckedContinuation { release = $0 } }
        }
        emit(try clock(), to: t)
        await wait { release != nil }
        m.setOnScreen(false)
        if returnsDuringAnimation { m.setOnScreen(true) }
        release?.resume(); release = nil
        await wait { !m.isReplaying }
        #expect(m.log.moves.isEmpty && t.sent.isEmpty)
        if !returnsDuringAnimation { m.setOnScreen(true) }
        try await Task.sleep(for: .milliseconds(80))
        #expect(animations == 1 && m.log.moves.isEmpty)
        emit(try clock(), to: t)
        await wait { m.log.moves.count == 1 }
        emit(try clock(), to: t)
        try await Task.sleep(for: .milliseconds(80))
        #expect(animations == 2 && t.sent.count == 1)
    }

    @Test func 요트_자동_굴림_뒤_나가도_복귀하면_남은_차례를_기록한다() async throws {
        let (t, _) = InMemoryTurnTransport.pair()
        var log = MatchLog.awaitingOpening(playerCount: 2); log.open(.init(firstSeat: 0, seed: 1))
        let m = GameSession(driver: LocalDriver(), stage: DiceStage(library: try TrajectoryLibrary.bundled()),
                            record: .init(mode: .online(matchID: "yacht-resume"), participants: participants, log: log), transport: t)
        m.reduceMotion = true; m.startListening(); m.setOnScreen(true); defer { m.stop() }
        m.onCollisionCues = { _ in m.setOnScreen(false); m.onCollisionCues = nil }
        var c = try clock(); c.limitMs = 60000
        emit(c, to: t)
        await wait { !m.record.log.events.isEmpty && !m.isBusy }
        #expect(m.visibleState.currentPlayer == 0 && m.visibleState.scorecards[0].openCategories.count == 12)
        let count = m.record.log.events.count
        m.setOnScreen(true)
        try await Task.sleep(for: .milliseconds(80))
        #expect(m.record.log.events.count == count)
        c = try clock(); c.limitMs = 60000
        emit(c, to: t, count: count)
        await wait { m.visibleState.currentPlayer == 1 }
        #expect(m.visibleState.scorecards[0].openCategories.count == 11)
        let completed = m.record.log.events.count
        emit(c, to: t, count: completed)
        try await Task.sleep(for: .milliseconds(80))
        #expect(m.record.log.events.count == completed)
    }

    @Test func 서버가_넘김을_센_직후에도_원래_마감에_대신_둔다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t); defer { m.stop() }
        var c = try clock(after: 28.05); c.turnMissed = true; c.misses = [1, 0]
        emit(c, to: t)
        await wait { m.log.moves.count == 1 }
        #expect(t.sent.count == 1)
    }

    @Test func 상대_마감에는_대신_두지_않고_서버에_판정을_청한다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t, first: 1); defer { m.stop() }
        emit(try clock(1), to: t)
        await wait { t.tickCount == 1 }
        #expect(m.log.moves.isEmpty && t.sent.isEmpty)
    }

    @Test func 화면에서_나가면_접속_갱신과_대신_두기를_멈춘다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t); defer { m.stop() }
        emit(try clock(after: 1), to: t)
        await wait { t.reportedPresence.count >= 3 }
        m.setOnScreen(false)
        await wait { t.reportedPresence.last == false }
        let count = t.reportedPresence.count
        emit(try clock(), to: t)
        try await Task.sleep(for: .milliseconds(150))
        #expect(t.reportedPresence.count == count && m.log.moves.isEmpty)
    }

    @Test func 서버_종료는_한번_알리고_입력과_보류_전송을_막는다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t); defer { m.stop() }
        var finished = 0; m.onFinished = { finished += 1 }
        var c = try clock(); c.end = .init(reason: .timeout, winner: 1)
        emit(c, to: t); await wait { m.serverEnd != nil }
        emit(c, to: t)
        #expect(m.serverEnd == .init(reason: .timeout, winnerSeat: 1))
        #expect(!(await m.play(.init(x: 1, y: 1))))
        try await Task.sleep(for: .milliseconds(100))
        #expect(finished == 1 && m.log.moves.isEmpty && t.sendsClosed)
    }

    @Test func 첫_수_전_무효는_가위바위보를_닫고_승자를_두지_않는다() async throws {
        let (t, _) = InMemoryTurnTransport.pair()
        let m = OnlineMatch(game: Omok.self, mode: .online(matchID: "void"), participants: participants,
                            log: .awaitingOpening(), transport: t)
        m.startListening(); defer { m.stop() }
        var c = try clock(); c.phase = .opening; c.started = false; c.end = .init(reason: .void, winner: nil)
        emit(c, to: t); await wait { m.serverEnd != nil }
        #expect(m.serverEnd?.winnerSeat == nil && m.opening == nil && m.currentSeat == nil)
    }

    @Test func 원격_연출_도중_서버가_끝내면_늦은_수를_버린다() async throws {
        let (t, peer) = InMemoryTurnTransport.pair(); let m = omok(t, first: 1); defer { m.stop() }
        var animating = false
        m.onRemoteMove = { _, _ in animating = true; try? await Task.sleep(for: .milliseconds(100)) }
        var log = m.log; log.append(.init(x: 1, y: 1))
        try await peer.publish(.init(log: log.encoded(), eventCount: 1, hints: [], turnSeat: 0, winnerSeat: nil, finished: false))
        await wait { animating }
        var c = try clock(1); c.end = .init(reason: .away, winner: 0)
        emit(c, to: t); await wait { m.serverEnd != nil }
        try await Task.sleep(for: .milliseconds(150))
        #expect(m.log.moves.isEmpty && m.serverEnd?.reason == .away)
    }

    @Test func 요트도_굴리지_않았으면_굴려_기록하고_서버_종료를_받는다() async throws {
        let (t, _) = InMemoryTurnTransport.pair()
        var log = MatchLog.awaitingOpening(playerCount: 2); log.open(.init(firstSeat: 0, seed: 1))
        let m = GameSession(driver: LocalDriver(), stage: DiceStage(library: try TrajectoryLibrary.bundled()),
                            record: .init(mode: .online(matchID: "yacht-clock"), participants: participants, log: log), transport: t)
        m.reduceMotion = true; m.startListening(); m.setOnScreen(true); defer { m.stop() }
        var c = try clock(); c.limitMs = 60000
        emit(c, to: t)
        await wait { m.visibleState.currentPlayer == 1 }
        #expect(m.record.log.events.contains { if case .rolled = $0 { true } else { false } })
        #expect(m.visibleState.scorecards[0].openCategories.count == 11)
        c.end = .init(reason: .timeout, winner: 0); emit(c, to: t, count: m.record.log.events.count)
        await wait { m.serverEnd != nil }
        let before = m.record.log
        await m.send(.roll)
        #expect(m.record.log == before && m.serverEnd?.winnerSeat == 0)
    }
    @Test func 컵퐁이_연속_차례여도_옛_시계로_두_번_던지지_않는다() async throws {
        let (t, _) = InMemoryTurnTransport.pair()
        let shot = CupPongMatchTests.winningShots[0]
        let m = OnlineMatch(game: CupPong.self, mode: .online(matchID: "cup-clock"), participants: participants,
                            log: .init(opening: .init(firstSeat: 0, seed: 1)), transport: t, substitute: { _ in shot })
        m.startListening(); m.setOnScreen(true); defer { m.stop() }
        let c = try clock(); emit(c, to: t)
        await wait { m.log.moves.count == 1 }
        #expect(m.currentSeat == 0)
        emit(c, to: t)
        try await Task.sleep(for: .milliseconds(150))
        #expect(m.log.moves.count == 1)
        emit(try clock(), to: t, count: 1)
        await wait { m.log.moves.count == 2 }
        #expect(t.sent.count == 2)
    }

    @Test func 나간_차례의_몫만_고리로_보이고_소진_뒤_판정을_청한다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t, first: 1); defer { m.stop() }
        var c = try clock(1); c.deadline = nil; c.leftMs = 10000
        c.present = [true, false]; c.awayUsedMs = [0, 240000]; c.awaySince = [nil, Date().addingTimeInterval(-1)]
        emit(c, to: t); await wait { m.awayCountdown(for: 1) != nil }
        #expect(m.turnCountdown(for: 1) == nil && m.awayCountdown(for: 0) == nil)
        let remaining = try #require(m.awayCountdown(for: 1))
        #expect(remaining.total == .seconds(300) && remaining.deadline - .now < .seconds(60))
        c.awaySince[1] = Date().addingTimeInterval(-61.95)
        emit(c, to: t); await wait { t.tickCount == 1 }
        #expect(m.log.moves.isEmpty)
    }

    @Test func 요트_착지_도중_서버가_끝내면_늦은_굴림을_기록하지_않는다() async throws {
        let (t, _) = InMemoryTurnTransport.pair()
        var log = MatchLog.awaitingOpening(playerCount: 2); log.open(.init(firstSeat: 0, seed: 1))
        let m = GameSession(driver: LocalDriver(), stage: DiceStage(library: try TrajectoryLibrary.bundled()),
                            record: .init(mode: .online(matchID: "yacht-end"), participants: participants, log: log), transport: t)
        m.startListening(); defer { m.stop() }
        var finished = 0; m.onFinished = { finished += 1 }
        let rolling = Task { await m.send(.roll) }
        await wait { !t.sent.isEmpty }
        var c = try clock(); c.end = .init(reason: .away, winner: 1)
        emit(c, to: t); await wait { m.serverEnd != nil }
        await rolling.value
        #expect(m.record.log.events.isEmpty && !m.isBusy && finished == 1)
        let count = t.sent.count
        await m.send(.roll)
        #expect(t.sent.count == count)
    }

    @Test func 서버_시각을_받기_전에는_기기의_잘못된_시각으로_대신_두지_않는다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t); defer { m.stop() }
        let raw = try clock(after: -10)
        // 실제 서버는 기기보다 20초 느려 아직 10초가 남았지만, 복원 행에는 서버 현재 시각이 없다.
        t.emitClock(.init(clock: raw, status: "playing", winnerSeat: nil, serverNow: nil, eventCount: 0, revision: Date()))
        try await Task.sleep(for: .milliseconds(100))
        #expect(m.log.moves.isEmpty && m.turnCountdown(for: 0) == nil)
        t.emitClock(.init(clock: raw, status: "playing", winnerSeat: nil, serverNow: Date().addingTimeInterval(-20),
                          eventCount: 0, revision: Date()))
        await wait { m.turnCountdown(for: 0) != nil }
        #expect(try #require(m.turnCountdown(for: 0)).deadline - .now > .seconds(9))
        #expect(m.log.moves.isEmpty)
        let expired = try clock(after: -21.95)
        t.emitClock(.init(clock: expired, status: "playing", winnerSeat: nil, serverNow: Date().addingTimeInterval(-20),
                          eventCount: 0, revision: Date()))
        await wait { m.log.moves.count == 1 }
    }

    @Test func 느린_접속_요청_뒤에_나갔다면_쌓인_옛_heartbeat는_보내지_않는다() async throws {
        actor Gate {
            var waiter: CheckedContinuation<Void, Never>?
            func wait() async { await withCheckedContinuation { waiter = $0 } }
            func release() { waiter?.resume(); waiter = nil }
        }
        final class SlowPresence: TurnTransport, @unchecked Sendable {
            let gate = Gate()
            private let lock = NSLock()
            private var values: [Bool] = []
            var reports: [Bool] { lock.withLock { values } }
            var incoming: AsyncStream<RemoteUpdate> { AsyncStream { $0.finish() } }
            func publish(_ payload: TurnPayload) async throws {}
            func reportPresence(_ present: Bool) async {
                let first = lock.withLock { values.append(present); return values.count == 1 }
                if first { await gate.wait() }
            }
        }
        let t = SlowPresence()
        let m = OnlineMatch(game: Omok.self, mode: .online(matchID: "slow-presence"), participants: participants,
                            log: .init(opening: .init(firstSeat: 0, seed: 1)), transport: t,
                            clockTiming: .init(heartbeat: .milliseconds(20)))
        m.startListening(); m.setOnScreen(true); defer { m.stop() }
        await wait { t.reports == [true] }
        try await Task.sleep(for: .milliseconds(85))
        m.setOnScreen(false)
        await t.gate.release()
        await wait { t.reports.last == false }
        #expect(t.reports == [true, false])
    }

    @Test func 화면_복귀는_멈춘_시계의_새_표본_전까지_옛_마감으로_대신_두지_않는다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t); defer { m.stop() }
        emit(try clock(after: 10), to: t)
        await wait { m.turnCountdown(for: 0) != nil }
        m.setOnScreen(false)
        let stale = try clock(after: -10)
        emit(stale, to: t)
        await wait { m.clock?.deadline == stale.deadline }
        m.setOnScreen(true)
        try await Task.sleep(for: .milliseconds(100))
        #expect(m.log.moves.isEmpty && m.turnCountdown(for: 0) == nil)
        // 새 브로드캐스트도 서버 현재 시각이 없는 옛 진행 상태면 복귀 확인이 아니다.
        t.emitClock(.init(clock: stale, status: "playing", winnerSeat: nil, serverNow: nil,
                         eventCount: 0, revision: Date()))
        try await Task.sleep(for: .milliseconds(100))
        #expect(m.log.moves.isEmpty)
        emit(try clock(after: 10), to: t)
        await wait { m.turnCountdown(for: 0) != nil }
        #expect(m.log.moves.isEmpty)
        emit(try clock(), to: t)
        await wait { m.log.moves.count == 1 }
    }

    @Test func 복귀_전에_시작한_RPC가_늦게_와도_새_접속_확인으로_쓰지_않는다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t); defer { m.stop() }
        emit(try clock(after: 10), to: t)
        await wait { m.turnCountdown(for: 0) != nil }
        let oldRequest = ContinuousClock.now
        m.setOnScreen(false); m.setOnScreen(true)
        t.emitClock(.init(clock: try clock(after: -10), status: "playing", winnerSeat: nil, serverNow: Date(),
                         eventCount: 0, revision: Date(), receivedInstant: .now, sentInstant: oldRequest))
        try await Task.sleep(for: .milliseconds(100))
        #expect(m.log.moves.isEmpty && !m.isLocalTurn && m.turnCountdown(for: 0) == nil)
        t.emitClock(.init(clock: try clock(after: 10), status: "playing", winnerSeat: nil, serverNow: Date(),
                         eventCount: 0, revision: Date(), receivedInstant: .now, sentInstant: .now))
        await wait { m.isLocalTurn && m.turnCountdown(for: 0) != nil }
        #expect(m.log.moves.isEmpty)
    }

    @Test func 시간_경기의_수동_입력도_서버_시각과_내_접속이_확인된_뒤에_연다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t); defer { m.stop() }
        var c = try clock(after: 10)
        t.emitClock(.init(clock: c, status: "playing", winnerSeat: nil, serverNow: nil))
        await wait { m.clock != nil }
        #expect(!m.isLocalTurn)
        #expect(!(await m.play(.init(x: 0, y: 0))))
        c.present[0] = false; c.deadline = nil; c.leftMs = 10000; c.awaySince[0] = Date()
        emit(c, to: t); await wait { m.clock?.present[0] == false }
        #expect(!m.isLocalTurn)
        c = try clock(after: 10); emit(c, to: t)
        await wait { m.isLocalTurn }
        #expect(await m.play(.init(x: 0, y: 0)))
    }

    @Test func 요트의_수동_굴림도_접속_확인_전에는_잠근다() async throws {
        let (t, _) = InMemoryTurnTransport.pair()
        let m = GameSession(driver: LocalDriver(), stage: DiceStage(library: try TrajectoryLibrary.bundled()),
                            record: .init(mode: .online(matchID: "yacht-presence"), participants: participants,
                                          log: .init(playerCount: 2)), transport: t)
        m.startListening(); m.setOnScreen(true); defer { m.stop() }
        var c = try clock(after: 10)
        t.emitClock(.init(clock: c, status: "playing", winnerSeat: nil, serverNow: nil))
        await wait { m.clock != nil }
        #expect(!m.isLocalTurn)
        c.present[0] = false; c.deadline = nil; c.leftMs = 10000; c.awaySince[0] = Date()
        emit(c, to: t); await wait { m.clock?.present[0] == false }
        #expect(!m.isLocalTurn)
        emit(try clock(after: 10), to: t)
        await wait { m.isLocalTurn }
        #expect(m.record.log.events.isEmpty)
    }

    @Test func 최신_행이_먼저_와도_복귀_RPC의_시각_표본은_살린다() async throws {
        let (t, _) = InMemoryTurnTransport.pair(); let m = omok(t); defer { m.stop() }
        emit(try clock(after: 10), to: t); await wait { m.clock != nil }
        m.setOnScreen(false); m.setOnScreen(true)
        let now = Date(), fresh = try clock(after: 20), older = try clock(after: 5)
        // 접속 RPC 뒤 발생한 다른 행 변경이 Realtime으로 먼저 도착한다.
        t.emitClock(.init(clock: fresh, status: "playing", winnerSeat: nil, serverNow: nil,
                         eventCount: 0, revision: now.addingTimeInterval(1)))
        await wait { m.clock == fresh }
        #expect(!m.isLocalTurn)
        // 행은 옛 버전이지만 이 RPC는 복귀 뒤 시작한 새 시각·접속 확인이다.
        t.emitClock(.init(clock: older, status: "playing", winnerSeat: nil, serverNow: now,
                         eventCount: 0, revision: now, sentAt: now, receivedAt: now,
                         receivedInstant: .now, sentInstant: .now))
        await wait { m.isLocalTurn }
        #expect(m.clock == fresh && m.log.moves.isEmpty)
        #expect(m.turnCountdown(for: 0).map { $0.deadline > .now + .seconds(15) } == true)
    }

}
