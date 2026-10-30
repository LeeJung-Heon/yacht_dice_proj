import Foundation

/// 이긴 사람의 점수에 곱하는 2배 배수.
public enum MatgoMultiplier: String, Codable, Equatable, Hashable, Sendable {
    case piBak, gwangBak, meongTta, shake, bomb, goBak
}

/// 끝난 판의 점수. `points = (base + goAdd) × goMultiplier × 2^multipliers.count × nagari`이고 돈은 points × 점당이다.
public struct MatgoResult: Codable, Equatable, Sendable {
    public var winner: Int
    /// 먹은 패 점수. 총통이면 10이다.
    public var base: Int
    /// 1고 +1, 2고부터 +2.
    public var goAdd: Int
    /// 3고부터 2·4·8배.
    public var goMultiplier: Int
    public var multipliers: [MatgoMultiplier]
    public var nagari: Int
    public var chongtong: Bool
    public var points: Int {
        (base + goAdd) * goMultiplier * (1 << multipliers.count) * nagari
    }
}

public extension Matgo {
    /// 끝난 판의 결과. 끝나지 않았으면 nil.
    static func result(_ state: State) -> MatgoResult? {
        guard case .finished(let winner, let chongtong) = state.phase else { return nil }
        if chongtong {
            return MatgoResult(winner: winner, base: 10, goAdd: 0, goMultiplier: 1, multipliers: [],
                               nagari: state.nagari, chongtong: true)
        }
        return stopPreview(state, seat: winner)
    }

    /// `seat`가 지금 스톱하면 받을 결과. 고·스톱 시트의 금액에 쓴다.
    static func stopPreview(_ state: State, seat: Int) -> MatgoResult {
        let mine = score(state, seat: seat)
        let theirs = score(state, seat: 1 - seat)
        var multipliers: [MatgoMultiplier] = []
        if mine.pi > 0 && theirs.piCount <= 7 { multipliers.append(.piBak) }
        if mine.gwang > 0 && theirs.gwangCount == 0 { multipliers.append(.gwangBak) }
        if mine.yeolCount >= 7 { multipliers.append(.meongTta) }
        multipliers += Array(repeating: .shake, count: state.shakes[seat])
        multipliers += Array(repeating: .bomb, count: state.bombs[seat])
        if state.goCount[1 - seat] > 0 { multipliers.append(.goBak) }
        let go = state.goCount[seat]
        return MatgoResult(winner: seat, base: mine.total, goAdd: min(go, 2), goMultiplier: go >= 3 ? 1 << (go - 2) : 1,
                           multipliers: multipliers, nagari: state.nagari, chongtong: false)
    }
}
