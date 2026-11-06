import Foundation
import GameCore

/// 섯다 족보 안내(시안 A: 28단계 전체 사다리)의 내용. 판 위 "족보" 단추와 메뉴가 여는 시트가 그린다.
/// 줄마다 예시 두 장을 엔진으로 판정한 값이 그 줄의 단계·이름과 같음을 시험이 묶는다.
enum SeotdaGuide {
    struct Row: Identifiable, Equatable, Sendable {
        let step: Int
        let name: String
        let cards: [HwatuCard]
        var id: Int { step }
    }

    struct SpecialRow: Identifiable, Equatable, Sendable {
        let special: SeotdaSpecial
        let name: String
        let cards: [HwatuCard]
        /// 짧은 한 줄. 무엇을 잡는지, 언제 다시 치는지.
        let detail: String
        /// 효과가 나는 상대 패의 예와 효과가 없는 상대 패의 예.
        let worksAgainst: [HwatuCard]
        let failsAgainst: [HwatuCard]
        var id: String { special.rawValue }
    }

    private static let examples: [Int: [HwatuCard]] = [
        1: [.m03Gwang, .m08Gwang], 2: [.m01Gwang, .m08Gwang], 3: [.m10Yeol, .m10Cheongdan],
        4: [.m09Yeol, .m09Cheongdan], 5: [.m08Gwang, .m08Pi1], 6: [.m07Yeol, .m07Chodan], 7: [.m06Yeol, .m06Cheongdan],
        8: [.m05Yeol, .m05Chodan], 9: [.m04Yeol, .m04Chodan], 10: [.m03Gwang, .m03Hongdan], 11: [.m02Yeol, .m02Hongdan],
        12: [.m01Gwang, .m01Hongdan], 13: [.m01Gwang, .m02Yeol], 14: [.m01Gwang, .m04Yeol], 15: [.m01Gwang, .m09Yeol],
        16: [.m01Gwang, .m10Yeol], 17: [.m04Chodan, .m10Yeol], 18: [.m04Chodan, .m06Yeol], 19: [.m02Yeol, .m07Chodan],
        20: [.m03Hongdan, .m05Yeol], 21: [.m02Yeol, .m05Chodan], 22: [.m02Hongdan, .m04Chodan], 23: [.m02Yeol, .m03Hongdan],
        24: [.m01Hongdan, .m03Gwang], 25: [.m05Yeol, .m08Pi1], 26: [.m05Chodan, .m07Yeol], 27: [.m03Hongdan, .m08Gwang],
        28: [.m02Hongdan, .m08Pi1]
    ]

    static let ladder: [Row] = SeotdaHand.ladder.map { Row(step: $0.step, name: $0.name, cards: examples[$0.step] ?? []) }

    static let specials: [SpecialRow] = [
        SpecialRow(special: .amhaengeosa, name: "암행어사", cards: [.m04Yeol, .m07Yeol], detail: "18·13광땡을 잡는다. 아니면 1끗.",
                   worksAgainst: [.m01Gwang, .m08Gwang], failsAgainst: [.m03Gwang, .m08Gwang]),
        SpecialRow(special: .ttaengjabi, name: "땡잡이", cards: [.m03Gwang, .m07Yeol], detail: "1–9땡을 잡는다. 아니면 망통.",
                   worksAgainst: [.m09Yeol, .m09Cheongdan], failsAgainst: [.m10Yeol, .m10Cheongdan]),
        SpecialRow(special: .gusa, name: "구사", cards: [.m04Chodan, .m09Cheongdan], detail: "남이 모두 알리 이하면 다시 친다. 아니면 3끗.",
                   worksAgainst: [.m01Gwang, .m02Yeol], failsAgainst: [.m01Gwang, .m01Hongdan]),
        SpecialRow(special: .meongteongguriGusa, name: "멍텅구리구사", cards: [.m04Yeol, .m09Yeol],
                   detail: "남이 모두 9땡 이하면 다시 친다. 아니면 3끗.",
                   worksAgainst: [.m08Gwang, .m08Pi1], failsAgainst: [.m10Yeol, .m10Cheongdan])
    ]

    static func position(of hand: SeotdaHand) -> Int { hand.step }

    /// 첫 패 한 장으로 될 수 있는 족보들. 남은 19장과의 쌍을 엔진으로 판정해 단계·이름·특수패가 같은 것끼리 장수로 묶고
    /// 단계 순(1이 가장 높다), 같은 단계는 이름 순으로 둔다. 남의 패는 모르므로 덱의 나머지를 모두 센다.
    static func outcomes(first: HwatuCard) -> [SeotdaOutcome] {
        var counts: [SeotdaOutcome: Int] = [:]
        for other in Seotda.deck where other != first {
            let hand = SeotdaHand.evaluate(first, other)
            counts[SeotdaOutcome(step: hand.step, name: hand.name, special: hand.special, count: 0), default: 0] += 1
        }
        return counts.map { key, count in var outcome = key; outcome.count = count; return outcome }
            .sorted { ($0.step, $0.name) < ($1.step, $1.name) }
    }
}

/// 첫 패 한 장으로 될 수 있는 족보 하나: 28단계의 자리, 이름, 특수패, 그 족보가 되는 남은 패 수.
struct SeotdaOutcome: Hashable, Sendable {
    var step: Int
    var name: String
    var special: SeotdaSpecial?
    var count: Int
}
