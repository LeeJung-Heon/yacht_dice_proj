import GameCore

/// 배열의 마지막 패가 맨 위에 놓인다.
enum MatgoFloorCycle {
    static func order(_ cards: [HwatuCard], tick: Int) -> [HwatuCard] {
        guard cards.count > 1 else { return cards }
        let shift = (tick % cards.count + cards.count) % cards.count
        let split = cards.count - shift
        return Array(cards[split...]) + Array(cards[..<split])
    }
}
