import Foundation
import Observation

struct ClockTiming: Sendable {
    var heartbeat: Duration = .seconds(15)
    /// 앱이 끝냈다는 행이 온 뒤 늦게 오는 마지막 수를 기다리는 시간.
    var rowFinishedGrace: Duration = .seconds(5)
    /// 3–4좌석 판에서 운전 기기를 이어 받은 뒤 앞 기기가 막 올린 수를 기다리는 시간.
    var takeoverGrace: Duration = .seconds(1)
}

/// 두 종류의 게임 세션이 같은 시계·접속 수명을 쓴다. 수 자체는 각 세션이 둔다.
@MainActor @Observable
final class MatchClockSession {
    private(set) var clock: MatchClock?
    private(set) var serverEnd: ServerEnd?
    private(set) var isOnScreen = false
    var onSubstitute: (@MainActor (Int) async -> Void)?
    var onInputAvailability: (@MainActor (Bool) -> Void)?
    var onEnd: (@MainActor () -> Void)?
    /// 서버 시계가 바뀔 때마다 부른다. 3–4좌석 판이 운전 기기를 다시 고른다.
    var onClock: (@MainActor () -> Void)?
    /// 3–4좌석 판에서 이 기기가 그 좌석의 놓친 차례를 대신 두는가. nil이면 2좌석처럼 내 좌석만 내가 대신 둔다.
    /// 값이 있으면 내가 대신 두지 않는 내 차례는 마감(+1.5초)이 지나면 입력을 닫아, 운전 기기와 같은 사건을 두 번 쓰지 않는다.
    var substitutesFor: (@MainActor (Int) -> Bool)?
    /// 마감이 지나 운전 기기에 넘긴 내 차례(`noteTurn`의 turnID).
    private(set) var handedOverTurn: Int?
    /// 서버가 끝낸 것이 아닌데 행이 끝났다고 올 때 한 번 부른다(판돈 결과 보고용).
    var onRowFinished: (@MainActor () -> Void)?
    private var rowFinished = false
    var rowFinishedGrace: Duration { timing.rowFinishedGrace }
    private let transport: (any TurnTransport)?
    private let localSeat: Int?
    private let timing: ClockTiming
    private var serverTime = ServerTime()
    private var awaitingResumeClock = false
    private var resumedAt: ContinuousClock.Instant?

    /// 잠깐 나간 동안 서버가 멈춘 시계를 옛 마감으로 쓰지 않는다.
    var acceptsInput: Bool {
        guard let clock else { return true } // 시간 제한 없는 이전 방·로컬 판
        guard isOnScreen, !awaitingResumeClock, serverTime.isSynchronized,
              let localSeat, clock.present.indices.contains(localSeat) else { return false }
        return clock.present[localSeat]
    }
    private var update: ClockUpdate?
    private var eventCount = 0
    private var currentSeat: Int?
    private var turnID = 0
    private var attemptedTurns: Set<Int> = []
    private var substituting = false
    private var ticked: Set<Date> = []
    private var listenTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var presenceChain: Task<Void, Never>?
    private var wakeTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var handOverTask: Task<Void, Never>?

    init(transport: (any TurnTransport)?, localSeat: Int?, timing: ClockTiming = .init()) {
        self.transport = transport; self.localSeat = localSeat; self.timing = timing
    }
    func start() {
        guard let transport, listenTask == nil else { return }
        listenTask = Task { [weak self] in
            for await update in transport.clock {
                guard !Task.isCancelled, let self else { return }
                self.receive(update)
            }
        }
    }
    func stop() {
        setOnScreen(false)
        listenTask?.cancel(); listenTask = nil
        wakeTask?.cancel(); wakeTask = nil
        tickTask?.cancel(); tickTask = nil
        handOverTask?.cancel(); handOverTask = nil
    }
    func setOnScreen(_ value: Bool) {
        guard transport != nil, value != isOnScreen else { return }
        isOnScreen = value
        if !value {
            awaitingResumeClock = true; resumedAt = nil
            // 연출·굴림 중 나간 차례는 미완료일 수 있다. 실행 중 중복은 substituting이,
            // 복귀 직후 재시도는 새 서버 표본이 막고, 완료한 수는 turnID가 바뀐다.
            if substituting { attemptedTurns.remove(turnID) }
        }
        else if awaitingResumeClock { resumedAt = .now }
        heartbeatTask?.cancel(); heartbeatTask = nil
        enqueuePresence(value && serverEnd == nil)
        if value, serverEnd == nil {
            heartbeatTask = Task { [weak self, timing] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: timing.heartbeat)
                    guard !Task.isCancelled, let self, self.isOnScreen, self.serverEnd == nil else { return }
                    self.enqueuePresence(true)
                }
            }
        }
        reschedule()
    }
    /// 내 좌석이 없는 관전 판은 서버 시계에 손대지 않는다. 접속 소식과 시계 재촉은 대국자만 보낸다.
    private var writesClock: Bool { localSeat != nil }

    private func enqueuePresence(_ value: Bool) {
        guard let transport, writesClock else { return }
        let previous = presenceChain
        presenceChain = Task { [weak self] in
            await previous?.value
            // 느린 요청 뒤에 쌓인 옛 heartbeat가 나감이나 종료를 되돌리지 않게 한다.
            if value {
                guard let self, self.isOnScreen, self.serverEnd == nil else { return }
            }
            await transport.reportPresence(value)
        }
    }
    func noteTurn(eventCount: Int, seat: Int?, turnID: Int) {
        self.eventCount = eventCount; self.currentSeat = seat; self.turnID = turnID
        reschedule()
    }
    private func receive(_ update: ClockUpdate) {
        guard serverEnd == nil else { return }
        if let now = update.serverNow {
            // 운영 전송은 단조 발신 시각을 준다. 대역 전송은 방금 흘린 표본을 쓴다.
            if awaitingResumeClock, isOnScreen, let resumedAt,
               (update.sentInstant ?? update.receivedInstant ?? .now) >= resumedAt {
                awaitingResumeClock = false
            }
            let received = update.receivedAt ?? Date()
            serverTime.observe(serverNow: now, sentAt: update.sentAt ?? received, receivedAt: received,
                               receivedInstant: update.receivedInstant ?? .now)
        }
        self.update = update; clock = update.clock
        if update.serverEnd == nil, update.status == "finished", !rowFinished {
            rowFinished = true
            onRowFinished?()
        }
        if let end = update.serverEnd {
            serverEnd = end
            transport?.cancelPendingSends()
            heartbeatTask?.cancel(); heartbeatTask = nil
            wakeTask?.cancel(); wakeTask = nil
            tickTask?.cancel(); tickTask = nil
            handOverTask?.cancel(); handOverTask = nil
            if isOnScreen { enqueuePresence(false) }
            onEnd?()
            return
        }
        reschedule()
        onClock?()
    }
    /// 서버 시각을 이 기기의 단조 시각으로 바꾼다. 서버 시각을 동기화하기 전이거나 복귀 뒤 새 시계를 기다리는 동안 nil이다.
    func serverInstant(for date: Date) -> ContinuousClock.Instant? {
        guard !awaitingResumeClock, serverTime.isSynchronized else { return nil }
        return serverTime.instant(for: date)
    }
    /// 3–4좌석 판의 여럿 가위바위보 마감. 서버 시각을 맞춘 뒤에만 있다.
    func openingDeadline() -> ContinuousClock.Instant? {
        guard serverEnd == nil, !awaitingResumeClock, serverTime.isSynchronized, let clock, clock.phase == .opening,
              let deadline = clock.deadline else { return nil }
        return serverTime.instant(for: deadline)
    }
    func turnCountdown(for seat: Int) -> OpeningSession.Countdown? {
        guard serverEnd == nil, !awaitingResumeClock, serverTime.isSynchronized, let clock, clock.phase == .play, clock.actors.contains(seat),
              clock.present.indices.contains(seat), clock.present[seat], let deadline = clock.deadline else { return nil }
        return .init(deadline: serverTime.instant(for: deadline), total: .milliseconds(clock.limitMs))
    }
    func awayCountdown(for seat: Int) -> OpeningSession.Countdown? {
        guard serverEnd == nil, !awaitingResumeClock, serverTime.isSynchronized, let clock, clock.actors.contains(seat), clock.present.indices.contains(seat),
              !clock.present[seat], let since = clock.awaySince[seat] else { return nil }
        let deadline = since.addingTimeInterval(Double(max(0, 300000 - clock.awayUsedMs[seat])) / 1000)
        return .init(deadline: serverTime.instant(for: deadline), total: .seconds(300))
    }
    /// 이 기기가 그 좌석의 놓친 차례를 대신 두는가.
    private func substitutes(_ seat: Int) -> Bool { substitutesFor?(seat) ?? (seat == localSeat) }

    private func reschedule() {
        if clock != nil { onInputAvailability?(serverEnd == nil && acceptsInput) }
        wakeTask?.cancel(); wakeTask = nil
        tickTask?.cancel(); tickTask = nil
        handOverTask?.cancel(); handOverTask = nil
        guard isOnScreen, serverEnd == nil, !awaitingResumeClock, serverTime.isSynchronized, let clock, let transport else { return }
        let countMatches = update?.eventCount.map { $0 == eventCount } ?? true
        if substitutesFor != nil, clock.phase == .play, let seat = localSeat, currentSeat == seat, !substitutes(seat),
           clock.actors == [seat], clock.present.indices.contains(seat), clock.present[seat], let deadline = clock.deadline,
           handedOverTurn != turnID {
            // 서버가 늦은 수를 제때로 받는 끝(1.5초)에 입력을 닫는다. 운전 기기는 그 뒤(2초)에야 대신 두기 시작한다.
            let original = clock.turnMissed ? deadline.addingTimeInterval(-Double(clock.limitMs) / 1000) : deadline
            let until = serverTime.instant(for: original) + .milliseconds(1500)
            let turn = turnID
            handOverTask = Task { [weak self] in
                try? await Task.sleep(until: until, clock: .continuous)
                guard !Task.isCancelled, let self, self.turnID == turn else { return }
                self.handedOverTurn = turn
            }
        }
        if !substituting, countMatches, clock.phase == .play, let seat = currentSeat, substitutes(seat),
           clock.actors == [seat], clock.present.indices.contains(seat), clock.present[seat], let deadline = clock.deadline,
           !attemptedTurns.contains(turnID), onSubstitute != nil {
            // 서버가 넘김을 센 갱신은 다음 마감을 가리킨다. 이미 지난 차례의 대신 두기는 미루지 않는다.
            let original = clock.turnMissed ? deadline.addingTimeInterval(-Double(clock.limitMs) / 1000) : deadline
            let until = serverTime.instant(for: original) + .seconds(2)
            let turn = turnID
            wakeTask = Task { [weak self] in
                try? await Task.sleep(until: until, clock: .continuous)
                guard !Task.isCancelled, let self, self.isOnScreen, self.serverEnd == nil, self.turnID == turn else { return }
                self.wakeTask = nil
                self.attemptedTurns.insert(turn)
                self.substituting = true
                // 이미 시작한 굴림은 착지를 마친다. 각 세션이 종료·다음 차례·나감을 다시 확인한다.
                await self.onSubstitute?(turn)
                self.substituting = false
                self.reschedule()
            }
        }
        var deadlines: [Date] = []
        if let deadline = clock.deadline, clock.phase == .opening || !clock.actors.contains(localSeat ?? -1) {
            deadlines.append(deadline)
        }
        for seat in clock.actors where !clock.present[seat] {
            if let since = clock.awaySince[seat] {
                deadlines.append(since.addingTimeInterval(Double(max(0, 300000 - clock.awayUsedMs[seat])) / 1000))
            }
        }
        if writesClock, let deadline = deadlines.filter({ !ticked.contains($0) }).min() {
            let until = serverTime.instant(for: deadline) + .seconds(2)
            tickTask = Task { [weak self] in
                try? await Task.sleep(until: until, clock: .continuous)
                guard !Task.isCancelled, let self, self.isOnScreen, self.serverEnd == nil else { return }
                self.ticked.insert(deadline)
                await transport.tick()
            }
        }
    }
}
