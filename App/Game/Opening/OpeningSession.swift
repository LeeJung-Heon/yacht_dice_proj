import Foundation
import GameCore
import Observation

/// 손은 둘 다 낸 뒤에만 phase로 내보낸다. 좌석은 승패와 관계없이 그대로다.
@MainActor
@Observable
final class OpeningSession {
    enum Mode {
        case online(localSeat: Int, transport: any TurnTransport)
        case passAndPlay
        case computer(seat: Int, forcedHand: Hand?, forcedChoice: Bool?)
    }
    enum Phase: Equatable {
        case picking(round: Int)
        case handoff(nextSeat: Int)
        case revealed(round: Int, hands: [Hand], winner: Int?)
        case choosing(winner: Int)
        case decided(Opening)
    }
    struct Countdown: Equatable {
        let deadline: ContinuousClock.Instant
        let total: Duration
    }

    let seatNames: [String]
    let mode: Mode
    private let timing: OpeningTiming
    private(set) var phase: Phase = .picking(round: 1)
    private(set) var thrown = [false, false]
    private(set) var countdown: Countdown?
    var opponentPresent = false { didSet { if isOnline { updateOnlineClock() } } }
    var onError: (@MainActor (String) -> Void)?
    private var onlineActive = true
    private var onlineStatus: OpeningStatus?
    private var revealedRound = 0
    private var requestInFlight = false
    private var statusTask: Task<Void, Never>?
    private var requestTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var clockRemaining: Duration?
    var onDecided: (@MainActor (Opening) -> Void)?
    private var hands: [Hand?] = [nil, nil]
    private var round = 1
    private var running = false
    private var clockTask: Task<Void, Never>?
    private var actionTask: Task<Void, Never>?

    init(seatNames: [String], mode: Mode, timing: OpeningTiming = .standard) {
        precondition(seatNames.count == 2)
        self.seatNames = seatNames; self.mode = mode; self.timing = timing
    }

    private var isOnline: Bool { if case .online = mode { true } else { false } }
    var isPassAndPlay: Bool { if case .passAndPlay = mode { true } else { false } }
    var localSeat: Int? {
        if case .computer(let seat, _, _) = mode { return 1 - seat }
        if case .online(let seat, _) = mode { return seat }
        return nil
    }
    var pickingSeat: Int? {
        guard running, !requestInFlight, case .picking = phase,
              !isOnline || (onlineActive && onlineStatus != nil) else { return nil }
        if let seat = localSeat { return thrown[seat] ? nil : seat }
        return thrown.firstIndex(of: false)
    }
    var choosingHere: Bool {
        guard running, !requestInFlight, !isOnline || onlineActive, case .choosing(let winner) = phase else { return false }
        return localSeat == nil || localSeat == winner
    }
    /// 고르기로 넘어간 뒤에도 두 말풍선은 공개된 손을 유지한다.
    var revealedHands: [Hand]? {
        switch phase {
        case .revealed(_, let hands, _): return hands
        case .choosing: return hands.compactMap { $0 }
        default: return nil
        }
    }

    func setOnlineActive(_ value: Bool) {
        guard isOnline, onlineActive != value else { return }
        onlineActive = value
        updateOnlineClock()
    }

    func start() {
        guard !running else { return }
        if case .decided = phase { return }
        running = true
        if case .online(_, let transport) = mode {
            statusTask = Task { [weak self] in
                for await status in transport.openingStatus {
                    guard !Task.isCancelled, let self else { return }
                    self.receive(status)
                }
            }
            refreshTask = Task { await transport.refresh() }
        } else { preparePicking() }
    }

    func pick(_ hand: Hand) {
        guard let seat = pickingSeat else { return }
        if case .online(_, let transport) = mode {
            request { try await transport.throwHand(hand) }
            return
        }
        cancelTasks()
        hands[seat] = hand; thrown[seat] = true
        if thrown.allSatisfy({ $0 }) { reveal(); return }
        switch mode {
        case .online: break
        case .passAndPlay: phase = .handoff(nextSeat: 1)
        case .computer(let seat, let forced, _):
            actionTask = delayed(.seconds(Double.random(in: timing.computerThinking))) { session in
                session.hands[seat] = forced ?? Hand.allCases.randomElement()!
                session.thrown[seat] = true
                session.reveal()
            }
        }
    }

    func acknowledgeHandoff() {
        guard running, case .handoff = phase else { return }
        phase = .picking(round: round)
        preparePicking()
    }

    func choose(first: Bool) {
        guard choosingHere else { return }
        if case .online(_, let transport) = mode {
            request { try await transport.chooseFirst(first) }
        } else { decide(first: first) }
    }

    /// 로그 재생에서 먼저 결정이 왔을 때도 화면의 마지막 단계와 접근성 알림을 맞춘다.
    func resolve(_ value: Opening) {
        cancelTasks()
        phase = .decided(value)
    }

    func stop() {
        running = false; cancelTasks()
        statusTask?.cancel(); statusTask = nil
        requestTask?.cancel(); requestTask = nil; requestInFlight = false
        refreshTask?.cancel(); refreshTask = nil
    }

    private func request(_ operation: @escaping @Sendable () async throws -> OpeningStatus) {
        requestInFlight = true
        updateOnlineClock()
        requestTask = Task { [weak self] in
            do {
                let status = try await operation()
                guard !Task.isCancelled, let self, self.running else { return }
                self.requestInFlight = false
                self.receive(status)
                self.updateOnlineClock()
            } catch {
                guard !Task.isCancelled, let self, self.running else { return }
                self.requestInFlight = false
                self.onError?(error.localizedDescription)
                // 만료된 0초 시계를 다시 걸면 통신 오류 때 RPC를 쉬지 않고 반복한다.
                self.clockRemaining = nil
                self.updateOnlineClock()
            }
        }
    }

    private func receive(_ status: OpeningStatus) {
        guard running, status.thrown.count == 2,
              onlineStatus.map({ !status.isOlder(than: $0) }) ?? true else { return }
        if case .decided = phase { return }
        if onlineStatus == nil, let last = status.last, last.round < status.round {
            revealedRound = last.round // 복원 때 지난 비김을 다시 펼치지 않는다.
        }
        onlineStatus = status; round = status.round; thrown = status.thrown
        if let value = status.decision {
            resolve(value); onDecided?(value)
            return
        }
        if let last = status.last, last.round > revealedRound {
            let shown = last.hands.compactMap(Hand.init(rawValue:))
            guard shown.count == 2 else { return }
            revealedRound = last.round
            cancelTasks(); clockRemaining = nil
            hands = shown.map { $0 }
            phase = .revealed(round: last.round, hands: shown, winner: Hand.winner(shown[0], shown[1]))
            actionTask = delayed(status.winner == nil ? timing.tie : timing.reveal) { $0.showOnlinePhase() }
        } else if case .revealed = phase {
            // 비긴 뒤 다음 손이 빨리 와도 펼치기 시간을 끝낸 다음 마지막 서버 상태로 간다.
        } else { showOnlinePhase() }
    }

    private func showOnlinePhase() {
        guard let status = onlineStatus else { return }
        let next: Phase = status.winner.map { .choosing(winner: $0) } ?? .picking(round: status.round)
        if next != phase {
            cancelTasks(); clockRemaining = nil
            phase = next
            if status.winner == nil { hands = [nil, nil] }
        }
        updateOnlineClock()
    }

    private func updateOnlineClock() {
        guard isOnline else { return }
        let eligible = running && (pickingSeat != nil || choosingHere)
        guard eligible else {
            if let countdown { clockRemaining = max(.zero, countdown.deadline - .now) }
            clockTask?.cancel(); clockTask = nil; countdown = nil
            return
        }
        guard countdown == nil else { return }
        let duration = clockRemaining ?? (choosingHere ? timing.choose : timing.pick)
        armClock(duration) { session in
            session.clockRemaining = nil
            if session.choosingHere { session.choose(first: true) }
            else { session.pick(Hand.allCases.randomElement()!) }
        }
        if let countdown {
            self.countdown = Countdown(deadline: countdown.deadline, total: choosingHere ? timing.choose : timing.pick)
        }
    }

    private func preparePicking() {
        guard pickingSeat != nil else { return }
        armClock(timing.pick) { $0.pick(Hand.allCases.randomElement()!) }
    }

    private func reveal() {
        cancelTasks()
        let revealed = hands.compactMap { $0 }
        guard revealed.count == 2 else { return }
        let winner = Hand.winner(revealed[0], revealed[1])
        phase = .revealed(round: round, hands: revealed, winner: winner)
        actionTask = delayed(winner == nil ? timing.tie : timing.reveal) { session in
            session.cancelTasks()
            if let winner {
                session.phase = .choosing(winner: winner)
                session.armClock(session.timing.choose) { $0.decide(first: true) }
                if case .computer(let seat, _, let choice) = session.mode, seat == winner {
                    session.actionTask = session.delayed(.seconds(Double.random(in: session.timing.computerThinking))) {
                        $0.decide(first: choice ?? Bool.random())
                    }
                }
            } else {
                session.round += 1
                session.hands = [nil, nil]; session.thrown = [false, false]
                session.phase = .picking(round: session.round)
                session.preparePicking()
            }
        }
    }

    private func decide(first: Bool) {
        guard running, case .choosing(let winner) = phase else { return }
        cancelTasks()
        let opening = Opening(firstSeat: first ? winner : 1 - winner, seed: .random(in: .min ... .max))
        phase = .decided(opening)
        onDecided?(opening)
    }

    private func armClock(_ duration: Duration, action: @escaping @MainActor (OpeningSession) -> Void) {
        guard timing.timeoutsEnabled else { return }
        countdown = Countdown(deadline: .now + duration, total: duration)
        clockTask = delayed(duration, action: action)
    }

    private func delayed(_ duration: Duration, action: @escaping @MainActor (OpeningSession) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            do { try await Task.sleep(for: duration) } catch { return }
            guard let self, self.running, !Task.isCancelled else { return }
            action(self)
        }
    }

    private func cancelTasks() {
        clockTask?.cancel(); clockTask = nil
        actionTask?.cancel(); actionTask = nil
        countdown = nil
    }
}
