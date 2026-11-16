import GameCore

/// 배열의 마지막 패가 맨 위에 놓인다.
struct MatgoFloorCycle {
    private var cardsByMonth: [Int: [HwatuCard]] = [:]
    private var offsets: [Int: Int] = [:]

    mutating func sync(_ cards: [Int: [HwatuCard]]) {
        offsets = offsets.filter { cards[$0.key] != nil && cards[$0.key] == cardsByMonth[$0.key] }
        cardsByMonth = cards
    }

    mutating func advance(month: Int, by step: Int) {
        guard let cards = cardsByMonth[month], cards.count > 1 else { return }
        offsets[month] = ((offsets[month] ?? 0) + step % cards.count + cards.count) % cards.count
    }

    func order(_ cards: [HwatuCard], month: Int) -> [HwatuCard] {
        Self.order(cards, tick: cardsByMonth[month] == cards ? offsets[month] ?? 0 : 0)
    }

    static func order(_ cards: [HwatuCard], tick: Int) -> [HwatuCard] {
        guard cards.count > 1 else { return cards }
        let shift = (tick % cards.count + cards.count) % cards.count
        let split = cards.count - shift
        return Array(cards[split...]) + Array(cards[..<split])
    }
}
