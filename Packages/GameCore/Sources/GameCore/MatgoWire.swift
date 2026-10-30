import Foundation

/// 온라인 맞고에서 앱과 서버(plpgsql)가 주고받는 JSON 모양. 서버 판정은 이 모양 그대로의 상태를 들고,
/// 앱에는 손패·더미를 뺀 공개 투영(`View`)만 보낸다. 값이 없는 키는 빠진다.
public enum MatgoWire {
    public struct Move: Codable, Equatable, Sendable {
        public var type: String
        public var card: HwatuCard?
        public var shake: Bool?
        public var month: Int?
        public var asPi: Bool?
        public var win: Bool?

        public init(type: String, card: HwatuCard? = nil, shake: Bool? = nil, month: Int? = nil,
                    asPi: Bool? = nil, win: Bool? = nil) {
            self.type = type
            self.card = card
            self.shake = shake
            self.month = month
            self.asPi = asPi
            self.win = win
        }

        public init(_ move: Matgo.Move) {
            switch move {
            case .play(let card, let shake): self.init(type: "play", card: card, shake: shake)
            case .bomb(let month): self.init(type: "bomb", month: month)
            case .flip: self.init(type: "flip")
            case .choose(let card): self.init(type: "choose", card: card)
            case .gukjin(let asPi): self.init(type: "gukjin", asPi: asPi)
            case .go: self.init(type: "go")
            case .stop: self.init(type: "stop")
            case .chongtong(let win): self.init(type: "chongtong", win: win)
            }
        }

        /// 모르는 종류이거나 값이 빠졌으면 nil이다.
        public var move: Matgo.Move? {
            switch type {
            case "play": card.map { .play($0, shake: shake ?? false) }
            case "bomb": month.map { .bomb(month: $0) }
            case "flip": .flip
            case "choose": card.map { .choose($0) }
            case "gukjin": asPi.map { .gukjin(asPi: $0) }
            case "go": .go
            case "stop": .stop
            case "chongtong": win.map { .chongtong(win: $0) }
            default: nil
            }
        }
    }

    public struct Phase: Codable, Equatable, Sendable {
        public var type: String
        public var seat: Int?
        public var month: Int?
        public var played: HwatuCard?
        public var options: [HwatuCard]?
        public var winner: Int?
        public var chongtong: Bool?

        public init(_ phase: Matgo.Phase) {
            switch phase {
            case .chongtong(let seat, let month): type = "chongtong"; self.seat = seat; self.month = month
            case .play: type = "play"
            case .chooseFloor(let seat, let played, let options):
                type = "chooseFloor"; self.seat = seat; self.played = played; self.options = options
            case .gukjin(let seat): type = "gukjin"; self.seat = seat
            case .goStop(let seat): type = "goStop"; self.seat = seat
            case .finished(let winner, let chongtong): type = "finished"; self.winner = winner; self.chongtong = chongtong
            }
        }

        /// 공개 투영의 총통 물음처럼 월이 빠졌으면 `month`를 대신 쓴다.
        public func resolved(month fallback: Int = 0) -> Matgo.Phase? {
            switch type {
            case "chongtong": seat.map { .chongtong(seat: $0, month: month ?? fallback) }
            case "play": .play
            case "chooseFloor":
                if let seat, let played, let options { .chooseFloor(seat: seat, played: played, options: options) } else { nil }
            case "gukjin": seat.map { .gukjin(seat: $0) }
            case "goStop": seat.map { .goStop(seat: $0) }
            case "finished":
                if let winner, let chongtong { .finished(winner: winner, chongtong: chongtong) } else { nil }
            default: nil
            }
        }

        public var phase: Matgo.Phase? { resolved() }
    }

    public struct Event: Codable, Equatable, Sendable {
        public var type: String
        public var seat: Int?
        public var from: Int?
        public var card: HwatuCard?
        public var cards: [HwatuCard]?
        public var month: Int?
        public var count: Int?
        public var multiplier: Int?

        public init(_ event: Matgo.Event) {
            switch event {
            case .played(let seat, let cards): type = "played"; self.seat = seat; self.cards = cards
            case .flipped(let seat, let card): type = "flipped"; self.seat = seat; self.card = card
            case .captured(let seat, let cards): type = "captured"; self.seat = seat; self.cards = cards
            case .ppeok(let seat, let month): type = "ppeok"; self.seat = seat; self.month = month
            case .jjok(let seat): type = "jjok"; self.seat = seat
            case .ttadak(let seat): type = "ttadak"; self.seat = seat
            case .sseul(let seat): type = "sseul"; self.seat = seat
            case .stolePi(let from, let card): type = "stolePi"; self.from = from; self.card = card
            case .shake(let seat, let cards): type = "shake"; self.seat = seat; self.cards = cards
            case .bomb(let seat, let month): type = "bomb"; self.seat = seat; self.month = month
            case .go(let seat, let count): type = "go"; self.seat = seat; self.count = count
            case .nagari(let multiplier): type = "nagari"; self.multiplier = multiplier
            }
        }

        public var event: Matgo.Event? {
            switch type {
            case "played": if let seat, let cards { .played(seat: seat, cards: cards) } else { nil }
            case "flipped": if let seat, let card { .flipped(seat: seat, card: card) } else { nil }
            case "captured": if let seat, let cards { .captured(seat: seat, cards: cards) } else { nil }
            case "ppeok": if let seat, let month { .ppeok(seat: seat, month: month) } else { nil }
            case "jjok": seat.map { .jjok(seat: $0) }
            case "ttadak": seat.map { .ttadak(seat: $0) }
            case "sseul": seat.map { .sseul(seat: $0) }
            case "stolePi": if let from, let card { .stolePi(from: from, card: card) } else { nil }
            case "shake": if let seat, let cards { .shake(seat: seat, cards: cards) } else { nil }
            case "bomb": if let seat, let month { .bomb(seat: seat, month: month) } else { nil }
            case "go": if let seat, let count { .go(seat: seat, count: count) } else { nil }
            case "nagari": multiplier.map { .nagari(multiplier: $0) }
            default: nil
            }
        }
    }

    public struct Pending: Codable, Equatable, Sendable {
        public var stage: String
        public var played: HwatuCard?
        public var floorMatches: Int?
        public var target: HwatuCard?
        public var flipped: HwatuCard?
        public var steals: Int
        public var tookGukjin: Bool

        public init(_ pending: Matgo.Pending) {
            stage = switch pending.stage {
            case .played: "played"
            case .flipped: "flipped"
            case .gukjin: "gukjin"
            }
            played = pending.played
            floorMatches = pending.floorMatches
            target = pending.target
            flipped = pending.flipped
            steals = pending.steals
            tookGukjin = pending.tookGukjin
        }

        public var pending: Matgo.Pending? {
            let stage: Matgo.Pending.Stage
            switch self.stage {
            case "played": stage = .played
            case "flipped": stage = .flipped
            case "gukjin": stage = .gukjin
            default: return nil
            }
            var p = Matgo.Pending(stage: stage)
            p.played = played
            p.floorMatches = floorMatches
            p.target = target
            p.flipped = flipped
            p.steals = steals
            p.tookGukjin = tookGukjin
            return p
        }
    }

    public struct Result: Codable, Equatable, Sendable {
        public var winner: Int
        public var base: Int
        public var goAdd: Int
        public var goMultiplier: Int
        public var multipliers: [String]
        public var nagari: Int
        public var chongtong: Bool
        public var points: Int

        public init(_ r: MatgoResult) {
            winner = r.winner
            base = r.base
            goAdd = r.goAdd
            goMultiplier = r.goMultiplier
            multipliers = r.multipliers.map(\.rawValue)
            nagari = r.nagari
            chongtong = r.chongtong
            points = r.points
        }

        public var result: MatgoResult? {
            let kinds = multipliers.compactMap(MatgoMultiplier.init(rawValue:))
            guard kinds.count == multipliers.count else { return nil }
            return MatgoResult(winner: winner, base: base, goAdd: goAdd, goMultiplier: goMultiplier,
                               multipliers: kinds, nagari: nagari, chongtong: chongtong)
        }
    }

    /// 서버가 비밀 표에 드는 전체 상태. 섞기는 서버의 난수가 하므로 `rng`가 없다.
    public struct State: Codable, Equatable, Sendable {
        public var dealer: Int
        public var turn: Int
        public var hands: [[HwatuCard]]
        public var floor: [HwatuCard]
        public var deck: [HwatuCard]
        public var captured: [[HwatuCard]]
        public var gukjinAsPi: [Bool]
        public var phase: Phase
        public var goCount: [Int]
        public var goScore: [Int]
        public var shakes: [Int]
        public var bombs: [Int]
        public var drawOnly: [Int]
        public var ppeok: [Int]
        public var shown: [[HwatuCard]]
        public var nagari: Int
        public var events: [Event]
        public var pending: Pending?
        /// 끝난 판에만 있다.
        public var result: Result?

        public init(_ s: Matgo.State) {
            dealer = s.dealer
            turn = s.turn
            hands = s.hands
            floor = s.floor
            deck = s.deck
            captured = s.captured
            gukjinAsPi = s.gukjinAsPi
            phase = Phase(s.phase)
            goCount = s.goCount
            goScore = s.goScore
            shakes = s.shakes
            bombs = s.bombs
            drawOnly = s.drawOnly
            ppeok = s.ppeok
            shown = s.shown
            nagari = s.nagari
            events = s.events.map(Event.init)
            pending = s.pending.map(Pending.init)
            result = Matgo.result(s).map(Result.init)
        }
    }

    /// 두 앱이 함께 보는 공개 투영. 손패는 장수만, 더미는 남은 장수만 있고 총통 물음의 월은 없다.
    public struct View: Codable, Equatable, Sendable {
        public var dealer: Int
        public var turn: Int
        public var phase: Phase
        public var floor: [HwatuCard]
        public var captured: [[HwatuCard]]
        public var gukjinAsPi: [Bool]
        public var handCounts: [Int]
        public var deckCount: Int
        public var goCount: [Int]
        public var goScore: [Int]
        public var shakes: [Int]
        public var bombs: [Int]
        public var drawOnly: [Int]
        public var ppeok: [Int]
        public var shown: [[HwatuCard]]
        public var nagari: Int
        public var events: [Event]
        public var result: Result?
    }

    public static func view(_ s: State) -> View {
        var phase = s.phase
        if phase.type == "chongtong" { phase.month = nil }
        return View(dealer: s.dealer, turn: s.turn, phase: phase, floor: s.floor, captured: s.captured,
                    gukjinAsPi: s.gukjinAsPi, handCounts: s.hands.map(\.count), deckCount: s.deck.count,
                    goCount: s.goCount, goScore: s.goScore, shakes: s.shakes, bombs: s.bombs, drawOnly: s.drawOnly,
                    ppeok: s.ppeok, shown: s.shown, nagari: s.nagari, events: s.events, result: s.result)
    }
}

public extension Matgo {
    /// 나눈 직후 상태를 같은 판으로 다시 나누는 48장 순서(`deal`의 반대). 서버 시험에 고정 더미로 넣는다.
    static func dealtOrder(_ s: State) -> [HwatuCard] {
        s.hands[s.dealer] + s.hands[1 - s.dealer] + s.floor + s.deck
    }
}

public extension Matgo.State {
    /// 공개 투영과 내 손패로 만든 그리기 전용 상태. 상대 손패·더미 자리에는 장수만 맞춘 자리표(1월 광)를 넣고,
    /// 내 총통 물음의 월은 내 손패에서 넉 장인 가장 낮은 월로 채운다. 이 상태에 수를 적용하지 않는다.
    init(view v: MatgoWire.View, hand: [HwatuCard], seat: Int) {
        var hands: [[HwatuCard]] = [[], []]
        hands[seat] = hand
        hands[1 - seat] = Array(repeating: .m01Gwang, count: v.handCounts[1 - seat])
        self.init(dealer: v.dealer, hands: hands, floor: v.floor,
                  deck: Array(repeating: .m01Gwang, count: v.deckCount), nagari: v.nagari, rng: 0)
        let myMonth = (1...12).first { m in hand.filter { $0.month == m }.count == 4 } ?? 0
        turn = v.turn
        captured = v.captured
        gukjinAsPi = v.gukjinAsPi
        phase = v.phase.resolved(month: v.phase.seat == seat ? myMonth : 0) ?? .play
        goCount = v.goCount
        goScore = v.goScore
        shakes = v.shakes
        bombs = v.bombs
        drawOnly = v.drawOnly
        ppeok = v.ppeok
        shown = v.shown
        events = v.events.compactMap(\.event)
    }
}
