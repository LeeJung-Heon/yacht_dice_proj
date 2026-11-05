import GameCore

/// 판과 자세히 보기에서 같은 족보 순서로 먹은 패를 읽는다.
enum MatgoCapturedGroup: Int, CaseIterable, Identifiable {
    case gwang, yeol, tti, pi

    var id: Int { rawValue }
    var title: String { ["광", "열끗", "띠", "피"][rawValue] }

    func cards(in captured: MatgoTableModel.Captured) -> [HwatuCard] {
        let cards = switch self {
        case .gwang: captured.gwang
        case .yeol: captured.yeol
        case .tti: captured.tti
        case .pi: captured.pi
        }
        return cards.sorted {
            let left = order($0, gukjinAsPi: captured.gukjinAsPi)
            let right = order($1, gukjinAsPi: captured.gukjinAsPi)
            return left == right ? $0.id < $1.id : left < right
        }
    }

    private func order(_ card: HwatuCard, gukjinAsPi: Bool) -> Int {
        switch self {
        case .gwang: card.month
        case .yeol: (card.isGodoriBird ? 0 : 20) + card.month
        case .tti:
            switch card.dan {
            case .hong: card.month
            case .cheong: 20 + card.month
            case .cho: 40 + card.month
            case nil: 60 + card.month
            }
        case .pi: (card.kind == .ssangpi || card.isGukjin && gukjinAsPi ? 0 : 20) + card.month
        }
    }
}
