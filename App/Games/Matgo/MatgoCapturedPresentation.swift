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

/// 점수와 다음 점수는 엔진에 패를 넣어 읽는다. 화면에 점수 공식을 다시 두지 않는다.
struct MatgoCapturedSummary {
    struct Section: Identifiable {
        let group: MatgoCapturedGroup
        let cards: [HwatuCard]
        let points: Int
        let piCount: Int
        let remaining: Int?
        let sets: [MatgoSet]
        var id: Int { group.id }
    }

    let sections: [Section]

    init(_ captured: MatgoTableModel.Captured) {
        let all = captured.gwang + captured.yeol + captured.tti + captured.pi
        let score = MatgoScore.score(all, gukjinAsPi: captured.gukjinAsPi)
        sections = MatgoCapturedGroup.allCases.map { group in
            let sets = score.sets.compactMap { MatgoSet(rawValue: $0.rawValue) }
                .filter { group == .yeol ? $0 == .godori : group == .tti && $0 != .godori }
            return Section(group: group, cards: group.cards(in: captured), points: group.points(score),
                           piCount: score.piCount, remaining: group.remaining(all, gukjinAsPi: captured.gukjinAsPi), sets: sets)
        }
    }
}

private extension MatgoCapturedGroup {
    func points(_ score: MatgoScore) -> Int {
        switch self {
        case .gwang: score.gwang
        case .yeol: score.yeol + score.godori
        case .tti: score.tti + score.dan
        case .pi: score.pi
        }
    }

    func includes(_ card: HwatuCard, gukjinAsPi: Bool) -> Bool {
        switch self {
        case .gwang: card.kind == .gwang
        case .yeol: card.kind == .yeol && !(card.isGukjin && gukjinAsPi)
        case .tti: card.kind == .tti
        case .pi: card.kind == .pi || card.kind == .ssangpi || card.isGukjin && gukjinAsPi
        }
    }

    func remaining(_ cards: [HwatuCard], gukjinAsPi: Bool) -> Int? {
        let current = MatgoScore.score(cards, gukjinAsPi: gukjinAsPi)
        var candidates = HwatuCard.allCases.filter { !cards.contains($0) && includes($0, gukjinAsPi: gukjinAsPi) }
        if self == .pi {
            // 피 진행은 실제 그림 장수가 아니라 쌍피를 두 장으로 센 피 수로 알린다.
            candidates.sort {
                MatgoScore.score([$0], gukjinAsPi: gukjinAsPi).piCount < MatgoScore.score([$1], gukjinAsPi: gukjinAsPi).piCount
            }
            var trial = cards
            for card in candidates {
                trial.append(card)
                let next = MatgoScore.score(trial, gukjinAsPi: gukjinAsPi)
                if points(next) > points(current) { return next.piCount - current.piCount }
            }
            return nil
        }
        func canIncrease(_ added: [HwatuCard], from start: Int, count: Int) -> Bool {
            if added.count == count {
                return points(MatgoScore.score(cards + added, gukjinAsPi: gukjinAsPi)) > points(current)
            }
            guard start < candidates.count, candidates.count - start >= count - added.count else { return false }
            for index in start..<candidates.count {
                if canIncrease(added + [candidates[index]], from: index + 1, count: count) { return true }
            }
            return false
        }
        for count in 1..<(candidates.count + 1) {
            if canIncrease([], from: 0, count: count) { return count }
        }
        return nil
    }
}

extension MatgoSet {
    var title: String {
        switch self { case .hongdan: "홍단"; case .cheongdan: "청단"; case .chodan: "초단"; case .godori: "고도리" }
    }
}

extension MatgoTableModel.Captured {
    /// 줄 하나를 읽어도 장수와 피 수, 이룬 족보를 모두 알 수 있게 한다.
    var spokenSummary: String {
        MatgoCapturedGroup.allCases.map { group in
            let cards = group.cards(in: self)
            let count = "\(group.title) \(cards.count)장" + (group == .pi ? ", \(piCount)피" : "")
            let names = sets.filter { group == .yeol ? $0 == .godori : group == .tti && $0 != .godori }
                .map(\.title)
            return ([count] + names).joined(separator: ", ")
        }.joined(separator: ", ")
    }
}
