import SwiftUI
import Observation
import GameCore

struct MatgoFlight: Identifiable {
    var card: HwatuCard
    var source: String
    var fallback: String
    var destination: String
    var flips = false
    var id: String { card.id }
}

/// 규칙 계산 없이 사건에 적힌 패의 자리만 바꾼다. 점수와 물음은 묶음이 끝난 뒤 원본 모형을 받는다.
enum MatgoMotionFrame {
    static func flights(_ event: MatgoTableModel.Event, target: MatgoTableModel) -> [MatgoFlight] {
        switch event {
        case .played(let seat, let cards):
            return cards.map { .init(card: $0, source: "card.\($0.id)", fallback: seat == target.mySeat ? "hand" : "opponentHand", destination: "floor.\($0.month)") }
        case .flipped(_, let card):
            return [.init(card: card, source: "deck", fallback: "deck", destination: "floor.\(card.month)", flips: true)]
        case .captured(let seat, let cards):
            return cards.map { .init(card: $0, source: "card.\($0.id)", fallback: "floor.\($0.month)", destination: pile($0, seat: seat, target: target)) }
        case .stolePi(let from, let card):
            return [.init(card: card, source: pile(card, seat: from, target: target), fallback: "deck", destination: pile(card, seat: 1 - from, target: target))]
        default: return []
        }
    }

    static func apply(_ event: MatgoTableModel.Event, to model: inout MatgoTableModel, target: MatgoTableModel) {
        switch event {
        case .played(let seat, let cards):
            if seat != model.mySeat { model.opponentHandCount = max(0, model.opponentHandCount - cards.count) }
            for card in cards { remove(card, from: &model); addFloor(card, to: &model) }
        case .flipped(_, let card):
            model.deckCount = max(0, model.deckCount - 1)
            remove(card, from: &model); addFloor(card, to: &model)
        case .captured(let seat, let cards):
            for card in cards { remove(card, from: &model); addCaptured(card, seat: seat, to: &model, target: target) }
        case .stolePi(let from, let card):
            remove(card, from: &model); addCaptured(card, seat: 1 - from, to: &model, target: target)
        case .ppeok:
            for index in model.floor.indices {
                model.floor[index].isPpeok = target.floor.first { $0.month == model.floor[index].month }?.isPpeok ?? false
            }
        default: break
        }
    }

    /// 처음 받은 모형에 사건이 있으면 공개된 사건만 역으로 풀어 출발 자리를 복원한다.
    static func rewind(_ target: MatgoTableModel, events: [MatgoTableModel.Event]) -> MatgoTableModel {
        var model = target
        for event in events.reversed() {
            switch event {
            case .captured(_, let cards):
                for card in cards { remove(card, from: &model); addFloor(card, to: &model) }
            case .flipped(_, let card):
                remove(card, from: &model); model.deckCount += 1
            case .played(let seat, let cards):
                for card in cards {
                    remove(card, from: &model)
                    if seat == model.mySeat { model.hand.append(.init(card: card, matchesFloor: model.floor.contains { $0.month == card.month })) }
                }
                if seat != model.mySeat { model.opponentHandCount += cards.count }
            case .stolePi(let from, let card):
                remove(card, from: &model); addCaptured(card, seat: from, to: &model, target: target)
            default: break
            }
        }
        return model
    }

    private static func pile(_ card: HwatuCard, seat: Int, target: MatgoTableModel) -> String {
        let captured = seat == target.mySeat ? target.me.captured : target.opponent.captured
        let index = captured.pi.contains(card) ? 3 : card.kind == .gwang ? 0 : card.kind == .yeol ? 1 : card.kind == .tti ? 2 : 3
        return "pile.\(seat == target.mySeat ? "me" : "opponent").\(index)"
    }

    private static func remove(_ card: HwatuCard, from model: inout MatgoTableModel) {
        model.hand.removeAll { $0.card == card }
        for index in model.floor.indices { model.floor[index].cards.removeAll { $0 == card } }
        for mine in [true, false] {
            var captured = mine ? model.me.captured : model.opponent.captured
            captured.gwang.removeAll { $0 == card }; captured.yeol.removeAll { $0 == card }
            captured.tti.removeAll { $0 == card }; captured.pi.removeAll { $0 == card }
            recount(&captured)
            if mine { model.me.captured = captured } else { model.opponent.captured = captured }
        }
    }

    private static func addFloor(_ card: HwatuCard, to model: inout MatgoTableModel) {
        if let index = model.floor.firstIndex(where: { $0.month == card.month }) { model.floor[index].cards.append(card) }
        else { model.floor.append(.init(month: card.month, cards: [card])); model.floor.sort { $0.month < $1.month } }
    }

    private static func addCaptured(_ card: HwatuCard, seat: Int, to model: inout MatgoTableModel, target: MatgoTableModel) {
        var captured = seat == model.mySeat ? model.me.captured : model.opponent.captured
        switch pile(card, seat: seat, target: target).last {
        case "0": captured.gwang.append(card)
        case "1": captured.yeol.append(card)
        case "2": captured.tti.append(card)
        default: captured.pi.append(card)
        }
        recount(&captured)
        if seat == model.mySeat { model.me.captured = captured } else { model.opponent.captured = captured }
    }

    private static func recount(_ captured: inout MatgoTableModel.Captured) {
        captured.piCount = captured.pi.reduce(0) { $0 + ($1.kind == .ssangpi || $1.isGukjin ? 2 : 1) }
    }
}

@MainActor @Observable
final class MatgoPlayback {
    private(set) var model: MatgoTableModel
    private(set) var flights: [MatgoFlight] = []
    private(set) var hiddenCards: Set<HwatuCard> = []
    private(set) var badge: MatgoEventPresentation?
    private(set) var isPlaying = false
    private(set) var landed = false
    private(set) var faceUp = false
    private var lastEvents: [MatgoTableModel.Event]?
    private var queue: [Job] = []
    private var task: Task<Void, Never>?
    private var generation = 0
    private let onEvent: (MatgoTableModel.Event) -> Void
    private let onImpact: (MatgoTableModel.Event) -> Void
    private let onResult: (MatgoTableModel.Result) -> Void
    private var hasResult = false

    private struct Job {
        var target: MatgoTableModel
        var events: [MatgoTableModel.Event]
        var reduced: Bool
        var hold: Bool
        var speed: Double
    }

    init(model: MatgoTableModel, onEvent: @escaping (MatgoTableModel.Event) -> Void = { _ in },
         onImpact: @escaping (MatgoTableModel.Event) -> Void = { _ in },
         onResult: @escaping (MatgoTableModel.Result) -> Void = { _ in }) {
        self.model = model
        self.onEvent = onEvent
        self.onImpact = onImpact
        self.onResult = onResult
    }

    func receive(_ target: MatgoTableModel, reduced: Bool, hold: Bool = false, speed: Double = 1) {
        var events = target.events
        if target.result?.winner == nil, target.result != nil,
           !events.contains(where: { if case .nagari = $0 { true } else { false } }) {
            events.append(.nagari(multiplier: max(2, target.nagariMultiplier)))
        }
        let fresh = events == lastEvents ? [] : events
        if lastEvents == nil, !fresh.isEmpty { model = MatgoMotionFrame.rewind(target, events: fresh) }
        lastEvents = events
        if fresh.isEmpty, !isPlaying { model = target; badge = nil; publishResult(target.result); return }
        queue.append(.init(target: target, events: fresh, reduced: reduced, hold: hold, speed: speed))
        guard !isPlaying else { return }
        isPlaying = true
        generation += 1
        let run = generation
        task = Task { [weak self] in
            guard let self else { return }
            await self.drain(run: run)
        }
    }

    func cancel() {
        generation += 1
        task?.cancel(); task = nil; queue = []
        flights = []; hiddenCards = []; badge = nil; isPlaying = false
    }

    func waitUntilIdle() async { await task?.value }

    private func drain(run: Int) async {
        guard run == generation else { return }
        do {
            while !queue.isEmpty {
                let job = queue.removeFirst()
                model.prompt = .none; model.result = nil
                let hasMotion = job.events.contains { event in
                    switch event { case .played, .flipped, .captured: true; default: false }
                }
                // 아직 비어 있는 도착 월도 자리를 예약해 한 묶음 안에서 고리가 흔들리지 않게 한다.
                for flight in job.events.flatMap({ MatgoMotionFrame.flights($0, target: job.target) }) {
                    if !model.floor.contains(where: { $0.month == flight.card.month }) {
                        model.floor.append(.init(month: flight.card.month, cards: []))
                    }
                }
                model.floor.sort { $0.month < $1.month }
                for (index, event) in job.events.enumerated() {
                    try Task.checkCancellation()
                    let paths = MatgoMotionFrame.flights(event, target: job.target)
                    var soundedAtLanding = false
                    var announced = false
                    let stolen: Bool = { if case .stolePi = event { true } else { false } }()
                    if paths.isEmpty || stolen {
                        if !stolen || badge == nil {
                            let next = job.events.dropFirst(index + 1).first
                            let paired = next.map { if case .stolePi = $0 { true } else { false } } ?? false
                            badge = MatgoEventPresentation.make([event] + (paired ? [next!] : []), mySeat: model.mySeat).first
                            if let badge {
                                AccessibilityNotification.Announcement(badge.spoken).post()
                                announced = true
                            }
                        }
                    } else { badge = nil }
                    if !paths.isEmpty, !job.reduced {
                        var transaction = Transaction(); transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            flights = paths; hiddenCards = Set(paths.map(\.card)); landed = false; faceUp = false
                        }
                        // 첫 프레임을 출발 위치에서 그린 뒤 이동을 시작한다.
                        try await pause(0.04)
                        let duration = (stolen || paths.first?.destination.hasPrefix("pile.") == true ? 0.32 : 0.26) * job.speed
                        withAnimation(.timingCurve(0.2, 0.75, 0.25, 1, duration: duration)) { landed = true }
                        try await pause(duration)
                        if paths.contains(where: \.flips) {
                            // 소리는 착지에 맞추고, 사건 반영 알림은 앞면 전환과 비행 정리 뒤에 유지한다.
                            onImpact(event)
                            soundedAtLanding = true
                            withAnimation(.timingCurve(0.45, 0, 0.25, 1, duration: 0.24 * job.speed)) { faceUp = true }
                            try await pause(0.24 * job.speed)
                        }
                    }
                    var transaction = Transaction(); transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        MatgoMotionFrame.apply(event, to: &model, target: job.target)
                        flights = []; hiddenCards = []
                    }
                    if !soundedAtLanding { onImpact(event) }
                    onEvent(event)
                    if badge != nil {
                        if job.hold { break }
                        if paths.isEmpty || announced { try await pause(hasMotion ? 0.65 : 2.8) }
                    } else if !job.reduced { try await pause(0.14 * job.speed) }
                }
                model = job.target
                publishResult(job.target.result)
                if !job.hold { badge = nil }
            }
        } catch {
            guard run == generation else { return }
            flights = []; hiddenCards = []; badge = nil
        }
        guard run == generation else { return }
        isPlaying = false
        task = nil
    }

    /// 정산 금액만 갱신되어도 결과를 반복하지 않고, 새 판이 오면 다시 알릴 수 있게 한다.
    private func publishResult(_ result: MatgoTableModel.Result?) {
        let first = !hasResult
        hasResult = result != nil
        if first, let result { onResult(result) }
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }
}

struct MatgoAnchors: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func matgoAnchor(_ name: String) -> some View {
        anchorPreference(key: MatgoAnchors.self, value: .bounds) { [name: $0] }
    }
}

private struct MatgoMovingCardsKey: EnvironmentKey { static let defaultValue: Set<HwatuCard> = [] }
extension EnvironmentValues {
    var matgoMovingCards: Set<HwatuCard> {
        get { self[MatgoMovingCardsKey.self] }
        set { self[MatgoMovingCardsKey.self] = newValue }
    }
}

struct MatgoFlightFace: View, Animatable {
    let card: HwatuCard
    nonisolated var reveal: Double
    nonisolated var animatableData: Double { get { reveal } set { reveal = newValue } }
    var body: some View {
        MatgoCardFace(card: reveal >= 0.5 ? card : nil)
            .rotation3DEffect(.degrees(reveal < 0.5 ? reveal * 180 : (reveal - 1) * 180), axis: (x: 0, y: 1, z: 0))
    }
}
