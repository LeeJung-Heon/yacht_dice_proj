import Foundation

/// 서버(plpgsql)와 앱이 주고받는 섯다 JSON. 키 이름을 여기서 고정하고 nil은 키를 빼서, Swift가 연관값 enum에 자동으로 만드는
/// Codable 모양에 서버가 묶이지 않게 한다. 패는 `HwatuCard` rawValue(`08-gwang` 꼴)다.
public enum SeotdaWire {
    /// `"die"|"check"|"call"|"ttadang"|"half"`.
    public typealias Move = Seotda.Move

    /// 공개 판정. `type`은 `"win"`(seat, caught?)이나 `"rematch"`(seats, reason)다.
    public struct Result: Codable, Equatable, Sendable {
        public var type: String
        public var seat: Int?
        public var caught: String?
        public var seats: [Int]?
        public var reason: String?

        public init(_ r: SeotdaShowdown) {
            switch r {
            case .win(let seat, let caught): type = "win"; self.seat = seat; self.caught = caught?.rawValue
            case .rematch(let seats, let reason): type = "rematch"; self.seats = seats; self.reason = reason.rawValue
            }
        }

        public var showdown: SeotdaShowdown? {
            switch type {
            case "win":
                guard let seat else { return nil }
                if let caught { guard let special = SeotdaSpecial(rawValue: caught) else { return nil }; return .win(seat: seat, caught: special) }
                return .win(seat: seat, caught: nil)
            case "rematch":
                guard let seats, let reason = reason.flatMap(SeotdaRematchReason.init(rawValue:)) else { return nil }
                return .rematch(seats: seats, reason: reason)
            default: return nil
            }
        }
    }

    /// 사건 하나. `type`은 사건 이름 그대로이고 그 사건에 쓰는 키만 둔다. `dealt`에는 패가 없다.
    public struct Event: Codable, Equatable, Sendable {
        public var type: String
        public var seat: Int?
        public var seats: [Int]?
        public var amount: Int?
        public var move: String?
        public var order: [Int]?
        /// `showdown`에서 공개한 좌석(문자열 키) → 두 장.
        public var hands: [String: [String]]?
        public var result: Result?
        public var reason: String?
        public var pot: Int?
        public var winner: Int?

        init(type: String) { self.type = type }

        public init(_ e: Seotda.Event) {
            switch e {
            case .ante(let seats, let amount): type = "ante"; self.seats = seats; self.amount = amount
            case .dealt(let seat): type = "dealt"; self.seat = seat
            case .bet(let seat, let move, let amount): type = "bet"; self.seat = seat; self.move = move.rawValue; self.amount = amount
            case .secondRound: type = "secondRound"
            case .reveal(let order): type = "reveal"; self.order = order
            case .showdown(let hands, let result):
                type = "showdown"
                self.hands = Dictionary(uniqueKeysWithValues: hands.map { (String($0.key), $0.value.map(\.rawValue)) })
                self.result = Result(result)
            case .uncontested(let seat): type = "uncontested"; self.seat = seat
            case .rematch(let seats, let reason): type = "rematch"; self.seats = seats; self.reason = reason.rawValue
            case .won(let seat, let pot): type = "won"; self.seat = seat; self.pot = pot
            case .vanished(let amount): type = "vanished"; self.amount = amount
            case .refunded(let seat, let amount): type = "refunded"; self.seat = seat; self.amount = amount
            case .stoodUp(let seat): type = "stoodUp"; self.seat = seat
            case .matchOver(let winner): type = "matchOver"; self.winner = winner
            }
        }

        /// 엔진 사건. 모르는 이름이나 빠진 키면 nil이다.
        public var event: Seotda.Event? {
            switch type {
            case "ante": guard let seats, let amount else { return nil }; return .ante(seats: seats, amount: amount)
            case "dealt": guard let seat else { return nil }; return .dealt(seat: seat)
            case "bet":
                guard let seat, let amount, let move = move.flatMap(Seotda.Move.init(rawValue:)) else { return nil }
                return .bet(seat: seat, move: move, amount: amount)
            case "secondRound": return .secondRound
            case "reveal": guard let order else { return nil }; return .reveal(order: order)
            case "showdown":
                guard let hands, let result = result?.showdown else { return nil }
                var cards: [Int: [HwatuCard]] = [:]
                for (key, ids) in hands {
                    guard let seat = Int(key) else { return nil }
                    let pair = ids.compactMap(HwatuCard.init(rawValue:))
                    guard pair.count == ids.count else { return nil }
                    cards[seat] = pair
                }
                return .showdown(hands: cards, result: result)
            case "uncontested": guard let seat else { return nil }; return .uncontested(seat: seat)
            case "rematch":
                guard let seats, let reason = reason.flatMap(SeotdaRematchReason.init(rawValue:)) else { return nil }
                return .rematch(seats: seats, reason: reason)
            case "won": guard let seat, let pot else { return nil }; return .won(seat: seat, pot: pot)
            case "vanished": guard let amount else { return nil }; return .vanished(amount: amount)
            case "refunded": guard let seat, let amount else { return nil }; return .refunded(seat: seat, amount: amount)
            case "stoodUp": guard let seat else { return nil }; return .stoodUp(seat: seat)
            case "matchOver": guard let winner else { return nil }; return .matchOver(winner: winner)
            default: return nil
            }
        }
    }

    /// 엔진 상태에서 씨앗 난수(`rng`)를 뺀 모든 필드. 서버의 비밀 표에 이 모양으로 둔다(서버는 섞기를 따로 한다).
    public struct State: Codable, Equatable, Sendable {
        public var players: Int
        public var ante: Int
        public var chips: [Int]
        public var seated: [Bool]
        public var dealer: Int
        public var clockwise: Bool
        public var alive: [Bool]
        public var hands: [[String]]
        public var deck: [String]
        public var pot: Int
        public var bets: [Int]
        public var roundBets: [Int]
        public var raised: [Bool]
        public var acted: [Bool]
        public var cap: Int
        public var round: Int
        public var turn: Int?
        public var handNumber: Int
        public var rematch: String?
        public var events: [Event]
        public var house: [Bool]?

        public init(_ s: Seotda.State) {
            players = s.players; ante = s.ante; chips = s.chips; seated = s.seated; dealer = s.dealer; clockwise = s.clockwise
            alive = s.alive; hands = s.hands.map { $0.map(\.rawValue) }; deck = s.deck.map(\.rawValue); pot = s.pot
            bets = s.bets; roundBets = s.roundBets; raised = s.raised; acted = s.acted; cap = s.cap; round = s.round
            turn = s.turn; handNumber = s.handNumber; rematch = s.rematch?.rawValue; events = s.events.map(Event.init); house = s.house
        }

        /// 엔진 상태로 되돌린다. 모르는 패 ID와 사건은 버린다.
        public func state(rng: UInt64) -> Seotda.State {
            Seotda.State(players: players, ante: ante, chips: chips, seated: seated, dealer: dealer, clockwise: clockwise, alive: alive,
                         hands: hands.map { $0.compactMap(HwatuCard.init(rawValue:)) }, deck: deck.compactMap(HwatuCard.init(rawValue:)),
                         pot: pot, bets: bets, roundBets: roundBets, raised: raised, acted: acted, cap: cap, round: round, turn: turn,
                         handNumber: handNumber, rematch: rematch.flatMap(SeotdaRematchReason.init(rawValue:)), rng: rng,
                         events: events.compactMap(\.event), house: house)
        }
    }

    /// 차례 좌석이 고를 수 있는 수와 그 수로 더 낼 돈.
    public struct Option: Codable, Equatable, Sendable {
        public var move: String
        public var amount: Int
        public init(move: Seotda.Move, amount: Int) { self.move = move.rawValue; self.amount = amount }
    }

    /// 모두에게 공개하는 판. 패는 공개한 `showdown` 사건 안에만 있고, 각 좌석의 손에는 장수만 있다.
    public struct View: Codable, Equatable, Sendable {
        public var players: Int
        public var ante: Int
        public var chips: [Int]
        public var seated: [Bool]
        public var house: [Bool]?
        public var dealer: Int
        public var clockwise: Bool
        public var alive: [Bool]
        public var cardCounts: [Int]
        public var pot: Int
        public var bets: [Int]
        public var roundBets: [Int]
        public var raised: [Bool]
        public var cap: Int
        public var round: Int
        public var turn: Int?
        public var handNumber: Int
        public var rematch: String?
        public var options: [Option]
        public var events: [Event]
    }

    public static func view(_ s: Seotda.State) -> View {
        View(players: s.players, ante: s.ante, chips: s.chips, seated: s.seated, house: s.house, dealer: s.dealer, clockwise: s.clockwise,
             alive: s.alive, cardCounts: s.hands.map(\.count), pot: s.pot, bets: s.bets, roundBets: s.roundBets, raised: s.raised,
             cap: s.cap, round: s.round, turn: s.turn, handNumber: s.handNumber, rematch: s.rematch?.rawValue,
             options: Seotda.legalMoves(s).map { Option(move: $0, amount: Seotda.amount($0, in: s)) },
             events: s.events.map(Event.init))
    }
}
