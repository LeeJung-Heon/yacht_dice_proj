import Foundation
import GameCore
import Observation

/// 3–4좌석 요트 판의 선공 가위바위보. 판정은 서버(`group_rps_settle`)가 하고, 이 세션은 서버의 공개 상태를
/// 화면 모형(`MultiOpeningPresentation`)으로 바꾸며 내 손과 방향 고르기를 서버에 보낸다.
@MainActor
@Observable
final class MultiOpeningSession {
    let seats: [GroupSeat]
    let localSeat: Int?
    private(set) var status: OpeningStatus
    private(set) var error: String?
    private(set) var busy = false
    /// 직전 손과 다시 내는 까닭을 보이고 있는 판. 잠깐 뒤 비워 손을 고르게 한다.
    private(set) var revealingRound: Int?
    /// 서버 시계의 이번 판 마감. 판 세션이 서버 시각에 맞춰 채운다.
    @ObservationIgnored var deadline: (() -> ContinuousClock.Instant?)?
    @ObservationIgnored private let transport: any TurnTransport
    @ObservationIgnored private let revealDuration: Duration
    @ObservationIgnored private var listenTask: Task<Void, Never>?
    @ObservationIgnored private var revealTask: Task<Void, Never>?

    init(seats: [GroupSeat], localSeat: Int?, transport: any TurnTransport, initial: OpeningStatus,
         revealDuration: Duration = OpeningTiming.standard.reveal) {
        self.seats = seats
        self.localSeat = localSeat
        self.transport = transport
        self.status = initial
        self.revealDuration = revealDuration
    }

    /// 화면 모형. 다시 내는 판은 직전 손을 `revealDuration` 동안만 보이고 그 뒤 손을 내는 중으로 돌아가 손 단추를 띄운다
    /// (서버 마감은 판이 열릴 때부터 흐르므로 오래 막지 않는다). 남은 시간은 서버 시계의 마감에서 채운다.
    var presentation: MultiOpeningPresentation {
        var presentation = Self.presentation(for: status, seats: seats, localSeat: localSeat,
                                             revealing: revealingRound == status.round)
        if let deadline = deadline?() {
            presentation.remainingMs = max(0, Int((deadline - .now) / .milliseconds(1)))
        }
        return presentation
    }

    /// 선공과 방향이 정해졌는가.
    var isDecided: Bool { status.firstSeat != nil }

    /// 내가 이번 판에 내야 하고 아직 내지 않았다.
    var canThrow: Bool {
        guard let localSeat, !busy, status.chooser == nil, status.firstSeat == nil else { return false }
        return (status.active ?? []).contains(localSeat) && status.thrown.indices.contains(localSeat) && !status.thrown[localSeat]
    }

    /// 마지막에 남은 내가 방향을 골라야 한다.
    var canChoose: Bool { !busy && status.firstSeat == nil && status.chooser != nil && status.chooser == localSeat }

    /// 서버의 새 상태를 듣는다. 늦게 온 옛 상태는 받지 않는다.
    func start() {
        listenTask?.cancel()
        listenTask = Task { [weak self, transport] in
            for await next in transport.openingStatus {
                guard let self else { return }
                self.receive(next)
            }
        }
    }

    func stop() {
        listenTask?.cancel(); listenTask = nil
        revealTask?.cancel(); revealTask = nil
    }

    func receive(_ next: OpeningStatus) {
        guard OpeningStatusChannel.accepts(next, after: status) || next == status else { return }
        let newRound = next.round > status.round
        status = next
        if newRound, next.firstSeat == nil, next.chooser == nil, next.lastHands != nil { reveal(round: next.round) }
    }

    private func reveal(round: Int) {
        revealTask?.cancel()
        revealingRound = round
        let duration = revealDuration
        revealTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self, self.revealingRound == round else { return }
            self.revealingRound = nil
        }
    }

    func throwHand(_ hand: Hand) async {
        guard canThrow else { return }
        await send { try await self.transport.throwHand(hand) }
    }

    func choose(clockwise: Bool) async {
        guard canChoose else { return }
        await send { try await self.transport.chooseDirection(clockwise) }
    }

    private func send(_ work: () async throws -> OpeningStatus) async {
        busy = true
        defer { busy = false }
        do {
            let next = try await work()
            error = nil
            receive(next)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// 서버 공개 상태를 화면 모형으로 바꾼다. 판이 바뀐 직후 사람이 아직 아무도 내지 않았고 `revealing`이면 직전 손과 까닭을
    /// 보인다(컴퓨터는 판이 열리자마자 내므로 사람만 본다). 방향을 고를 때는 늘 직전 손을 보인다.
    static func presentation(for status: OpeningStatus, seats: [GroupSeat], localSeat: Int?,
                             revealing: Bool = true) -> MultiOpeningPresentation {
        let active = status.active ?? Array(seats.indices)
        let isBot = { (seat: Int) in seats.first { $0.seat == seat }?.bot != nil }
        let humanThrown = active.contains { !isBot($0) && status.thrown.indices.contains($0) && status.thrown[$0] }
        let showsLast = status.firstSeat == nil && status.lastHands != nil
            && (status.chooser != nil || (status.round > 1 && !humanThrown && revealing))
        let phase: MultiOpeningPresentation.Phase
        if let first = status.firstSeat {
            let order = seats.map(\.seat).sorted()
            let start = order.firstIndex(of: first) ?? 0
            let step = (status.direction ?? 1) == -1 ? -1 : 1
            phase = .decided(order: order.indices.map { order[(start + step * $0 + order.count * 4) % order.count] })
        } else if let chooser = status.chooser {
            phase = .choosingDirection(chooser: chooser)
        } else if showsLast, let redo = status.redo {
            phase = .redo(redo == "allSame" ? .allSame : .allThree)
        } else if showsLast {
            phase = .narrowed(winners: active)
        } else {
            phase = .throwing(round: status.round)
        }
        let decided = status.firstSeat != nil
        let presented = seats.sorted { $0.seat < $1.seat }.map { seat in
            let index = seat.seat
            let hand = showsLast ? status.lastHands?[safe: index].flatMap { $0 }.flatMap(Hand.init(rawValue:)) : nil
            return MultiOpeningSeat(
                id: index, name: seat.name, avatarStyle: seat.avatarStyle ?? index, isBot: seat.bot != nil,
                isMe: index == localSeat,
                thrown: !showsLast && active.contains(index) && status.thrown.indices.contains(index) && status.thrown[index],
                hand: hand, out: !decided && !active.contains(index))
        }
        return MultiOpeningPresentation(seats: presented, phase: phase, remainingMs: nil)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
