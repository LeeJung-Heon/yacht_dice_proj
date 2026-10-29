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

    /// 화살표 기호 대신 몇 번째 사람인지 읽는다. 표시용 이름은 줄이거나 바꾸지 않는다.
    func spokenOrder(_ order: [Int]) -> String {
        let names = order.compactMap { id in seats.first { $0.id == id }?.name }
        return zip(["첫 번째", "두 번째", "세 번째", "네 번째"], names)
            .map { "\($0) \($1)" }.joined(separator: ", ")
    }

    /// 시간 갱신이나 손 고르는 중에는 끼어들지 않고, 판정과 확정 순서만 알린다.
    var announcement: String? {
        switch phase {
        case .redo(.allSame): "모두 같은 손이라 다시 낸다"
        case .redo(.allThree): "세 손이 다 나와 다시 낸다"
        case .narrowed: "이긴 사람끼리 다시 낸다"
        case .decided(let order): "차례 순서, " + spokenOrder(order)
        default: nil
        }
    }

    /// 배열의 저장 순서나 내 좌석 번호와 무관하게 같은 탁자 방향을 유지한다.
    func orderedSeats(startingAt id: Int, clockwise: Bool = true) -> [MultiOpeningSeat] {
        let sorted = seats.sorted { $0.id < $1.id }
        guard let start = sorted.firstIndex(where: { $0.id == id }) else { return [] }
        return sorted.indices.map { step in
            sorted[(start + (clockwise ? step : -step) + sorted.count) % sorted.count]
        }
    }
}
