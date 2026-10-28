import GameCore

struct MultiOpeningSeat: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let avatarStyle: Int
    let isBot: Bool
    let isMe: Bool
    var thrown: Bool
    var hand: Hand?
    var out: Bool
}

/// 규칙 판정 없이 이미 정해진 상태만 표시한다. 좌석 번호가 증가하는 쪽을 시계 방향으로 본다.
struct MultiOpeningPresentation: Equatable, Sendable {
    enum RedoReason: Equatable, Sendable { case allSame, allThree }
    enum Phase: Equatable, Sendable {
        case throwing(round: Int)
        case reveal(round: Int)
        case redo(RedoReason)
        case narrowed(winners: [Int])
        case choosingDirection(chooser: Int)
        case decided(order: [Int])
    }
    var seats: [MultiOpeningSeat]
    var phase: Phase
    var remainingMs: Int?

    /// 배열의 저장 순서나 내 좌석 번호와 무관하게 같은 탁자 방향을 유지한다.
    func orderedSeats(startingAt id: Int, clockwise: Bool = true) -> [MultiOpeningSeat] {
        let sorted = seats.sorted { $0.id < $1.id }
        guard let start = sorted.firstIndex(where: { $0.id == id }) else { return [] }
        return sorted.indices.map { step in
            sorted[(start + (clockwise ? step : -step) + sorted.count) % sorted.count]
        }
    }
}
