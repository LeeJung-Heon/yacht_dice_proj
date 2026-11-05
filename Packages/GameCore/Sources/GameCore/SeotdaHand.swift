import Foundation

/// 섯다 특수패. 판정에서 남의 족보를 잡거나(암행어사·땡잡이) 재경기를 부르고(구사·멍텅구리구사), 그러지 못하면 밑 족보의 끗으로 센다.
public enum SeotdaSpecial: String, Codable, Sendable {
    case amhaengeosa, ttaengjabi, gusa, meongteongguriGusa
}

/// 두 장의 섯다 족보. `step`은 28단계 사다리의 자리(1이 가장 높다)이고 특수패는 밑 족보의 자리를 든다.
public struct SeotdaHand: Codable, Equatable, Hashable, Sendable {
    public let cards: [HwatuCard]
    public let step: Int
    public let name: String
    public let special: SeotdaSpecial?

    public struct LadderStep: Equatable, Sendable {
        public let step: Int
        public let name: String
    }

    /// 28단계의 대표 이름. 족보 안내의 사다리가 쓴다.
    public static let ladder: [LadderStep] = {
        var steps = [LadderStep(step: 1, name: "38광땡"), LadderStep(step: 2, name: "18·13광땡"), LadderStep(step: 3, name: "장땡")]
        for month in stride(from: 9, through: 1, by: -1) { steps.append(LadderStep(step: 13 - month, name: "\(month)땡")) }
        for (offset, name) in named.map(\.name).enumerated() { steps.append(LadderStep(step: 13 + offset, name: name)) }
        steps.append(LadderStep(step: 19, name: "갑오"))
        for kkeut in stride(from: 8, through: 1, by: -1) { steps.append(LadderStep(step: 28 - kkeut, name: "\(kkeut)끗")) }
        steps.append(LadderStep(step: 28, name: "망통"))
        return steps
    }()

    /// 이름패는 높은 순서로 알리·독사·구삥·장삥·장사·세륙이다.
    private static let named: [(months: Set<Int>, name: String)] = [
        ([1, 2], "알리"), ([1, 4], "독사"), ([1, 9], "구삥"), ([1, 10], "장삥"), ([4, 10], "장사"), ([4, 6], "세륙")
    ]

    public static func evaluate(_ a: HwatuCard, _ b: HwatuCard) -> SeotdaHand {
        let cards = [a, b].sorted { Seotda.deck.firstIndex(of: $0) ?? 0 < Seotda.deck.firstIndex(of: $1) ?? 0 }
        let (step, baseName) = base(cards[0], cards[1])
        let special = specialKind(cards[0], cards[1])
        return SeotdaHand(cards: cards, step: step, name: special.map(\.displayName) ?? baseName, special: special)
    }

    private static func base(_ a: HwatuCard, _ b: HwatuCard) -> (Int, String) {
        let months: Set<Int> = [a.month, b.month]
        if a.kind == .gwang, b.kind == .gwang {
            if months == [3, 8] { return (1, "38광땡") }
            return (2, months == [1, 8] ? "18광땡" : "13광땡")
        }
        if a.month == b.month { return a.month == 10 ? (3, "장땡") : (13 - a.month, "\(a.month)땡") }
        if let index = named.firstIndex(where: { $0.months == months }) { return (13 + index, named[index].name) }
        let kkeut = (a.month + b.month) % 10
        if kkeut == 9 { return (19, "갑오") }
        if kkeut == 0 { return (28, "망통") }
        return (28 - kkeut, "\(kkeut)끗")
    }

    private static func specialKind(_ a: HwatuCard, _ b: HwatuCard) -> SeotdaSpecial? {
        let pair: Set<HwatuCard> = [a, b]
        if pair == [.m04Yeol, .m07Yeol] { return .amhaengeosa }
        if pair == [.m03Gwang, .m07Yeol] { return .ttaengjabi }
        if pair == [.m04Yeol, .m09Yeol] { return .meongteongguriGusa }
        if Set([a.month, b.month]) == [4, 9] { return .gusa }
        return nil
    }
}

public extension SeotdaSpecial {
    var displayName: String {
        switch self {
        case .amhaengeosa: "암행어사"
        case .ttaengjabi: "땡잡이"
        case .gusa: "구사"
        case .meongteongguriGusa: "멍텅구리구사"
        }
    }
}
