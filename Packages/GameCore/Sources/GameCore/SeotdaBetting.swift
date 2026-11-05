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
        return s
    }

    // MARK: 내부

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
        s.events.append(.won(seat: winner, pot: s.pot))
        s.chips[winner] += s.pot
        s.pot = 0
        s.dealer = winner
        beginHand(&s)
    }
}
