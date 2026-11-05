import Foundation

public enum SeotdaRematchReason: String, Codable, Sendable {
    case gusa, tie
}

/// 남은 사람이 함께 편 패의 판정. 이긴 좌석(잡은 특수패가 있으면 함께)이나, 공개한 모두의 재경기다.
public enum SeotdaShowdown: Codable, Equatable, Sendable {
    case win(seat: Int, caught: SeotdaSpecial?)
    case rematch(seats: [Int], reason: SeotdaRematchReason)

    /// 판정 순서: 가장 높은 보통 족보 → 암행어사(18·13광땡)·땡잡이(1–9땡) 잡기 → 구사·멍텅구리구사 재경기 → 단계 비교(같으면 재경기).
    public static func resolve(_ hands: [Int: SeotdaHand]) -> SeotdaShowdown {
        let seats = hands.keys.sorted()
        guard let best = hands.values.map(\.step).min() else { return .rematch(seats: seats, reason: .tie) }
        if best == 2, let seat = seats.first(where: { hands[$0]?.special == .amhaengeosa }) {
            return .win(seat: seat, caught: .amhaengeosa)
        }
        if (4...12).contains(best), let seat = seats.first(where: { hands[$0]?.special == .ttaengjabi }) {
            return .win(seat: seat, caught: .ttaengjabi)
        }
        for seat in seats {
            guard let special = hands[seat]?.special, special == .gusa || special == .meongteongguriGusa else { continue }
            let others = seats.filter { $0 != seat }.compactMap { hands[$0]?.step }.min() ?? 28
            if others >= (special == .gusa ? 13 : 4) { return .rematch(seats: seats, reason: .gusa) }
        }
        let top = seats.filter { hands[$0]?.step == best }
        return top.count == 1 ? .win(seat: top[0], caught: nil) : .rematch(seats: seats, reason: .tie)
    }
}
