import Testing
import Foundation
import Supabase
import YachtCore
import YachtBot
import DiceTrajectory
@testable import YachtDice

/// 3–4인 온라인 요트: 운전 기기(접속 중이고 빠지지 않은 가장 낮은 좌석의 사람)만 컴퓨터 수와 대신 두기를 쓰고,
/// 서버가 적은 빠짐을 모든 기기가 같은 사건에서 따른다.
@Suite("3–4인 온라인 요트") @MainActor
struct GroupSessionTests {
    private struct ConstantDriver: MatchDriver {
        let face: Int
        func requestRoll(count: Int) async throws -> [Int] { Array(repeating: face, count: count) }
        func submit(_ event: Event) async throws {}
        var incoming: AsyncStream<Event> { AsyncStream { $0.finish() } }
    }

    enum Kind { case person, bot }

    /// 한 판의 기기들. 사람 좌석마다 세션 하나다.
    struct Table {
        let hub: InMemoryGroupHub
        let sessions: [Int: GameSession]
        let transports: [Int: InMemoryGroupTransport]
        @MainActor func stop() { sessions.values.forEach { $0.stop() } }
    }

    static func participants(_ kinds: [Kind], me: Int) -> [Participant] {
        kinds.indices.map { seat in
            switch kinds[seat] {
            // 운전과 동기화를 검증한다. 같은 눈을 바로 기록하는 보통 봇으로 무작위 고정·생각 횟수를 제거한다.
            case .bot: .bot(.normal)
            case .person: seat == me ? .human(name: "P\(seat)") : .remote(playerID: "u\(seat)", name: "P\(seat)")
            }
        }
    }

    /// `log`가 있으면 그 기록에서 시작한다. `faces`는 기기마다 굴리는 눈이다(기본 3).
    private func makeTable(_ kinds: [Kind], first: Int? = 0, direction: Int = 1, log start: MatchLog? = nil,
                           faces: [Int: Int] = [:]) throws -> Table {
        var log = MatchLog.awaitingOpening(playerCount: kinds.count)
        if let first { log.open(.init(firstSeat: first, seed: 1, direction: direction)) }
        if let start { log = start }
        let hub = try InMemoryGroupHub(log: log)
        let library = try TrajectoryLibrary.bundled()
        var sessions: [Int: GameSession] = [:], transports: [Int: InMemoryGroupTransport] = [:]
        for seat in kinds.indices where kinds[seat] == .person {
            let transport = hub.transport(seat: seat)
            let session = GameSession(driver: ConstantDriver(face: faces[seat] ?? 3), stage: DiceStage(library: library),
                                      record: MatchRecord(mode: .online(matchID: "group"),
                                                          participants: Self.participants(kinds, me: seat), log: log),
                                      transport: transport,
                                      clockTiming: .init(heartbeat: .milliseconds(30), takeoverGrace: .milliseconds(30)))
            session.reduceMotion = true
            session.startListening(); session.setOnScreen(true); session.resumeTurnOwner()
            sessions[seat] = session; transports[seat] = transport
        }
        return Table(hub: hub, sessions: sessions, transports: transports)
    }

    private func waitUntil(_ timeout: Duration = .seconds(4), _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// 사람의 한 차례: 굴리고 비어 있는 칸 하나에 기록한다.
    private func playTurn(_ session: GameSession) async {
        await session.send(.roll)
        let category = ScoreCategory.allCases.first { session.visibleState.allows(.commit($0)) }!
        await session.send(.commit(category))
    }

    private func groupClock(seats: Int, actor: Int, bots: [Bool], after: Double = -1.95) -> MatchClock {
        var clock = MatchClock(phase: .play, actors: [actor], limitMs: 60000, deadline: Date().addingTimeInterval(after),
                               misses: Array(repeating: 0, count: seats), present: Array(repeating: true, count: seats),
                               seen: Array(repeating: Date(), count: seats), awayUsedMs: Array(repeating: 0, count: seats),
                               awaySince: Array(repeating: nil, count: seats), started: true)
        clock.dropped = Array(repeating: false, count: seats); clock.bots = bots
        return clock
    }

    @Test func 운전_기기만_컴퓨터_수를_쓴다() async throws {
        let table = try makeTable([.person, .person, .bot], first: 2)
        defer { table.stop() }
        let a = try #require(table.sessions[0]), b = try #require(table.sessions[1])
        #expect(a.isDriver && !b.isDriver)
        // 다인 판의 컴퓨터는 동작마다 뜸을 들이므로 고정 4초보다 실제 작업 완료를 먼저 기다린다.
        await a.waitForBotTurn()
        await waitUntil { a.visibleState.currentPlayer == 0 && b.visibleState.currentPlayer == 0 && !b.isBusy }
        #expect(a.visibleState.scorecards[2].filledCount == 1, "컴퓨터가 첫 차례를 두지 않았다")
        #expect(table.transports[1]?.sent.isEmpty == true, "운전 기기가 아닌 기기가 컴퓨터 수를 썼다")
        #expect(table.hub.writers.allSatisfy { $0.seat == 0 })
        #expect(b.record.log == a.record.log && table.hub.log == a.record.log)
        #expect(table.hub.rejections.isEmpty)
    }

    @Test func 빠짐_기록과_시계가_어느_순서로_와도_같은_알림에_이유를_잇는다() async throws {
        for (clockFirst, endsMatch) in [(true, false), (false, false), (false, true)] {
            let table = try makeTable([.person, .person, .person])
            defer { table.stop() }
            let session = try #require(table.sessions[0]), transport = try #require(table.transports[0])
            var clock = groupClock(seats: 3, actor: 0, bots: [false, false, false], after: 60)
            clock.dropped = [false, true, false]
            clock.dropReasons = [nil, "away", nil]
            if endsMatch { clock.end = .init(reason: .last, winner: 0) }
            let update = ClockUpdate(clock: clock, status: endsMatch ? "finished" : "playing",
                                     winnerSeat: endsMatch ? 0 : nil, serverNow: Date(), eventCount: 0)
            if clockFirst {
                transport.emitClock(update)
                await waitUntil { session.clock?.dropReasons?[1] == "away" }
            }
            table.hub.drop(seat: 1)
            await waitUntil { session.lastDrop?.seat == 1 }
            let first = try #require(session.lastDrop)
            if !clockFirst { transport.emitClock(update) }
            await waitUntil { session.lastDrop?.reason == "away" }
            #expect(session.lastDrop?.reason == "away")
            #expect(session.lastDrop?.id == first.id, "늦게 온 시계가 새 빠짐 알림을 만들었다")
            #expect(session.visibleState.dropped == [1])
        }
    }

    @Test func 운전_기기가_빠지면_다음_좌석이_이어_둔다() async throws {
        let table = try makeTable([.person, .person, .bot], first: 2)
        defer { table.stop() }
        let a = try #require(table.sessions[0]), b = try #require(table.sessions[1])
        await a.waitForBotTurn()
        await waitUntil { b.visibleState.currentPlayer == 0 && !b.isBusy }
        await playTurn(a)
        await waitUntil { b.isLocalTurn }
        // 좌석 0이 나간다. 이제 좌석 1이 운전 기기다.
        table.hub.drop(seat: 0)
        await waitUntil { a.visibleState.dropped == [0] && b.visibleState.dropped == [0] }
        #expect(b.isDriver && !a.isDriver && a.lastDrop?.seat == 0)
        let before = table.hub.writers.count
        await playTurn(b)
        // 컴퓨터가 두고 빠진 0을 건너뛰어 다시 1의 차례다.
        await b.waitForBotTurn()
        await waitUntil { b.visibleState.currentPlayer == 1 && b.visibleState.scorecards[2].filledCount == 2 && !b.isBusy }
        #expect(b.visibleState.scorecards[2].filledCount == 2, "이어 받은 기기가 컴퓨터 차례를 두지 않았다")
        #expect(table.hub.writers.dropFirst(before).allSatisfy { $0.seat == 1 }, "빠진 기기가 수를 썼다: \(table.hub.writers)")
        #expect(table.hub.log?.drops.map(\.seat) == [0])
        await waitUntil { a.record.log == b.record.log }
        #expect(a.record.log == b.record.log && table.hub.rejections.isEmpty)
    }

    @Test func 놓친_사람의_차례는_운전_기기가_대신_둔다() async throws {
        let table = try makeTable([.person, .person, .bot], first: 1)
        defer { table.stop() }
        let a = try #require(table.sessions[0]), b = try #require(table.sessions[1])
        table.hub.emitClock(.init(clock: groupClock(seats: 3, actor: 1, bots: [false, false, true]), status: "playing",
                                  winnerSeat: nil, serverNow: Date(), eventCount: 0, revision: Date()))
        await waitUntil { b.visibleState.scorecards[1].filledCount == 1 && a.visibleState.currentPlayer == 0 && !b.isBusy }
        #expect(b.visibleState.scorecards[1].filledCount == 1, "놓친 차례를 아무도 대신 두지 않았다")
        #expect(table.transports[1]?.sent.isEmpty == true, "놓친 사람의 기기도 대신 두어 같은 사건을 두 번 썼다")
        #expect(table.hub.writers.allSatisfy { $0.seat == 0 })
        await waitUntil { a.record.log == b.record.log }
        #expect(a.record.log == b.record.log && table.hub.rejections.isEmpty)
    }

    @Test func 빠진_좌석의_차례는_모든_기기에서_건너뛴다() async throws {
        // 반시계: 0 → 3(컴퓨터) → 2 → 1 → 0.
        let table = try makeTable([.person, .person, .person, .bot], first: 0, direction: -1)
        defer { table.stop() }
        let a = try #require(table.sessions[0]), b = try #require(table.sessions[1]), c = try #require(table.sessions[2])
        let all = [a, b, c]
        await playTurn(a)
        await a.waitForBotTurn()
        await waitUntil { c.isLocalTurn }
        #expect(c.isLocalTurn)
        table.hub.drop(seat: 2)
        await waitUntil { all.allSatisfy { $0.visibleState.currentPlayer == 1 && $0.visibleState.dropped == [2] } }
        #expect(all.allSatisfy { $0.visibleState.currentPlayer == 1 }, "빠진 2의 차례가 넘어가지 않았다")
        #expect(b.isLocalTurn && !c.isLocalTurn)
        await playTurn(b)
        await waitUntil { a.isLocalTurn }
        await playTurn(a)
        await a.waitForBotTurn()
        await waitUntil { all.allSatisfy { $0.visibleState.currentPlayer == 1 && !$0.isBusy } && b.isLocalTurn }
        #expect(all.allSatisfy { $0.visibleState.currentPlayer == 1 && $0.visibleState.turnIndex == 2 })
        #expect(all.allSatisfy { $0.visibleState.scorecards[2].filledCount == 0 })
        await waitUntil { all.allSatisfy { $0.record.log == table.hub.log } }
        #expect(all.allSatisfy { $0.record.log == table.hub.log }, "기기마다 로그가 다르다")
        #expect(table.hub.rejections.isEmpty, "앱이 서버의 빠짐을 지우려 했다: \(table.hub.rejections)")
    }

    @Test func 아직_모르는_빠짐으로_쓰기가_거절되면_빠짐을_받아_내_수를_다시_올린다() async throws {
        let table = try makeTable([.person, .person, .person])
        defer { table.stop() }
        let a = try #require(table.sessions[0]), b = try #require(table.sessions[1])
        // 서버는 사건 0에서 좌석 2를 뺐지만 A는 아직 모른 채 굴린다. 서버는 빠짐을 지우는 쓰기를 거절한다.
        table.hub.drop(seat: 2, notify: false)
        await a.send(.roll)
        #expect(table.hub.rejections == ["drops are fixed"])
        // 거절을 오류로 보이지 않고 행을 다시 읽어 빠짐을 받은 뒤 내 굴림을 빠짐과 함께 다시 올린다.
        await waitUntil { table.hub.eventCount == 1 && b.visibleState.dropped == [2] }
        #expect(a.visibleState.dropped == [2] && a.record.log.drops == [.init(seat: 2, at: 0)])
        #expect(table.hub.log == a.record.log, "빠짐을 받은 뒤 내 굴림을 다시 올리지 않았다")
        #expect(a.lastTransportError == nil, "빠짐 때문에 거절된 쓰기를 오류로 보였다")
        await a.send(.commit(.threes))
        await waitUntil { b.visibleState.currentPlayer == 1 }
        #expect(table.hub.log == a.record.log && b.record.log == a.record.log)
        #expect(table.hub.rejections.count == 1)
    }

    /// 마지막 바퀴에서 `last` 좌석의 마지막 차례가 막 시작된 기록. 모두 3을 굴려 첫 빈 칸에 기록한다.
    private func lastTurnLog(players: Int, first: Int, last: Int) -> MatchLog {
        var log = MatchLog.awaitingOpening(playerCount: players)
        log.open(.init(firstSeat: first, seed: 1, direction: 1))
        var state = log.state
        while !(state.currentPlayer == last && state.scorecards[last].openCategories.count == 1) {
            let roll = Array(repeating: 3, count: state.rollableIndices.count)
            let rolled = state.applying(.rolled(roll))
            let category = ScoreCategory.allCases.first { !rolled.scorecards[rolled.currentPlayer].isFilled($0) }!
            for event in [Event.rolled(roll), .committed(category, category.score(rolled.dice)), .turnAdvanced] {
                log.append(event); state = state.applying(event)
            }
        }
        return log
    }

    @Test func 마지막_차례가_빠져도_운전_기기가_죽지_않고_판이_끝난다() async throws {
        // 컴퓨터 0 → 사람 1 → 사람 2. 마지막 바퀴에서 0·1이 둔 뒤 마지막 차례인 2가 빠지면 다음 차례는 다 찬 컴퓨터다.
        let table = try makeTable([.bot, .person, .person], log: lastTurnLog(players: 3, first: 0, last: 2))
        defer { table.stop() }
        let b = try #require(table.sessions[1]), c = try #require(table.sessions[2])
        #expect(b.isDriver && c.isLocalTurn)
        let before = table.hub.eventCount
        table.hub.drop(seat: 2)
        await waitUntil { table.hub.isFinished && !b.isBusy }
        #expect(b.visibleState.phase == .finished && c.visibleState.phase == .finished)
        #expect(table.hub.isFinished, "빠짐으로 끝난 판을 아무도 서버에 끝났다고 올리지 않았다")
        #expect(table.hub.eventCount == before, "끝난 판에 수를 더 두었다")
        #expect(table.hub.writers.allSatisfy { $0.seat == 1 }, "빠진 기기가 끝을 썼다: \(table.hub.writers)")
        #expect(b.visibleState.standings[2] == 3 && b.currentSeat == nil && !c.isLocalTurn)
        #expect(table.hub.log == b.record.log && table.hub.rejections.isEmpty)
    }

    @Test func 운전_기기_교대_중_늦게_온_쓰기는_다른_역사를_덮지_못한다() async throws {
        // 1의 차례에 1의 기기는 망이 늦어 아무것도 받지 못하고, 운전 기기 0은 1이 마감을 넘긴 것으로 보고 대신 둔다.
        let table = try makeTable([.person, .person, .bot], first: 1, faces: [1: 5])
        defer { table.stop() }
        let a = try #require(table.sessions[0]), b = try #require(table.sessions[1])
        table.hub.mute(seat: 1)
        table.transports[0]?.emitClock(.init(clock: groupClock(seats: 3, actor: 1, bots: [false, false, true]), status: "playing",
                                             winnerSeat: nil, serverNow: Date(), eventCount: 0, revision: Date()))
        // 대신 둔 1의 차례와 컴퓨터 차례가 지나 0의 차례가 될 때까지 기다린다.
        await waitUntil(.seconds(8)) { a.visibleState.currentPlayer == 0 && a.visibleState.scorecards[2].filledCount == 1 && !a.isBusy }
        #expect(a.visibleState.scorecards[1].filledCount == 1, "운전 기기가 놓친 차례를 대신 두지 않았다")
        let settled = try #require(table.hub.log)
        // 늦은 1의 기기는 아직 자기 차례로 알고 다른 눈으로 굴린 뒤, 서버의 사건 수를 넘을 때까지 고정을 바꾼다.
        #expect(b.isLocalTurn)
        await b.send(.roll)
        for index in 0...settled.events.count { await b.send(.toggleHold(index % 5)) }
        #expect(table.hub.rewrites == 0, "늦은 기기의 쓰기가 서버의 다른 역사를 덮었다")
        #expect(table.hub.log == settled)
        // 망이 돌아오면 늦은 기기가 서버 기록을 따른다.
        table.hub.unmute(seat: 1)
        await b.resync()
        await waitUntil { b.record.log == table.hub.log && !b.isBusy }
        #expect(b.record.log == settled && a.record.log == settled, "기기마다 기록이 다르다")
        #expect(b.lastTransportError == nil)
    }

    @Test func 빠진_뒤에는_반응을_보내지_않는다() async throws {
        let table = try makeTable([.person, .person, .person])
        defer { table.stop() }
        let a = try #require(table.sessions[0]), b = try #require(table.sessions[1])
        table.hub.drop(seat: 0)
        await waitUntil { a.isLocalDropped }
        #expect(!a.sendReaction("🔥"), "빠진 좌석은 채널에 보낼 수 없다")
        try await Task.sleep(for: .milliseconds(50))
        #expect(b.reactions?.badges[0] == nil)
    }

    @Test func 첫_수_전에_나가면_판이_무효가_되고_판돈을_돌려받는다고_알린다() async throws {
        #expect(LeaveGroupMatchPopup.message(stake: 10_000, started: false) == "아직 첫 수 전이라 나가면 판이 무효가 되고 모두 판돈을 돌려받는다.")
        #expect(LeaveGroupMatchPopup.message(stake: 0, started: false) == "아직 첫 수 전이라 나가면 판이 무효가 된다.")
        #expect(LeaveGroupMatchPopup.message(stake: 10_000, started: true) == "나가면 꼴찌로 빠지고 판돈 🪙 1만 원을 잃는다. 나머지 사람은 끝까지 둔다.")
        // 판 세션은 누군가 첫 수를 두었거나 서버 시계가 첫 수를 보았으면 시작한 것으로 본다.
        let table = try makeTable([.person, .person, .person])
        defer { table.stop() }
        let a = try #require(table.sessions[0]), b = try #require(table.sessions[1])
        #expect(!a.groupMatchStarted && !b.groupMatchStarted)
        await a.send(.roll)
        await waitUntil { b.record.log.events.count == 1 }
        #expect(a.groupMatchStarted && b.groupMatchStarted)
    }

    @Test func 계정을_지워_빠진_사람은_나간_것과_다르게_알린다() {
        #expect(GroupDropToast.Reason(rawValue: "deleted") != nil, "서버의 'deleted' 빠짐을 '나가 빠졌다'로 보인다")
        #expect(GroupDropToast.Reason(rawValue: "deleted")?.message(name: "주사위#0042") == "주사위#0042가 계정을 지워 빠졌다")
        #expect(GroupDropToast.Reason(rawValue: "left")?.message(name: "주사위#0042") == "주사위#0042가 나가 빠졌다")
    }

    @Test func 여럿_가위바위보의_남은_시간은_서버_마감에서_채운다() async throws {
        let table = try makeTable([.person, .person, .person, .bot], first: nil)
        defer { table.stop() }
        let a = try #require(table.sessions[0])
        var clock = MatchClock(phase: .opening, actors: [0, 1, 2], limitMs: 8000, deadline: Date().addingTimeInterval(5),
                               misses: [0, 0, 0, 0], present: [true, true, true, true], seen: Array(repeating: Date(), count: 4),
                               awayUsedMs: [0, 0, 0, 0], awaySince: [nil, nil, nil, nil], started: false)
        clock.dropped = [false, false, false, false]; clock.bots = [false, false, false, true]
        table.transports[0]?.emitClock(.init(clock: clock, status: "playing", winnerSeat: nil, serverNow: Date(), eventCount: 0))
        await waitUntil { a.clock != nil }
        let remaining = try #require(a.multiOpening?.presentation.remainingMs, "가위바위보 시계가 비어 있다")
        #expect((3500...5000).contains(remaining), "\(remaining)")
    }

    @Test func 여럿_가위바위보가_정해지면_서버의_선공과_방향으로_판을_연다() async throws {
        let table = try makeTable([.person, .person, .person, .bot], first: nil)
        defer { table.stop() }
        let a = try #require(table.sessions[0]), b = try #require(table.sessions[1])
        #expect(a.multiOpening != nil && a.opening == nil, "3–4인 판이 2인 가위바위보를 띄웠다")
        #expect(a.multiOpening?.presentation.seats.count == 4)
        var status = OpeningStatus(round: 2, thrown: [false, false, false, false])
        status.active = [2]; status.chooser = 2; status.firstSeat = 2; status.seed = 9; status.direction = -1
        table.hub.open(.init(firstSeat: 2, seed: 9, direction: -1), status: status)
        await waitUntil { [a, b].allSatisfy { $0.record.log.opening != nil && $0.multiOpening == nil } }
        #expect(a.record.log.opening == .init(firstSeat: 2, seed: 9, direction: -1))
        #expect(b.multiOpening == nil && b.visibleState.currentPlayer == 2 && b.visibleState.direction == -1)
    }

    @Test func 여럿과의_반응은_보낸_좌석의_명패에_뜬다() async throws {
        let table = try makeTable([.person, .person, .person, .bot])
        defer { table.stop() }
        let a = try #require(table.sessions[0]), b = try #require(table.sessions[1]), c = try #require(table.sessions[2])
        #expect(b.reactions?.remoteSeats == [0, 2])
        #expect(c.sendReaction("🔥"))
        await waitUntil { a.reactions?.badges[2] != nil && b.reactions?.badges[2] != nil }
        #expect(a.reactions?.badges[2]?.emoji == "🔥" && b.reactions?.badges[2]?.emoji == "🔥")
        #expect(a.reactions?.badges[1] == nil)
        // 2좌석 판의 반응 메시지는 지금처럼 좌석 키가 없다.
        let pair = String(decoding: try JSONEncoder().encode(ReactionMessage(Reaction(emoji: "🔥", eventCount: 1))), as: UTF8.self)
        #expect(!pair.contains("seat"), "\(pair)")
    }

    // MARK: - 결과와 돈

    /// 좌석 0·3이 30점, 2가 5점, 1은 첫 바퀴에 빠지고 2는 끝에 빠진다.
    private func rankedState() -> GameState {
        let sixes = [6, 6, 6, 6, 6], ones = [1, 1, 1, 1, 1]
        let events: [Event] = [.rolled(sixes), .committed(.sixes, 30), .turnAdvanced,
                               .rolled(ones), .committed(.aces, 5), .turnAdvanced,
                               .rolled(sixes), .committed(.sixes, 30), .turnAdvanced]
        return GameState.replaying(events, playerCount: 4, drops: [.init(seat: 1, at: 3), .init(seat: 2, at: 9)])
    }

    @Test func 결과는_순위대로이고_빠진_사람은_아래다() {
        let state = rankedState()
        let rows = GroupStanding.rows(state: state, participants: Self.participants([.person, .person, .person, .bot], me: 0),
                                      end: nil, localSeat: 0)
        #expect(rows.map(\.seat) == [0, 3, 2, 1])
        #expect(rows.map(\.rank) == [1, 1, 3, 4])
        #expect(rows.map(\.dropped) == [false, false, true, true])
        #expect(rows[0].isMe && rows[1].isBot && rows[2].total == 5)
        let void = GroupStanding.rows(state: state, participants: Self.participants([.person, .person, .person, .bot], me: 0),
                                      end: .init(reason: .void, winnerSeat: nil), localSeat: 0)
        #expect(void.map(\.seat) == [0, 1, 2, 3] && void.allSatisfy { $0.rank == nil })
    }

    @Test func 돈_결과는_사람만_센_1등_가운데_가장_낮은_좌석이다() {
        let sixes = [6, 6, 6, 6, 6], threes = [3, 3, 3, 3, 3]
        // 좌석 0·2(사람)가 15점 동점, 컴퓨터 1이 30점.
        let events: [Event] = [.rolled(threes), .committed(.threes, 15), .turnAdvanced,
                               .rolled(sixes), .committed(.sixes, 30), .turnAdvanced,
                               .rolled(threes), .committed(.threes, 15), .turnAdvanced]
        let state = GameState.replaying(events, playerCount: 3)
        #expect(LocalOutcome.yacht(state, people: [0, 2]) == .win(seat: 0))
        let dropped = GameState.replaying(events, playerCount: 3, drops: [.init(seat: 0, at: 9)])
        #expect(LocalOutcome.yacht(dropped, people: [0, 2]) == .win(seat: 2), "빠진 사람은 1등이 될 수 없다")
        // 2인 판은 지금처럼 동점이면 무승부다.
        let pair = GameState.replaying([.rolled(threes), .committed(.threes, 15), .turnAdvanced,
                                        .rolled(threes), .committed(.threes, 15), .turnAdvanced], playerCount: 2)
        #expect(LocalOutcome.yacht(pair, people: [0, 1]) == .draw)
    }

    // MARK: - 좌석과 열기

    private static let u0 = UUID(uuidString: GroupMatchDecodingTests.u0)!, u1 = UUID(uuidString: GroupMatchDecodingTests.u1)!

    private func groupRow(roomId: UUID? = nil) throws -> MatchRow {
        var row = try JSONDecoder().decode(MatchRow.self, from: Data(GroupMatchDecodingTests.row(
            clock: GroupMatchDecodingTests.openingClock,
            opening: #"{"round":1,"active":[0,1,2,3],"thrown":[false,false,false,true]}"#,
            seats: GroupMatchDecodingTests.seats).utf8))
        row.roomId = roomId
        return row
    }

    @Test func 네_좌석_행은_나_원격_컴퓨터_좌석으로_앉는다() throws {
        let row = try groupRow()
        let seats = seatParticipants(localID: Self.u1.uuidString, players: row.seats(localUid: Self.u1))
        #expect(seats == [.remote(playerID: GroupMatchDecodingTests.u0.uppercased(), name: "나#0001"), .human(name: "주사위#0042"),
                          .remote(playerID: GroupMatchDecodingTests.u2.uppercased(), name: "상대#0007"), .bot(.normal)])
        // 2좌석 행은 지금처럼 나와 상대 하나다.
        let pair = MatchRow(id: UUID(), code: "123456", hostUid: Self.u0, guestUid: Self.u1, hostName: "A", guestName: "B",
                            log: Data(), eventCount: 0, status: "playing", totals: nil)
        #expect(seatParticipants(localID: Self.u0.uuidString, players: pair.seats(localUid: Self.u0))
                == [.human(name: "A"), .remote(playerID: Self.u1.uuidString, name: "B")])
    }

    @Test func 네_좌석_행을_열면_여럿_가위바위보로_시작하고_도중에_나가면_빠지고_대기실로_간다() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "yacht-group-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: MatchStore(directory: directory),
                                     arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeRoom", "host", "-fakeWallet"])
        let row = try groupRow(roomId: FixtureRoomBackend.roomID)
        let hub = try InMemoryGroupHub(log: try #require(row.yachtLog()), opening: row.opening)
        let transport = hub.transport(seat: 0)
        #expect(container.openSupabaseMatch(row, localUid: Self.u0, transport: transport))
        guard case .playing(let session) = container.status else { Issue.record("판이 열리지 않았다: \(container.status)"); return }
        #expect(session.participants.count == 4 && session.participants[3] == .bot(.normal))
        #expect(session.multiOpening != nil && session.opening == nil)
        #expect(container.groupMatchInProgress)
        await waitUntil { container.rooms.room != nil }
        container.returnToMenu()
        guard case .room(.yacht) = container.status else { Issue.record("대기실로 돌아오지 않았다: \(container.status)"); return }
        await waitUntil { hub.leaves == [0] }
        #expect(hub.leaves == [0], "판 도중 나가기가 leave_match를 부르지 않았다")
    }

    // MARK: - 로컬 하네스에서 뽑은 실제 행(사람 셋·좌석 3 컴퓨터, 반시계)

    /// 좌석 0이 첫 굴림 뒤 시간 초과로 빠져 차례가 컴퓨터(3)로 넘어간 행.
    static let droppedRow = #"""
    {"id":"ad4f76d6-91ef-41c8-bf76-1d969a817c2d","log":{"drops":[{"at":1,"seat":0}],"events":[{"rolled":{"_0":[1,2,3,4,5]}}],"opening":{"seed":3408139279,"direction":-1,"firstSeat":0},"playerCount":4,"rulesVersion":2,"formatVersion":1},"code":"070940","game":"yacht","clock":{"end":null,"bots":[false,false,false,true],"seen":["2026-10-29T00:21:04.015362+00:00","2026-10-29T00:21:03.696863+00:00","2026-10-29T00:21:03.737011+00:00",null],"phase":"play","actors":[3],"leftMs":null,"misses":[3,0,0,0],"dropped":[true,false,false,false],"limitMs":60000,"present":[true,true,true,true],"started":true,"deadline":"2026-10-29T00:22:03.564767+00:00","awaySince":[null,null,null,null],"awayUsedMs":[20,58,99,0],"turnMissed":false,"dropReasons":["timeout",null,null,null]},"seats":[{"bot":null,"uid":"8709418c-02de-4106-8c37-126aac019c0a","name":"방장#1550","rank":4,"seat":0,"dropped":true,"dropReason":"timeout","avatarStyle":0},{"bot":null,"uid":"702dc859-4af5-4fe9-847e-e3cebef8fd27","name":"손님0#2755","rank":null,"seat":1,"dropped":false,"avatarStyle":3},{"bot":null,"uid":"d184750b-9ea1-4925-a4b0-56153de496fe","name":"손님1#5988","rank":null,"seat":2,"dropped":false,"avatarStyle":0},{"bot":"normal","uid":null,"name":"컴퓨터 (보통)","rank":null,"seat":3,"dropped":false,"avatarStyle":null}],"stake":10000,"status":"playing","throws":[],"totals":null,"opening":{"redo":null,"seed":3408139279,"round":2,"active":[0,1,2,3],"thrown":[true,true,true,true],"chooser":0,"direction":-1,"firstSeat":0,"lastHands":[0,2,2,2]},"room_id":"f716ffa2-9fc9-4374-b51a-028cbad9b700","host_uid":"8709418c-02de-4106-8c37-126aac019c0a","guest_uid":null,"host_name":"방장#1550","seat_uids":["8709418c-02de-4106-8c37-126aac019c0a","702dc859-4af5-4fe9-847e-e3cebef8fd27","d184750b-9ea1-4925-a4b0-56153de496fe",null],"turn_seat":3,"created_at":"2026-10-29T09:21:03.637937+09:00","end_reason":null,"guest_name":null,"seat_count":4,"updated_at":"2026-10-29T09:21:04.085146+09:00","event_count":1,"host_player":null,"winner_seat":null,"guest_player":null}
    """#
    /// 좌석 2까지 나가 사람이 하나(좌석 1) 남아 끝난 행(end_reason 'last').
    static let lastRow = #"""
    {"id":"ad4f76d6-91ef-41c8-bf76-1d969a817c2d","log":{"drops":[{"at":1,"seat":0},{"at":1,"seat":2}],"events":[{"rolled":{"_0":[1,2,3,4,5]}}],"opening":{"seed":3408139279,"direction":-1,"firstSeat":0},"playerCount":4,"rulesVersion":2,"formatVersion":1},"code":"070940","game":"yacht","clock":{"end":{"reason":"last","winner":1},"bots":[false,false,false,true],"seen":["2026-10-29T00:21:04.015362+00:00","2026-10-29T00:21:03.696863+00:00","2026-10-29T00:21:03.737011+00:00",null],"phase":"play","actors":[3],"leftMs":null,"misses":[3,0,0,0],"dropped":[true,false,true,false],"limitMs":60000,"present":[true,true,true,true],"started":true,"deadline":null,"awaySince":[null,null,null,null],"awayUsedMs":[20,58,99,0],"turnMissed":false,"dropReasons":["timeout",null,"left",null]},"seats":[{"bot":null,"uid":"8709418c-02de-4106-8c37-126aac019c0a","name":"방장#1550","rank":4,"seat":0,"dropped":true,"dropReason":"timeout","avatarStyle":0},{"bot":null,"uid":"702dc859-4af5-4fe9-847e-e3cebef8fd27","name":"손님0#2755","rank":1,"seat":1,"dropped":false,"avatarStyle":3},{"bot":null,"uid":"d184750b-9ea1-4925-a4b0-56153de496fe","name":"손님1#5988","rank":3,"seat":2,"dropped":true,"dropReason":"left","avatarStyle":0},{"bot":"normal","uid":null,"name":"컴퓨터 (보통)","rank":2,"seat":3,"dropped":false,"avatarStyle":null}],"stake":10000,"status":"finished","throws":[],"totals":null,"opening":{"redo":null,"seed":3408139279,"round":2,"active":[0,1,2,3],"thrown":[true,true,true,true],"chooser":0,"direction":-1,"firstSeat":0,"lastHands":[0,2,2,2]},"room_id":"f716ffa2-9fc9-4374-b51a-028cbad9b700","host_uid":"8709418c-02de-4106-8c37-126aac019c0a","guest_uid":null,"host_name":"방장#1550","seat_uids":["8709418c-02de-4106-8c37-126aac019c0a","702dc859-4af5-4fe9-847e-e3cebef8fd27","d184750b-9ea1-4925-a4b0-56153de496fe",null],"turn_seat":3,"created_at":"2026-10-29T09:21:03.637937+09:00","end_reason":"last","guest_name":null,"seat_count":4,"updated_at":"2026-10-29T09:21:04.13376+09:00","event_count":1,"host_player":null,"winner_seat":1,"guest_player":null}
    """#

    @Test func 서버의_빠짐_행을_열면_빠진_좌석을_건너뛴_차례다() throws {
        let row = try JSONDecoder().decode(MatchRow.self, from: Data(Self.droppedRow.utf8))
        let me = try #require(row.seatUids[1])
        let participants = seatParticipants(localID: me.uuidString, players: row.seats(localUid: me))
        let log = try #require(row.yachtLog())
        let session = GameSession(driver: ConstantDriver(face: 3), stage: DiceStage(library: try TrajectoryLibrary.bundled()),
                                  record: MatchRecord(mode: .online(matchID: row.id.uuidString), participants: participants, log: log),
                                  transport: try InMemoryGroupHub(log: log).transport(seat: 1), groupSeats: row.groupSeats)
        #expect(session.isGroup && participants[3] == .bot(.normal) && participants[1] == .human(name: "손님0#2755"))
        #expect(session.visibleState.currentPlayer == row.turnSeat && session.visibleState.dropped == [0])
        #expect(session.visibleState.direction == -1 && session.driverSeat == 1, "빠진 좌석 0 다음의 사람이 운전 기기다")
    }

    @Test func 사람이_하나_남아_끝난_판의_순위는_서버와_같다() throws {
        let row = try JSONDecoder().decode(MatchRow.self, from: Data(Self.lastRow.utf8))
        let me = try #require(row.seatUids[1])
        let participants = seatParticipants(localID: me.uuidString, players: row.seats(localUid: me))
        let state = try #require(row.yachtLog()).state
        let end = try #require(row.clock?.end)
        let rows = GroupStanding.rows(state: state, participants: participants, end: .init(reason: end.reason, winnerSeat: end.winner),
                                      localSeat: 1)
        #expect(rows.map(\.seat) == [1, 3, 2, 0])
        #expect(rows.sorted { $0.seat < $1.seat }.map(\.rank) == row.groupSeats.map(\.rank), "서버 seats[].rank와 순위가 다르다")
        #expect(rows.filter(\.dropped).map(\.seat) == [2, 0])
    }

    @Test func 서버_행의_빠짐은_사건_수가_그대로여도_전한다() async throws {
        let client = SupabaseClient(supabaseURL: URL(string: "https://group.test")!, supabaseKey: "test")
        let transport = SupabaseTurnTransport(client: client, matchID: UUID(), realtimeEnabled: false)
        var received: [RemoteUpdate] = []
        let task = Task { for await update in transport.incoming { received.append(update) } }
        defer { task.cancel() }
        let plain = #"{"formatVersion":1,"rulesVersion":2,"playerCount":3,"opening":{"firstSeat":0,"seed":1,"direction":1},"events":[]}"#
        let dropped = #"{"formatVersion":1,"rulesVersion":2,"playerCount":3,"opening":{"firstSeat":0,"seed":1,"direction":1},"events":[],"drops":[{"seat":2,"at":0}]}"#
        func row(_ log: String) throws -> MatchRow {
            var row = try groupRow(); row.log = Data(log.utf8); row.eventCount = 0; return row
        }
        transport.receive(try row(plain)); transport.receive(try row(plain))
        transport.receive(try row(dropped)); transport.receive(try row(dropped))
        await waitUntil { received.count >= 1 }
        try await Task.sleep(for: .milliseconds(50))
        #expect(received.count == 1, "같은 사건 수의 행을 거르지 못했거나 빠짐을 전하지 않았다: \(received.count)")
        #expect(received.last.flatMap { try? MatchLog.decoded(from: $0.log) }?.drops == [.init(seat: 2, at: 0)])
    }
}

private extension ScoreCard {
    var filledCount: Int { ScoreCategory.allCases.count - openCategories.count }
}
