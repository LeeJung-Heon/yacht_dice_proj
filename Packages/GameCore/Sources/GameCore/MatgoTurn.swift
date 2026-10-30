import Foundation

/// 맞고 한 차례의 처리. 낸 패를 잡아 두고, 더미를 뒤집어 쪽·뻑·따닥을 가린 뒤, 잡아 둔 짝을 가져오고,
/// 쓸·상대 피·국진·고/스톱·나가리 순으로 마무리한다. 고르기가 필요하면 `pending`에 멈췄다가 이어 간다.
enum MatgoTurn {
    typealias State = Matgo.State
    typealias Pending = Matgo.Pending

    static func apply(_ move: Matgo.Move, to s: inout State) {
        switch move {
        case .chongtong(let win):
            guard case .chongtong(let seat, _) = s.phase else { return }
            if win {
                s.phase = .finished(winner: seat, chongtong: true)
                return
            }
            s.turn = s.dealer
            s.phase = (seat == s.dealer ? Matgo.chongtongPhase(s, seats: [1 - s.dealer]) : nil) ?? .play
        case .play(let card, let shake):
            play(card, shake: shake, &s)
        case .bomb(let month):
            bomb(month, &s)
        case .flip:
            s.drawOnly[s.turn] -= 1
            s.pending = Pending(stage: .played)
            flip(&s)
        case .choose(let card):
            guard var p = s.pending else { return }
            s.phase = .play
            if p.stage == .played {
                p.target = card
                s.pending = p
                flip(&s)
            } else if let flipped = p.flipped {
                p.flipped = nil
                p.stage = .played
                capture([flipped, card], &s, &p)
                s.pending = p
                finish(&s)
            }
        case .gukjin(let asPi):
            guard case .gukjin(let seat) = s.phase else { return }
            s.gukjinAsPi[seat] = asPi
            checkScore(&s)
        case .go:
            let seat = s.turn
            s.goCount[seat] += 1
            s.goScore[seat] = Matgo.score(s, seat: seat).total
            s.events.append(.go(seat: seat, count: s.goCount[seat]))
            nextTurn(&s)
        case .stop:
            s.phase = .finished(winner: s.turn, chongtong: false)
        }
    }

    private static func play(_ card: HwatuCard, shake: Bool, _ s: inout State) {
        let seat = s.turn
        if shake {
            let cards = ordered(s.hands[seat].filter { $0.month == card.month })
            s.shown[seat] += cards
            s.shakes[seat] += 1
            s.events.append(.shake(seat: seat, cards: cards))
        }
        s.hands[seat].removeAll { $0 == card }
        s.events.append(.played(seat: seat, cards: [card]))
        var p = Pending(stage: .played, played: card)
        let matches = ordered(s.floor.filter { $0.month == card.month })
        switch matches.count {
        case 0:
            p.floorMatches = 0
        case 1:
            p.floorMatches = 1
            p.target = matches[0]
        case 2:
            p.floorMatches = 2
            if needsChoice(matches) {
                s.pending = p
                s.phase = .chooseFloor(seat: seat, played: card, options: matches)
                return
            }
            p.target = matches[0]
        default:
            // 바닥 석 장: 넉 장을 모두 가져온다. 뻑으로 묶인 석 장이면 상대 피 한 장.
            p.played = nil
            capture(matches + [card], &s, &p)
            if s.ppeok.contains(card.month) {
                s.ppeok.removeAll { $0 == card.month }
                p.steals += 1
            }
        }
        s.pending = p
        flip(&s)
    }

    private static func bomb(_ month: Int, _ s: inout State) {
        let seat = s.turn
        let mine = s.hands[seat].filter { $0.month == month }
        s.hands[seat].removeAll { $0.month == month }
        s.events.append(.played(seat: seat, cards: mine))
        s.events.append(.bomb(seat: seat, month: month))
        var p = Pending(stage: .played)
        capture(mine + s.floor.filter { $0.month == month }, &s, &p)
        p.steals += 1
        s.bombs[seat] += 1
        s.drawOnly[seat] += 2
        s.pending = p
        flip(&s)
    }

    /// 더미 맨 위를 뒤집어 처리한다.
    private static func flip(_ s: inout State) {
        guard var p = s.pending, !s.deck.isEmpty else { return }
        let seat = s.turn
        let drawn = s.deck.removeFirst()
        s.events.append(.flipped(seat: seat, card: drawn))
        if let played = p.played, let k = p.floorMatches, drawn.month == played.month {
            p.played = nil
            p.floorMatches = nil
            p.target = nil
            switch k {
            case 0:
                capture([played, drawn], &s, &p)
                p.steals += 1
                s.events.append(.jjok(seat: seat))
            case 1:
                s.floor += [played, drawn]
                s.ppeok.append(played.month)
                s.events.append(.ppeok(seat: seat, month: played.month))
            default:
                capture(s.floor.filter { $0.month == played.month } + [played, drawn], &s, &p)
                p.steals += 1
                s.events.append(.ttadak(seat: seat))
            }
            s.pending = p
            finish(&s)
            return
        }
        if let played = p.played {
            if let target = p.target { capture([played, target], &s, &p) } else { s.floor.append(played) }
            p.played = nil
            p.floorMatches = nil
            p.target = nil
        }
        let matches = ordered(s.floor.filter { $0.month == drawn.month })
        switch matches.count {
        case 0:
            s.floor.append(drawn)
        case 1:
            capture([drawn, matches[0]], &s, &p)
        case 2:
            if needsChoice(matches) {
                p.stage = .flipped
                p.flipped = drawn
                s.pending = p
                s.phase = .chooseFloor(seat: seat, played: drawn, options: matches)
                return
            }
            capture([drawn, matches[0]], &s, &p)
        default:
            capture(matches + [drawn], &s, &p)
            if s.ppeok.contains(drawn.month) {
                s.ppeok.removeAll { $0 == drawn.month }
                p.steals += 1
            }
        }
        s.pending = p
        finish(&s)
    }

    /// 쓸과 상대 피를 처리하고 국진·고/스톱을 묻는다.
    private static func finish(_ s: inout State) {
        guard let p = s.pending else { return }
        let seat = s.turn
        var steals = p.steals
        if s.floor.isEmpty && !s.deck.isEmpty {
            steals += 1
            s.events.append(.sseul(seat: seat))
        }
        for _ in 0..<steals { stealPi(&s, to: seat) }
        s.pending = nil
        if p.tookGukjin {
            s.phase = .gukjin(seat: seat)
            return
        }
        checkScore(&s)
    }

    private static func checkScore(_ s: inout State) {
        let seat = s.turn
        let score = Matgo.score(s, seat: seat).total
        if score >= Matgo.goThreshold && (s.goCount[seat] == 0 || score > s.goScore[seat]) {
            s.phase = s.deck.isEmpty ? .finished(winner: seat, chongtong: false) : .goStop(seat: seat)
            return
        }
        nextTurn(&s)
    }

    private static func nextTurn(_ s: inout State) {
        if s.deck.isEmpty {
            nagari(&s)
            return
        }
        s.turn = 1 - s.turn
        s.phase = .play
    }

    /// 아무도 스톱하지 못했다. 같은 선이 다시 섞어 나누고 다음 판은 2배(8배에서 멈춤)다.
    private static func nagari(_ s: inout State) {
        let multiplier = min(s.nagari * 2, Matgo.maxNagari)
        var rng = s.rng
        let deck = Matgo.shuffled(&rng)
        let events = s.events + [.nagari(multiplier: multiplier)]
        s = Matgo.deal(deck: deck, dealer: s.dealer, nagari: multiplier, rng: rng)
        s.events = events
    }

    /// 상대의 먹은 패에서 일반 피, 없으면 쌍피, 없으면 쌍피로 쓴 국진을 한 장 가져온다(같은 종류는 패 순서가 앞선 것).
    private static func stealPi(_ s: inout State, to seat: Int) {
        let from = 1 - seat
        let theirs = s.captured[from]
        let pick = HwatuCard.allCases.first { theirs.contains($0) && $0.kind == .pi }
            ?? HwatuCard.allCases.first { theirs.contains($0) && $0.kind == .ssangpi }
            ?? (s.gukjinAsPi[from] && theirs.contains(.m09Yeol) ? .m09Yeol : nil)
        guard let pick else { return }
        s.captured[from].removeAll { $0 == pick }
        s.captured[seat].append(pick)
        if pick.isGukjin { s.gukjinAsPi[seat] = true }
        s.events.append(.stolePi(from: from, card: pick))
    }

    /// 바닥에 있는 것은 바닥에서 빼고 모두 지금 차례의 먹은 패로 옮긴다.
    private static func capture(_ cards: [HwatuCard], _ s: inout State, _ p: inout Pending) {
        s.floor.removeAll { cards.contains($0) }
        s.captured[s.turn] += cards
        s.events.append(.captured(seat: s.turn, cards: cards))
        if cards.contains(where: \.isGukjin) { p.tookGukjin = true }
    }

    /// 같은 월 두 장의 종류·단이 같으면 어느 쪽을 가져와도 같으므로 묻지 않는다.
    private static func needsChoice(_ cards: [HwatuCard]) -> Bool {
        cards[0].kind != cards[1].kind || cards[0].dan != cards[1].dan || cards[0].isGukjin != cards[1].isGukjin
    }

    private static func ordered(_ cards: [HwatuCard]) -> [HwatuCard] {
        HwatuCard.allCases.filter { cards.contains($0) }
    }
}
