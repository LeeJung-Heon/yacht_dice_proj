import SwiftUI
import Observation
import GameCore

/// 사건이 도착한 순서를 지킨다. 다음 판의 패와 공개한 옛 패는 서로 다른 수명으로 가진다.
@MainActor @Observable
final class SeotdaPlayback {
    enum Cue: Equatable {
        case idle, ante, deal(Int), bet(Int), pause, reveal(Int), winner(Int), catchHand(Int)
        case sweep(Int), vanished(Int), refunded(Int, Int), rematch, stoodUp(Int), result
    }

    private(set) var model: SeotdaTableModel
    private(set) var showdown: SeotdaTableModel.Showdown?
    private(set) var revealedSeats: Set<Int> = []
    private(set) var cue: Cue = .idle
    private(set) var winner: Int?
    private(set) var isPlaying = false
    private(set) var moving = false
    private(set) var reduceMotion = false
    private(set) var betAmount = 0
    private(set) var dealOrder: [Int] = []
    private var explicitRevealOrder: [Int]?
    private var lastReceived: SeotdaTableModel?
    private var queue: [Job] = []
    private var task: Task<Void, Never>?
    private var generation = 0
    private let onSound: (SeotdaSound) -> Void
    private let onPresented: () -> Void

    private struct Job {
        var target: SeotdaTableModel
        var speed: Double
        var hold: Bool
    }

    init(model: SeotdaTableModel, onSound: @escaping (SeotdaSound) -> Void = { SeotdaSounds.play($0) },
         onPresented: @escaping () -> Void = {}) {
        self.model = Self.rewind(model)
        self.onSound = onSound
        self.onPresented = onPresented
    }

    func receive(_ target: SeotdaTableModel, reduced: Bool, speed: Double = 1, hold: Bool = false) {
        reduceMotion = reduced
        if let lastReceived, Self.identity(lastReceived) == Self.identity(target) {
            self.lastReceived = target
            if !isPlaying { model = target }
            return
        }
        if lastReceived == nil { model = Self.rewind(target) }
        lastReceived = target
        queue.append(.init(target: target, speed: speed, hold: hold))
        guard !isPlaying else { return }
        isPlaying = true
        generation += 1
        let run = generation
        task = Task { [weak self] in await self?.drain(run: run) }
    }

    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
        queue = []
        isPlaying = false
        moving = false
        cue = .idle
        showdown = nil
        revealedSeats = []
        // 같은 화면이 다시 나타나면 미완료 사건을 처음부터 재생한다.
        lastReceived = nil
    }

    func waitUntilIdle() async { await task?.value }

    private static func identity(_ model: SeotdaTableModel) -> SeotdaTableModel {
        var value = model
        value.result = nil
        // 접속과 정산 정보, 좌석 보유금만 새로 와도 지난 사건을 다시 재생하지 않는다.
        value.online = nil
        for index in value.seats.indices { value.seats[index].money = nil }
        // 입력 잠금(서버 시각 맞추기, 수를 보내는 중)이 풀리거나 걸려 단추만 켜지고 꺼진 것도 같은 판이다.
        // 온라인 판을 열면 잠긴 모형이 먼저 오므로, 이것을 다른 판으로 보면 나누기를 두 번 재생한다.
        for index in value.buttons.indices { value.buttons[index].isEnabled = false }
        return value
    }

    private func drain(run: Int) async {
        guard run == generation, !Task.isCancelled else { return }
        do {
            while !queue.isEmpty {
                guard run == generation else { return }
                try Task.checkCancellation()
                let job = queue.removeFirst()
                explicitRevealOrder = nil
                model.result = nil
                model.buttons = model.buttons.map { var b = $0; b.isEnabled = false; return b }
                for (eventIndex, event) in job.target.events.enumerated() {
                    try Task.checkCancellation()
                    betAmount = 0
                    switch event {
                    case .ante(let seats, let amount):
                        clearShowdown()
                        dealOrder = []
                        model.handNumber = job.target.handNumber
                        model.myCards = []; model.myHand = nil; model.round = 1
                        model.pot = amount * seats.count
                        for index in model.seats.indices {
                            let seated = seats.contains(model.seats[index].seat)
                            model.seats[index].cardCount = 0
                            model.seats[index].isAlive = seated
                            model.seats[index].bet = seated ? amount : 0
                            model.seats[index].isTurn = false
                            if seated { model.seats[index].chips -= amount }
                        }
                        cue = .ante
                    case .dealt(let seat):
                        if !dealOrder.contains(seat) { dealOrder.append(seat) }
                        changeSeat(seat) { $0.cardCount += 1 }
                        if seat == model.mySeat { model.myCards = Array(job.target.myCards.prefix(seatValue(seat)?.cardCount ?? 0)) }
                        model.myHand = model.myCards.count == 2 ? job.target.myHand : nil
                        cue = .deal(seat)
                    case .bet(let seat, let move, let amount):
                        betAmount = amount
                        changeSeat(seat) { s in
                            s.chips -= amount; s.bet += amount; s.isTurn = false
                            if move == .die { s.isAlive = false }
                        }
                        model.pot += amount
                        cue = .bet(seat)
                    case .secondRound:
                        model.round = 2
                        cue = .pause
                    case .showdown(let cards, let outcome):
                        cue = .pause
                        onSound(.tension)
                        try await pause(0.38 * job.speed)
                        // 공개 안내는 승자 지급액을 읽고, 가운데 칩은 정산 사건에서 옮긴다.
                        showdown = .init(hands: cards.mapValues { .evaluate($0[0], $0[1]) }, outcome: outcome,
                                         pot: showdownPot(after: eventIndex, in: job.target.events))
                        for index in model.seats.indices {
                            let seat = model.seats[index].seat
                            model.seats[index].revealed = cards[seat]
                            model.seats[index].hand = showdown?.hands[seat]
                            model.seats[index].cardCount = cards[seat]?.count ?? model.seats[index].cardCount
                            model.seats[index].isTurn = false
                            model.seats[index].isAlive = cards[seat] != nil
                            if cards[seat] != nil { model.seats[index].isSeated = true }
                        }
                        let order = (explicitRevealOrder ?? job.target.revealOrder ?? revealOrder(Array(cards.keys))).filter { cards[$0] != nil }
                        for seat in order {
                            cue = .reveal(seat)
                            onSound(.flip)
                            animate(0.22 * job.speed) { self.revealedSeats.insert(seat) }
                            try await pause(0.22 * job.speed)
                            if let hand = showdown?.hands[seat] { onSound(SeotdaSounds.reveal(hand)) }
                            try await pause(0.24 * job.speed)
                        }
                        if case .win(let seat, let caught) = outcome {
                            animate(0.25 * job.speed) { self.winner = seat }
                            cue = caught == nil ? .winner(seat) : .catchHand(seat)
                        }
                    case .uncontested(let seat):
                        clearShowdown()
                        for index in model.seats.indices {
                            model.seats[index].isAlive = model.seats[index].seat == seat
                            model.seats[index].isTurn = false
                        }
                        winner = seat
                        cue = .winner(seat)
                    case .won(let seat, _):
                        winner = seat
                        cue = .sweep(seat)
                    case .rematch:
                        cue = .rematch
                    case .stoodUp(let seat):
                        changeSeat(seat) { $0.isSeated = false; $0.isAlive = false }
                        cue = .stoodUp(seat)
                    case .matchOver:
                        cue = .result
                    case .reveal(let order):
                        explicitRevealOrder = order
                        continue
                    case .vanished(let amount):
                        cue = .vanished(amount)
                    case .refunded(let seat, let amount):
                        cue = .refunded(seat, amount)
                    }
                    if let sound = SeotdaSounds.sound(for: event, mySeat: job.target.mySeat) { onSound(sound) }
                    moving = false
                    try await pause(0.02 * job.speed)
                    animate(0.30 * job.speed) { self.moving = true }
                    switch event {
                    case .won(let seat, let pot):
                        try await pause(0.5 * job.speed)
                        changeSeat(seat) { $0.chips += pot }
                        model.pot = max(0, model.pot - pot)
                        try await pause((job.hold ? 120 : 1.0) * job.speed)
                    case .vanished(let amount):
                        try await pause(0.5 * job.speed)
                        model.pot = max(0, model.pot - amount)
                        try await pause(0.15 * job.speed)
                    case .refunded(let seat, let amount):
                        try await pause(0.5 * job.speed)
                        changeSeat(seat) { $0.chips += amount }
                        model.pot = max(0, model.pot - amount)
                        try await pause(0.15 * job.speed)
                    case .rematch:
                        try await pause((job.hold ? 120 : 1.0) * job.speed)
                        clearShowdown()
                        dealOrder = []
                        model.myCards = []; model.myHand = nil
                        for index in model.seats.indices { model.seats[index].cardCount = 0 }
                    case .showdown: try await pause(0.38 * job.speed)
                    case .ante, .dealt, .bet: try await pause(0.32 * job.speed)
                    default: try await pause(0.13 * job.speed)
                    }
                }
                try Task.checkCancellation()
                clearShowdown()
                if let latest = lastReceived, Self.identity(latest) == Self.identity(job.target) { model = latest }
                else { model = job.target }
                cue = .idle
                moving = false
                // 세션이 이 알림에서 바로 다음 모형을 보내도 대기열에 이어 담는다.
                onPresented()
            }
        } catch { }
        guard generation == run else { return }
        isPlaying = false
        task = nil
    }

    private func showdownPot(after index: Int, in events: [Seotda.Event]) -> Int {
        for event in events.dropFirst(index + 1) {
            switch event {
            case .won(_, let pot): return pot
            case .rematch, .ante, .reveal, .showdown: return model.pot
            default: break
            }
        }
        return model.pot
    }

    private func revealOrder(_ seats: [Int]) -> [Int] {
        let known = dealOrder.filter { seats.contains($0) }
        if !known.isEmpty { return known + seats.sorted().filter { !known.contains($0) } }
        // 나누기를 보지 못한 화면(이어 하기·고정 장면)은 지금 판의 선부터 좌석 번호가 느는 쪽(컴퓨터 판의 시계 방향)으로 편다.
        let sorted = seats.sorted()
        guard let dealer = model.seats.first(where: \.isDealer)?.seat else { return sorted }
        return sorted.filter { $0 >= dealer } + sorted.filter { $0 < dealer }
    }

    private func clearShowdown() {
        showdown = nil; revealedSeats = []; winner = nil
        for index in model.seats.indices { model.seats[index].revealed = nil; model.seats[index].hand = nil }
    }

    private func seatValue(_ seat: Int) -> SeotdaTableModel.Seat? { model.seats.first { $0.seat == seat } }
    private func changeSeat(_ seat: Int, _ change: (inout SeotdaTableModel.Seat) -> Void) {
        if let index = model.seats.firstIndex(where: { $0.seat == seat }) { change(&model.seats[index]) }
    }
    private func animate(_ duration: Double, _ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: duration), change)
    }
    private func pause(_ seconds: Double) async throws {
        if seconds > 0 { try await Task.sleep(for: .seconds(seconds)) }
        else { try Task.checkCancellation() }
    }

    /// 처음 열린 화면은 공개 사건만 역으로 풀어 돈과 장수를 복원한다. 숨긴 패를 추측하지 않는다.
    private static func rewind(_ target: SeotdaTableModel) -> SeotdaTableModel {
        var model = target
        model.result = nil
        for event in target.events.reversed() {
            switch event {
            case .ante(let seats, let amount):
                for index in model.seats.indices where seats.contains(model.seats[index].seat) {
                    model.seats[index].chips += amount
                    model.seats[index].bet = max(0, model.seats[index].bet - amount)
                }
                model.pot = max(0, model.pot - seats.count * amount)
            case .stoodUp(let seat):
                if let i = model.seats.firstIndex(where: { $0.seat == seat }) { model.seats[i].isSeated = true }
            case .dealt(let seat):
                if let i = model.seats.firstIndex(where: { $0.seat == seat }) { model.seats[i].cardCount = max(0, model.seats[i].cardCount - 1) }
            case .won(let seat, let pot):
                if let i = model.seats.firstIndex(where: { $0.seat == seat }) { model.seats[i].chips -= pot }
                model.pot += pot
            case .vanished(let amount):
                model.pot += amount
            case .refunded(let seat, let amount):
                if let i = model.seats.firstIndex(where: { $0.seat == seat }) { model.seats[i].chips -= amount }
                model.pot += amount
            case .bet(let seat, let move, let amount):
                if let i = model.seats.firstIndex(where: { $0.seat == seat }) {
                    model.seats[i].chips += amount
                    model.seats[i].bet = max(0, model.seats[i].bet - amount)
                    if move == .die { model.seats[i].isAlive = true }
                }
                model.pot = max(0, model.pot - amount)
            default: break
            }
        }
        model.myCards = Array(target.myCards.prefix(model.seats.first { $0.seat == model.mySeat }?.cardCount ?? 0))
        model.myHand = model.myCards.count == 2 ? target.myHand : nil
        for index in model.seats.indices { model.seats[index].revealed = nil; model.seats[index].hand = nil }
        return model
    }
}
