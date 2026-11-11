import Foundation
import YachtCore

extension AppContainer {
    /// UI 시험의 고정 4인 요트 판(`-fakeGroupMatch play|result|drop-left|drop-timeout|drop-away|drop-deleted`).
    /// 나(좌석 0)·사람 둘·컴퓨터 하나가 시계 방향으로 앉는다.
    /// `play`는 내 차례로 시작하고, `result`는 좌석 2가 첫 바퀴에 빠진 채 끝난 판의 결과 카드를 보인다.
    /// 서버·로그인·전적 갱신을 만들지 않고, 고정 지갑이 있으면 결과 카드의 돈만 읽는다.
    /// `startedLog`는 고정 대기실에서 시작할 때 앱이 보낸 첫 로그다. 있으면 그 로그로 연다(인원이 다르면 실제 판처럼 열지 못한다).
    func openFakeGroupMatch(scenario: String, roomID: UUID? = nil, startedLog: Data? = nil) {
        let me = UUID(uuidString: "00000000-0000-4000-8000-00000000f1f1")!
        let longNames = ProcessInfo.processInfo.arguments.contains("-p22LongNames")
        let uids: [UUID?] = [me, UUID(), UUID(), longNames ? UUID() : nil]
        let names = longNames ? Array(repeating: "가나다라마바사아자차카타", count: 4)
            : ["나#0001", "주사위#0042", "상대#0007", "컴퓨터 (보통)"]
        let seats = uids.indices.map { seat in
            GroupSeat(seat: seat, uid: uids[seat], name: names[seat], avatarStyle: seat, bot: seat == 3 && !longNames ? "normal" : nil,
                      dropped: false, rank: nil)
        }
        // `opening`은 고정 대기실에서 시작한 직후처럼 모두가 함께 내는 가위바위보부터다(컴퓨터는 이미 냈다).
        let log: MatchLog
        if let startedLog {
            guard let started = try? MatchLog.decoded(from: startedLog) else { return }
            log = started
        } else {
            log = scenario == "result" ? Self.finishedGroupLog()
                : scenario == "opening" ? MatchLog.awaitingOpening(playerCount: 4) : Self.openedGroupLog(firstSeat: scenario == "presence" ? 1 : 0)
        }
        guard let data = try? log.encoded() else { return }
        var row = MatchRow(id: UUID(), code: "000000", hostUid: me, guestUid: nil, hostName: names[0], guestName: nil,
                           log: data, eventCount: log.events.count, status: log.isFinished ? "finished" : "playing",
                           totals: log.state.scorecards.map(\.total), turnSeat: log.isFinished ? nil : log.state.currentPlayer)
        row.stake = 10_000
        row.seatCount = 4; row.seatUids = uids; row.groupSeats = seats; row.roomId = roomID
        var opening: OpeningStatus?
        if log.needsOpening {
            var status = OpeningStatus(round: 1, thrown: [false, false, false, true])
            status.active = [0, 1, 2, 3]
            opening = status
        }
        guard let hub = try? InMemoryGroupHub(log: log, opening: opening) else { return }
        let transport = hub.transport(seat: 0)
        guard openSupabaseMatch(row, localUid: me, transport: transport), case .playing(let session) = status else { return }
        session.onFinished = nil
        if log.isFinished {
            Task { await trackMoney(session) }
        } else {
            if scenario == "play", ProcessInfo.processInfo.arguments.contains("-fakeGroupAutoPlay") {
                playFixtureOpponents(hub: hub, session: session)
            }
            let now = Date()
            var clock = MatchClock(phase: log.needsOpening ? .opening : .play, actors: log.needsOpening ? [0, 1, 2] : [0],
                                   limitMs: log.needsOpening ? 8000 : 60000, deadline: now.addingTimeInterval(60),
                                   misses: [0, 0, 0, 0], present: [true, true, true, true], seen: [now, now, now, now],
                                   awayUsedMs: [0, 0, 0, 0], awaySince: [nil, nil, nil, nil], started: true)
            clock.dropped = [false, false, false, false]; clock.bots = [false, false, false, true]
            if scenario == "presence" {
                clock.actors = [1]
                clock.deadline = nil
                clock.leftMs = clock.limitMs
                clock.present[1] = false
                clock.awaySince[1] = now
                clock.awayUsedMs[1] = 241_000
            }
            transport.emitClock(.init(clock: clock, status: "playing", winnerSeat: nil, serverNow: now, eventCount: 0, revision: now))
            if log.needsOpening, ProcessInfo.processInfo.arguments.contains("-fakeGroupRetry") {
                Task {
                    try? await Task.sleep(for: .seconds(3))
                    guard !Task.isCancelled else { return }
                    var retry = OpeningStatus(round: 2, thrown: [false, false, false, true])
                    retry.active = [0, 1, 2, 3]; retry.lastHands = [0, 0, 0, 0]; retry.redo = "allSame"
                    hub.openingUpdates.send(retry)
                }
            }
            if scenario.hasPrefix("drop-") {
                let reason = String(scenario.dropFirst(5))
                // 실제 수신 경로로 시계와 빠짐 로그를 흘려 화면 연결을 시험한다.
                Task {
                    try? await Task.sleep(for: .seconds(6))
                    guard !Task.isCancelled else { return }
                    clock.dropped?[1] = true
                    clock.dropReasons = [nil, reason, nil, nil]
                    let updated = Date()
                    transport.emitClock(.init(clock: clock, status: "playing", winnerSeat: nil,
                                              serverNow: updated, eventCount: 0, revision: updated))
                    hub.drop(seat: 1)
                }
            }
        }
    }

    /// 완주 화면 시험에서만 사람 둘의 수를 실제 수신 경로로 보낸다. 컴퓨터는 기존 운전 기기가 둔다.
    private func playFixtureOpponents(hub: InMemoryGroupHub, session: GameSession) {
        Task { [weak self, weak session] in
            var lastTurn: Int?
            while let self, let session, case .playing(let current) = self.status, current === session {
                guard var log = hub.log, !log.isFinished else { return }
                let state = log.state
                let turn = state.turnIndex * 4 + state.currentPlayer
                if lastTurn != turn, var clock = session.clock {
                    let now = Date()
                    clock.actors = [state.currentPlayer]
                    clock.deadline = now.addingTimeInterval(60)
                    hub.emitClock(.init(clock: clock, status: "playing", winnerSeat: nil,
                                        serverNow: now, eventCount: log.events.count, revision: now))
                    lastTurn = turn
                }
                if [1, 2].contains(state.currentPlayer), !session.isBusy,
                   session.visibleState == state {
                    if state.phase == .awaitingFirstRoll {
                        log.append(.rolled(Array(repeating: state.currentPlayer + 2, count: state.rollableIndices.count)))
                    } else if let category = ScoreCategory.allCases.first(where: { state.allows(.commit($0)) }) {
                        let event = Event.committed(category, category.score(state.dice))
                        log.append(event)
                        log.append(state.applying(event).isAllScored ? .gameEnded : .turnAdvanced)
                    }
                    if let data = try? log.encoded() {
                        try? hub.write(.init(log: data, eventCount: log.events.count, hints: [],
                                             turnSeat: log.isFinished ? nil : log.state.currentPlayer,
                                             winnerSeat: nil, finished: log.isFinished), from: state.currentPlayer)
                    }
                }
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
    }

    private static func openedGroupLog(firstSeat: Int = 0) -> MatchLog {
        var log = MatchLog.awaitingOpening(playerCount: 4)
        log.open(.init(firstSeat: firstSeat, seed: 1, direction: 1))
        return log
    }

    /// 좌석마다 같은 눈만 굴려 첫 빈 칸에 기록하는 끝난 판. 좌석 2는 자기 첫 차례에 빠진다.
    private static func finishedGroupLog() -> MatchLog {
        var log = openedGroupLog()
        var state = log.state
        let faces = [6, 5, 1, 4]
        while state.phase != .finished {
            if state.currentPlayer == 2, !state.dropped.contains(2) {
                log.adoptDrops([.init(seat: 2, at: log.events.count)])
                state = state.dropping(2)
                continue
            }
            let roll = Array(repeating: faces[state.currentPlayer], count: state.rollableIndices.count)
            var events: [Event] = [.rolled(roll)]
            let rolled = state.applying(.rolled(roll))
            guard let category = ScoreCategory.allCases.first(where: { rolled.allows(.commit($0)) }) else { break }
            events.append(.committed(category, category.score(rolled.dice)))
            let committed = rolled.applying(events[1])
            events.append(committed.isAllScored ? .gameEnded : .turnAdvanced)
            for event in events { log.append(event); state = state.applying(event) }
        }
        return log
    }
}
