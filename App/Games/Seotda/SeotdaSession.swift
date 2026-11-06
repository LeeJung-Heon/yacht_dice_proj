import Foundation
import GameCore

/// 엔진 상태나 서버 공개 view를 판 화면 모형으로 옮기고, 화면의 고르기를 엔진의 수로 바꾼다.
/// 컴퓨터 대전도 엔진 상태를 공개 view로 옮긴 뒤 같은 길로 만들어, 기기 안 판과 온라인 판이 같은 모형을 낸다.
enum SeotdaSession {
    struct Seat: Equatable, Sendable {
        var name: String
        var avatarStyle: Int
        var isComputer: Bool
    }

    static func model(_ s: Seotda.State, mySeat: Int, players: [Seat], result: SeotdaTableModel.Result? = nil) -> SeotdaTableModel {
        model(view: SeotdaWire.view(s), hand: s.hands[mySeat], mySeat: mySeat, players: players, result: result, online: nil)
    }

    /// 공개 view와 내 패로 만든다. 남의 패는 공개한 showdown 사건에서만 온다.
    static func model(view v: SeotdaWire.View, hand: [HwatuCard], mySeat: Int, players: [Seat], result: SeotdaTableModel.Result?,
                      online: SeotdaTableModel.Online?) -> SeotdaTableModel {
        let events = v.events.compactMap(\.event)
        let showdown = events.lazy.compactMap { event -> SeotdaTableModel.Showdown? in
            guard case .showdown(let hands, let outcome) = event else { return nil }
            let pot = events.lazy.compactMap { e -> Int? in if case .won(_, let pot) = e { pot } else { nil } }.first ?? v.pot
            return .init(hands: hands.mapValues { SeotdaHand.evaluate($0[0], $0[1]) }, outcome: outcome, pot: pot)
        }.first
        let shownCards: [Int: [HwatuCard]] = events.lazy.compactMap { e -> [Int: [HwatuCard]]? in
            if case .showdown(let hands, _) = e { hands } else { nil }
        }.first ?? [:]
        let seats = (0..<v.players).map { seat in
            SeotdaTableModel.Seat(seat: seat, name: players[seat].name, avatarStyle: players[seat].avatarStyle,
                                  isComputer: players[seat].isComputer, chips: v.chips[seat], bet: v.bets[seat],
                                  cardCount: v.cardCounts[seat], isSeated: v.seated[seat], isAlive: v.alive[seat],
                                  isDealer: v.dealer == seat && v.seated[seat], isTurn: v.turn == seat,
                                  revealed: shownCards[seat], hand: showdown?.hands[seat])
        }
        // 단추 금액은 고를 수 있는 수만 싣는다(view는 합법 수의 금액만 준다).
        let options = v.turn == mySeat ? v.options : []
        let buttons = Seotda.Move.allCases.map { move in
            let option = options.first { $0.move == move.rawValue }
            return SeotdaTableModel.Button(move: move, amount: option?.amount ?? 0, isEnabled: option != nil)
        }
        let revealOrder = events.reversed().lazy.compactMap { e -> [Int]? in if case .reveal(let order) = e { order } else { nil } }.first
        return SeotdaTableModel(seats: seats, mySeat: mySeat, myCards: hand,
                                myHand: hand.count == 2 ? SeotdaHand.evaluate(hand[0], hand[1]) : nil,
                                pot: v.pot, ante: v.ante, round: v.round, handNumber: v.handNumber,
                                rematch: v.rematch.flatMap(SeotdaRematchReason.init(rawValue:)),
                                buttons: buttons, events: events, showdown: showdown, result: result,
                                online: online, revealOrder: revealOrder,
                                firstOutcomes: hand.first.map(SeotdaGuide.outcomes(first:)) ?? [])
    }

    static func move(for action: SeotdaTableAction) -> Seotda.Move? {
        if case .bet(let move) = action { return move }
        return nil
    }
}
