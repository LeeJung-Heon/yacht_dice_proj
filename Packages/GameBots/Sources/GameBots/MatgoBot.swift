import GameCore

/// 맞고 컴퓨터. 상대 손패와 더미 순서는 보지 않고, 자기 손패·바닥·먹은 패·흔들어 보인 패·더미 장수만 본다.
/// 쉬움은 무작위, 보통은 이번 수로 얻는 가치를 탐욕으로, 어려움은 보통에 상대가 가져갈 위험·상대 족보 막기를 더하고 고를 거의 부르지 않는다.
/// 맞고는 운이 커서 어려움이 보통을 크게 앞서지 못한다(표본 탐색도 오차 안이었다, 19a 진행 기록의 Ruling).
public enum MatgoBot {
    public static func move(for state: Matgo.State, level: BotLevel, using random: inout some RandomNumberGenerator) -> Matgo.Move {
        let moves = Matgo.legalMoves(state)
        guard let seat = Matgo.currentSeat(state), let fallback = moves.first else { return .stop }
        let view = View(state, seat: seat)
        switch state.phase {
        case .chongtong:
            return .chongtong(win: true)
        case .goStop:
            return goOrStop(view, level: level, using: &random)
        case .gukjin:
            return .gukjin(asPi: gukjinAsPi(view, level: level, using: &random))
        case .chooseFloor(_, _, let options):
            if level == .easy { return .choose(options.randomElement(using: &random)!) }
            return .choose(options.max { take($0, view, level) < take($1, view, level) }!)
        case .play:
            if level == .easy { return moves.randomElement(using: &random)! }
            let scored = moves.map { ($0, value($0, view, level)) }
            let top = scored.map(\.1).max()!
            let best = scored.filter { $0.1 >= top - 0.001 }.map(\.0)
            return best.randomElement(using: &random) ?? fallback
        case .finished:
            return fallback
        }
    }

    /// 봇이 보는 판.
    struct View {
        let seat: Int
        let hand: [HwatuCard]
        let floor: [HwatuCard]
        let mine: [HwatuCard]
        let theirs: [HwatuCard]
        let myGukjinPi: Bool
        let theirGukjinPi: Bool
        let deckCount: Int
        let theirHandCount: Int
        let myGo: Int
        let theirGo: Int
        let ppeok: [Int]
        /// 상대 손패나 더미에 있을 수 있는 패(흔들어 보인 패는 상대 손에 있다고 안다).
        let unknown: [HwatuCard]
        let theirShown: [HwatuCard]

        init(_ s: Matgo.State, seat: Int) {
            self.seat = seat
            hand = s.hands[seat]
            floor = s.floor
            mine = s.captured[seat]
            theirs = s.captured[1 - seat]
            myGukjinPi = s.gukjinAsPi[seat]
            theirGukjinPi = s.gukjinAsPi[1 - seat]
            deckCount = s.deck.count
            theirHandCount = s.hands[1 - seat].count
            myGo = s.goCount[seat]
            theirGo = s.goCount[1 - seat]
            ppeok = s.ppeok
            theirShown = s.shown[1 - seat]
            let seen = Set(hand + floor + mine + theirs + s.shown[1 - seat] + (s.pending?.held ?? []))
            unknown = HwatuCard.allCases.filter { !seen.contains($0) }
        }
    }

    // MARK: 가치

    /// 먹은 패 묶음의 가치: 실제 점수에 족보 진척을 더한다.
    static func worth(_ cards: [HwatuCard], gukjinPi: Bool, against other: [HwatuCard]) -> Double {
        let s = MatgoScore.score(cards, gukjinAsPi: gukjinPi)
        var w = Double(s.total) * 4
        w += Double(s.gwangCount) * (s.gwangCount >= 2 ? 2.2 : 1.6)
        w += Double(s.yeolCount) * 0.8 + Double(s.ttiCount) * 0.8 + Double(s.piCount) * 0.55
        let birds = cards.filter(\.isGodoriBird).count
        if !other.contains(where: \.isGodoriBird) { w += Double(birds * birds) * 0.7 }
        for dan in [HwatuCard.Dan.hong, .cheong, .cho] where !other.contains(where: { $0.dan == dan }) {
            let n = cards.filter { $0.dan == dan }.count
            w += Double(n * n) * 0.6
        }
        return w
    }

    static func gain(_ cards: [HwatuCard], to base: [HwatuCard], gukjinPi: Bool, against other: [HwatuCard]) -> Double {
        worth(base + cards, gukjinPi: gukjinPi, against: other) - worth(base, gukjinPi: gukjinPi, against: other)
    }

    /// 이 수로 바로 가져오는 패(뒤집을 패는 모르므로 넣지 않는다)와 상대 피 가져오기.
    static func value(_ move: Matgo.Move, _ v: View, _ level: BotLevel) -> Double {
        var taken: [HwatuCard] = []
        var steals = 0
        var left: [HwatuCard] = []
        var bonus = 0.0
        switch move {
        case .play(let card, let shake):
            let matches = v.floor.filter { $0.month == card.month }
            switch matches.count {
            case 0: left = [card]
            case 1: taken = [card, matches[0]]
            case 2:
                let pick = matches.max { take($0, v, level) < take($1, v, level) }!
                taken = [card, pick]
                left = matches.filter { $0 != pick }
            default:
                taken = matches + [card]
                if v.ppeok.contains(card.month) { steals = 1 }
            }
            // 흔들기는 이길 때 2배이므로 판이 이어질수록 이득이다.
            if shake { bonus += 3 }
            // 같은 월 석 장을 쥐고 있으면 한 장씩 흘리기보다 아껴 두는 편이 낫다.
            if v.hand.filter({ $0.month == card.month }).count >= 3 && matches.isEmpty && !shake { bonus -= 1.5 }
        case .bomb(let month):
            taken = v.hand.filter { $0.month == month } + v.floor.filter { $0.month == month }
            steals = 1
            bonus += 4
        default:
            return 0
        }
        var score = gain(taken, to: v.mine, gukjinPi: v.myGukjinPi, against: v.theirs) + Double(steals) * 1.2
        score += bonus
        if level == .hard {
            // 바닥에 남기는 패를 상대가 짝지어 가져갈 위험.
            for card in left { score -= risk(card, v) }
            // 상대 족보에 들어갈 패를 가져오면 그만큼 막는다.
            score += taken.reduce(0) { $0 + gain([$1], to: v.theirs, gukjinPi: v.theirGukjinPi, against: v.mine) * 0.35 }
        }
        return score
    }

    /// 바닥에서 이 패를 가져올 때의 가치(바닥 두 장 고르기).
    static func take(_ card: HwatuCard, _ v: View, _ level: BotLevel) -> Double {
        var w = gain([card], to: v.mine, gukjinPi: v.myGukjinPi, against: v.theirs)
        if level == .hard { w += gain([card], to: v.theirs, gukjinPi: v.theirGukjinPi, against: v.mine) * 0.5 }
        return w
    }

    /// 바닥에 둔 패를 상대가 가져갈 때 상대가 얻는 가치 × 상대가 같은 월을 쥐었을 가능성.
    static func risk(_ card: HwatuCard, _ v: View) -> Double {
        let sameMonth = v.unknown.filter { $0.month == card.month }.count
            + v.theirShown.filter { $0.month == card.month }.count
        guard sameMonth > 0, !v.unknown.isEmpty else { return 0 }
        let chance = min(1, Double(sameMonth) * Double(max(v.theirHandCount, 1)) / Double(v.unknown.count + v.theirShown.count))
        return gain([card], to: v.theirs, gukjinPi: v.theirGukjinPi, against: v.mine) * chance
    }

    // MARK: 물음

    static func gukjinAsPi(_ v: View, level: BotLevel, using random: inout some RandomNumberGenerator) -> Bool {
        if level == .easy { return Bool.random(using: &random) }
        let asPi = worth(v.mine, gukjinPi: true, against: v.theirs)
        let asYeol = worth(v.mine, gukjinPi: false, against: v.theirs)
        return asPi > asYeol
    }

    static func goOrStop(_ v: View, level: BotLevel, using random: inout some RandomNumberGenerator) -> Matgo.Move {
        let theirScore = MatgoScore.score(v.theirs, gukjinAsPi: v.theirGukjinPi).total
        switch level {
        case .easy:
            return Bool.random(using: &random) ? .go : .stop
        case .normal:
            return v.myGo == 0 && theirScore <= 3 && v.deckCount >= 8 ? .go : .stop
        case .hard:
            // 이기는 것만 보므로 고를 부르지 않는다. 다만 상대가 막 시작했고 더미가 넉넉하면 한 번은 부른다.
            return v.myGo == 0 && theirScore == 0 && threat(v) == 0 && v.deckCount >= 12 ? .go : .stop
        }
    }

    /// 상대가 한두 장으로 완성할 수 있는 족보 수.
    static func threat(_ v: View) -> Int {
        var count = 0
        if v.theirs.filter(\.isGodoriBird).count == 2 && !v.mine.contains(where: \.isGodoriBird) { count += 2 }
        for dan in [HwatuCard.Dan.hong, .cheong, .cho] where v.theirs.filter({ $0.dan == dan }).count == 2
            && !v.mine.contains(where: { $0.dan == dan }) {
            count += 2
        }
        if v.theirs.filter({ $0.kind == .gwang }).count == 2 { count += 1 }
        return count
    }
}
