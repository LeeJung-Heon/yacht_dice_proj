@testable import GameCore

/// 맞고 시험용 판. 손패·바닥·더미 앞부분을 정하고 나머지 패는 더미 뒤에 붙인다.
enum MatgoFixture {
    /// `lastDraws`면 남은 패를 더미가 아니라 상대(좌석 1)의 먹은 패에 넣어, 더미가 `draws`에서 끝나게 한다.
    static func state(h0: [HwatuCard], h1: [HwatuCard], floor: [HwatuCard], draws: [HwatuCard],
                      captured0: [HwatuCard] = [], captured1: [HwatuCard] = [], turn: Int = 0,
                      lastDraws: Bool = false) -> Matgo.State {
        let used = h0 + h1 + floor + draws + captured0 + captured1
        precondition(Set(used).count == used.count, "겹친 패")
        let rest = HwatuCard.allCases.filter { !used.contains($0) }
        var s = Matgo.State(dealer: 0, hands: [h0, h1], floor: floor, deck: lastDraws ? draws : draws + rest, rng: 1)
        s.captured = [captured0, lastDraws ? captured1 + rest : captured1]
        s.turn = turn
        return s
    }

    /// 손패·바닥·더미·먹은 패를 합쳐 48장이 한 번씩만 있는지 본다.
    static func isWhole(_ s: Matgo.State) -> Bool {
        let all = s.hands.flatMap { $0 } + s.floor + s.deck + s.captured.flatMap { $0 } + (s.pending?.held ?? [])
        return all.count == 48 && Set(all).count == 48
    }

    /// 수를 두고 장수 불변식을 본다.
    static func play(_ s: Matgo.State, _ moves: Matgo.Move...) -> Matgo.State {
        var s = s
        for move in moves {
            precondition(Matgo.canApply(move, to: s), "둘 수 없는 수 \(move) — 단계 \(s.phase)")
            s = Matgo.apply(move, to: s)
            precondition(isWhole(s), "장수가 48이 아니다 — \(move)")
        }
        return s
    }
}
