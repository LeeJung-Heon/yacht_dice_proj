import Foundation

/// 점수가 나는 족보.
public enum MatgoSetKind: String, Codable, Equatable, Sendable { case hongdan, cheongdan, chodan, godori }

/// 먹은 패 한 묶음의 점수(고 가산·배수 전).
public struct MatgoScore: Equatable, Sendable {
    public var gwang = 0, yeol = 0, tti = 0, pi = 0, godori = 0, dan = 0
    public var gwangCount = 0, yeolCount = 0, ttiCount = 0
    /// 쌍피(쌍피로 쓴 국진 포함)를 두 장으로 센 피 수.
    public var piCount = 0
    public var sets: [MatgoSetKind] = []
    public var total: Int { gwang + yeol + tti + pi + godori + dan }

    /// 국진(9월 열끗)은 `gukjinAsPi`면 쌍피로만, 아니면 열끗으로만 센다.
    public static func score(_ cards: [HwatuCard], gukjinAsPi: Bool) -> MatgoScore {
        var s = MatgoScore()
        let gwangs = cards.filter { $0.kind == .gwang }
        s.gwangCount = gwangs.count
        switch gwangs.count {
        case 3: s.gwang = gwangs.contains(where: \.isBiGwang) ? 2 : 3
        case 4: s.gwang = 4
        case 5...: s.gwang = 15
        default: break
        }
        let yeols = cards.filter { $0.kind == .yeol && !($0.isGukjin && gukjinAsPi) }
        s.yeolCount = yeols.count
        s.yeol = max(0, yeols.count - 4)
        let ttis = cards.filter { $0.kind == .tti }
        s.ttiCount = ttis.count
        s.tti = max(0, ttis.count - 4)
        s.piCount = cards.reduce(0) { count, card in
            switch card.kind {
            case .pi: count + 1
            case .ssangpi: count + 2
            case .yeol where card.isGukjin && gukjinAsPi: count + 2
            default: count
            }
        }
        s.pi = max(0, s.piCount - 9)
        for (kind, dan) in [(MatgoSetKind.hongdan, HwatuCard.Dan.hong), (.cheongdan, .cheong), (.chodan, .cho)]
        where ttis.filter({ $0.dan == dan }).count == 3 {
            s.dan += 3
            s.sets.append(kind)
        }
        if yeols.filter(\.isGodoriBird).count == 3 {
            s.godori = 5
            s.sets.append(.godori)
        }
        return s
    }
}
