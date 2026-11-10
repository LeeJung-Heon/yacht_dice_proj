import Foundation

public extension Seotda {
    /// 지금 차례인 사람이 그 수로 더 낼 돈. 단추에 쓴다.
    static func amount(_ move: Move, in s: State) -> Int {
        guard let seat = s.turn else { return 0 }
        let room = max(0, s.cap - s.bets[seat])
        let call = min(callAmount(seat, in: s), room)
        switch move {
        case .die, .check: return 0
        case .call: return call
        case .ttadang:
            let highest = highestRoundBet(in: s)
            let target = highest == 0 ? s.ante * 2 : highest * 2
            return min(roundUp(target - s.roundBets[seat]), room)
        case .half:
            return min(callAmount(seat, in: s) + roundUp((s.pot + callAmount(seat, in: s)) / 2), room)
        }
    }

    static func legalMoves(_ s: State) -> [Move] {
        guard let seat = s.turn else { return [] }
        let call = amount(.call, in: s)
        return Move.allCases.filter { move in
            switch move {
            case .die: true
            case .check: call == 0
            case .call: call > 0
            case .ttadang, .half: !s.raised[seat] && amount(move, in: s) > call
            }
        }
    }

    /// 지금 차례의 수를 둔다. 합법이 아니면 상태를 그대로 돌려준다.
    static func apply(_ move: Move, to state: State) -> State {
        guard let seat = state.turn, legalMoves(state).contains(move) else { return state }
        var s = state
        s.events = []
        let paid = amount(move, in: s)
        s.chips[seat] -= paid
        s.bets[seat] += paid
        s.roundBets[seat] += paid
        s.pot += paid
        s.acted[seat] = true
        if move == .die { s.alive[seat] = false }
        if move == .ttadang || move == .half {
            s.raised[seat] = true
            for other in 0..<s.players where other != seat && s.alive[other] { s.acted[other] = false }
        }
        s.events.append(.bet(seat: seat, move: move, amount: paid))
        advance(&s, after: seat)
        return s
    }

    /// 그 좌석이 경기에서 나간다. 이번 판에 살아 있으면 그 판의 상한(`cap`)까지 채워 판돈에 넣고 다이한 뒤 일어나며
    /// (나간 사람은 그 판의 최대 금액을 낸다), 더 낸 돈은 다이 사건의 amount에 싣는다. 이미 다이한 판이면 더 내지 않고,
    /// 남은 판 칩은 그대로 둔다. 차례였거나 나가서 지금 차례가 더 고를 일이 없어지면 다음 사람·다음 바퀴·공개로 가고,
    /// 혼자 남으면 공개 없이 끝난다.
    static func leave(_ seat: Int, from state: State) -> State {
        guard state.seated.indices.contains(seat), state.seated[seat], let turn = state.turn else { return state }
        var s = state
        s.events = []
        if s.alive[seat] {
            let extra = max(0, min(s.cap - s.bets[seat], s.chips[seat]))
            s.chips[seat] -= extra
            s.bets[seat] += extra
            s.pot += extra
            s.alive[seat] = false
            s.acted[seat] = true
            s.events.append(.bet(seat: seat, move: .die, amount: extra))
        }
        s.seated[seat] = false
        s.events.append(.stoodUp(seat: seat))
        if turn == seat || !needsToAct(turn, in: s) || (0..<s.players).filter({ s.alive[$0] }).count == 1 {
            advance(&s, after: turn)
        }
        return s
    }

    /// 시간을 넘긴 차례에 서버가 대신 고르는 수: 체크할 수 있으면 체크, 아니면 다이.
    static func defaultMove(_ s: State) -> Move {
        legalMoves(s).contains(.check) ? .check : .die
    }

    // MARK: 내부

    /// `seat`이 고른 뒤: 혼자 남으면 정산, 더 고를 사람이 있으면 그 사람, 첫 바퀴가 끝났으면 둘째 장, 아니면 공개.
    internal static func advance(_ s: inout State, after seat: Int) {
        let living = (0..<s.players).filter { s.alive[$0] }
        if living.count == 1 {
            s.events.append(.uncontested(seat: living[0]))
            settle(&s, winner: living[0])
        } else if let waiting = next(after: seat, in: s, where: { needsToAct($0, in: s) }) {
            s.turn = waiting
        } else if s.round == 1 {
            s.round = 2
            s.events.append(.secondRound)
            dealOne(&s)
            openRound(&s)
        } else {
            showdown(&s)
        }
    }

    internal static func highestRoundBet(in s: State) -> Int {
        (0..<s.players).filter { s.alive[$0] }.map { s.roundBets[$0] }.max() ?? 0
    }

    internal static func callAmount(_ seat: Int, in s: State) -> Int {
        max(0, highestRoundBet(in: s) - s.roundBets[seat])
    }

    internal static func roundUp(_ value: Int) -> Int {
        value <= 0 ? 0 : (value + unit - 1) / unit * unit
    }

    /// 아직 고르지 않았거나 가장 높은 누적에 못 미친 살아 있는 사람(한도에 닿은 사람은 더 고르지 않는다).
    internal static func needsToAct(_ seat: Int, in s: State) -> Bool {
        guard s.alive[seat] else { return false }
        if s.bets[seat] >= s.cap && s.acted[seat] { return false }
        return !s.acted[seat] || s.roundBets[seat] < highestRoundBet(in: s)
    }

    internal static func showdown(_ s: inout State) {
        let living = (0..<s.players).filter { s.alive[$0] }
        var hands: [Int: SeotdaHand] = [:]
        for seat in living { hands[seat] = SeotdaHand.evaluate(s.hands[seat][0], s.hands[seat][1]) }
        let result = SeotdaShowdown.resolve(hands)
        s.events.append(.reveal(order: order(from: s.dealer, in: s).filter { s.alive[$0] }))
        s.events.append(.showdown(hands: Dictionary(uniqueKeysWithValues: living.map { ($0, s.hands[$0]) }), result: result))
        switch result {
        case .win(let seat, _):
            settle(&s, winner: seat)
        case .rematch(let seats, let reason):
            s.events.append(.rematch(seats: seats, reason: reason))
            s.rematch = reason
            s.alive = (0..<s.players).map { seats.contains($0) }
            s.hands = Array(repeating: [], count: s.players)
            s.deck = shuffled(&s.rng)
            startRounds(&s)
        }
    }

    internal static func settle(_ s: inout State, winner: Int) {
        if let house = s.house {
            // 집 좌석이 낀 판: 사람이 이기면 사람 몫만 받고 집 몫은 사라진다. 집이 이기면 사람마다 낸 돈을 돌려받고 집 몫만 가져간다.
            let humanPaid = (0..<s.players).filter { !house[$0] }.map { s.bets[$0] }.reduce(0, +)
            let housePaid = s.pot - humanPaid
            if house[winner] {
                for seat in 0..<s.players where !house[seat] && s.bets[seat] > 0 {
                    s.chips[seat] += s.bets[seat]
                    s.events.append(.refunded(seat: seat, amount: s.bets[seat]))
                }
                s.events.append(.won(seat: winner, pot: housePaid))
                s.chips[winner] += housePaid
            } else {
                s.events.append(.won(seat: winner, pot: humanPaid))
                s.chips[winner] += humanPaid
                if housePaid > 0 { s.events.append(.vanished(amount: housePaid)) }
            }
        } else {
            s.events.append(.won(seat: winner, pot: s.pot))
            s.chips[winner] += s.pot
        }
        s.pot = 0
        s.dealer = winner
        beginHand(&s)
    }
}
