import Foundation
import GameCore
import Observation

/// 손은 둘 다 낸 뒤에만 phase로 내보낸다. 좌석은 승패와 관계없이 그대로다.
@MainActor
@Observable
final class OpeningSession {
    enum Mode {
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

    var isPassAndPlay: Bool { if case .passAndPlay = mode { true } else { false } }
    var localSeat: Int? {
        if case .computer(let seat, _, _) = mode { return 1 - seat }
        return nil
    }
    var pickingSeat: Int? {
        guard running, case .picking = phase else { return nil }
        if let seat = localSeat { return thrown[seat] ? nil : seat }
        return thrown.firstIndex(of: false)
    }
    var choosingHere: Bool {
        guard running, case .choosing(let winner) = phase else { return false }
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

    func start() {
        guard !running else { return }
        if case .decided = phase { return }
        running = true
        preparePicking()
    }

    func pick(_ hand: Hand) {
        guard let seat = pickingSeat else { return }
        cancelTasks()
        hands[seat] = hand; thrown[seat] = true
        if thrown.allSatisfy({ $0 }) { reveal(); return }
        switch mode {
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
        decide(first: first)
    }

    func stop() { running = false; cancelTasks() }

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
