import Foundation
import GameCore

/// 엔진 상태를 판 화면 모형으로 옮기고, 화면의 고르기를 엔진의 수로 바꾼다.
enum SeotdaSession {
    struct Seat: Equatable, Sendable {
        var name: String
        var avatarStyle: Int
        var isComputer: Bool
    }

    static func model(_ s: Seotda.State, mySeat: Int, players: [Seat], result: SeotdaTableModel.Result? = nil) -> SeotdaTableModel {
        let showdown = s.events.lazy.compactMap { event -> SeotdaTableModel.Showdown? in
            guard case .showdown(let hands, let outcome) = event else { return nil }
            let pot = s.events.lazy.compactMap { e -> Int? in if case .won(_, let pot) = e { pot } else { nil } }.first ?? s.pot
            return .init(hands: hands.mapValues { SeotdaHand.evaluate($0[0], $0[1]) }, outcome: outcome, pot: pot)
        }.first
        let shownCards: [Int: [HwatuCard]] = s.events.lazy.compactMap { e -> [Int: [HwatuCard]]? in
            if case .showdown(let hands, _) = e { hands } else { nil }
        }.first ?? [:]
        let seats = (0..<s.players).map { seat in
            SeotdaTableModel.Seat(seat: seat, name: players[seat].name, avatarStyle: players[seat].avatarStyle,
                                  isComputer: players[seat].isComputer, chips: s.chips[seat], bet: s.bets[seat],
                                  cardCount: s.hands[seat].count, isSeated: s.seated[seat], isAlive: s.alive[seat],
                                  isDealer: s.dealer == seat && s.seated[seat], isTurn: s.turn == seat,
                                  revealed: shownCards[seat], hand: showdown?.hands[seat])
        }
        let myTurn = s.turn == mySeat
        let legal = myTurn ? Seotda.legalMoves(s) : []
        let buttons = Seotda.Move.allCases.map { move in
            SeotdaTableModel.Button(move: move, amount: myTurn ? Seotda.amount(move, in: s) : 0, isEnabled: legal.contains(move))
        }
        let mine = s.hands[mySeat]
        return SeotdaTableModel(seats: seats, mySeat: mySeat, myCards: mine,
                                myHand: mine.count == 2 ? SeotdaHand.evaluate(mine[0], mine[1]) : nil,
                                pot: s.pot, ante: s.ante, round: s.round, handNumber: s.handNumber, rematch: s.rematch,
                                buttons: buttons, events: s.events, showdown: showdown, result: result)
    }

    static func move(for action: SeotdaTableAction) -> Seotda.Move? {
        if case .bet(let move) = action { return move }
        return nil
    }
}
