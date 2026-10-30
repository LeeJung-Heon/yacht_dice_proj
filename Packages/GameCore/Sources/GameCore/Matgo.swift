import Foundation

/// 2인 맞고. 손패 10·바닥 8·더미 20, 7점부터 고·스톱, 표준 족보·배수(설계 문서 P19 "결정한 것 — 규칙").
/// 상태는 더미 순서까지 든 값이고, 섞기·다시 나누기는 상태 안의 씨앗 난수로 해서 같은 씨앗·같은 수열이면 늘 같은 판이다.
public enum Matgo: Game {
    public static let id = "matgo"
    public static let displayName = "맞고"
    public static let seatCount = 2
    public static let rulesVersion = 1
    public static let handSize = 10
    public static let floorSize = 8
    public static let goThreshold = 7
    public static let maxNagari = 8

    public enum Move: Codable, Hashable, Sendable {
        case play(HwatuCard, shake: Bool)
        case bomb(month: Int)
        /// 폭탄 뒤 손에서 내지 않고 더미만 뒤집는다.
        case flip
        case choose(HwatuCard)
        case gukjin(asPi: Bool)
        case go
        case stop
        case chongtong(win: Bool)
    }

    public enum Event: Codable, Equatable, Sendable {
        /// 손에서 낸 패(폭탄이면 석 장). 화면이 손 → 바닥 움직임을 그린다.
        case played(seat: Int, cards: [HwatuCard])
        /// 더미에서 뒤집은 패.
        case flipped(seat: Int, card: HwatuCard)
        /// 바닥(과 방금 낸·뒤집은 패)에서 먹은 패로 옮긴 패.
        case captured(seat: Int, cards: [HwatuCard])
        case ppeok(seat: Int, month: Int)
        case jjok(seat: Int)
        case ttadak(seat: Int)
        case sseul(seat: Int)
        case stolePi(from: Int, card: HwatuCard)
        case shake(seat: Int, cards: [HwatuCard])
        case bomb(seat: Int, month: Int)
        case go(seat: Int, count: Int)
        case nagari(multiplier: Int)
    }

    public enum Phase: Codable, Equatable, Sendable {
        case chongtong(seat: Int, month: Int)
        case play
        /// 바닥의 같은 월 두 장 중 하나를 고른다. `played`는 낸 패나 뒤집은 패다.
        case chooseFloor(seat: Int, played: HwatuCard, options: [HwatuCard])
        case gukjin(seat: Int)
        case goStop(seat: Int)
        case finished(winner: Int, chongtong: Bool)
    }

    /// 한 차례의 중간 값. 고르기를 기다리는 동안 낸 패·뒤집은 패는 손·바닥·더미 어디에도 없고 여기에 있다.
    public struct Pending: Codable, Equatable, Sendable {
        public enum Stage: Codable, Equatable, Sendable {
            /// 낸 패의 짝을 고르는 중.
            case played
            /// 뒤집은 패의 짝을 고르는 중.
            case flipped
            /// 이 차례에 가져온 국진의 쓰임을 고르는 중.
            case gukjin
        }
        public var stage: Stage
        /// 손에서 낸 한 장(흔들기 포함). 폭탄·뒤집기만 하는 차례는 nil이다.
        public var played: HwatuCard?
        /// 낸 패가 놓일 때 바닥의 같은 월 장수(0–2). 3장이었으면 이미 가져왔으므로 nil이다.
        public var floorMatches: Int?
        /// 낸 패와 짝지을 바닥 패.
        public var target: HwatuCard?
        public var flipped: HwatuCard?
        /// 이 차례에 상대 피를 가져올 횟수.
        public var steals = 0
        public var tookGukjin = false

        /// 손·바닥·더미·먹은 패 밖에 잠시 있는 패.
        public var held: [HwatuCard] {
            var cards: [HwatuCard] = []
            if let played { cards.append(played) }
            if stage == .flipped, let flipped { cards.append(flipped) }
            return cards
        }
    }

    public struct State: Codable, Equatable, Sendable {
        public var dealer: Int
        public var hands: [[HwatuCard]]
        public var floor: [HwatuCard]
        /// 앞에서부터 뒤집는다.
        public var deck: [HwatuCard]
        public var captured: [[HwatuCard]] = [[], []]
        public var gukjinAsPi: [Bool] = [false, false]
        public var turn: Int
        public var phase: Phase = .play
        public var goCount: [Int] = [0, 0]
        /// 마지막으로 고를 부를 때의 점수. 고 뒤에는 이보다 올라야 다시 고·스톱을 묻는다.
        public var goScore: [Int] = [0, 0]
        public var shakes: [Int] = [0, 0]
        public var bombs: [Int] = [0, 0]
        public var drawOnly: [Int] = [0, 0]
        /// 뻑으로 석 장이 묶인 월.
        public var ppeok: [Int] = []
        /// 흔들어 보인 패.
        public var shown: [[HwatuCard]] = [[], []]
        /// 쌓인 나가리 배수(1·2·4·8).
        public var nagari: Int
        public var rng: UInt64
        /// 마지막 수가 낳은 사건.
        public var events: [Event] = []
        public var pending: Pending?

        public init(dealer: Int, hands: [[HwatuCard]], floor: [HwatuCard], deck: [HwatuCard], nagari: Int = 1, rng: UInt64) {
            self.dealer = dealer
            self.hands = hands
            self.floor = floor
            self.deck = deck
            self.turn = dealer
            self.nagari = nagari
            self.rng = rng
        }
    }

    // MARK: 나누기

    public static func initial(_ opening: Opening) -> State {
        var rng = UInt64(opening.seed) &* 0x9E37_79B9_7F4A_7C15 &+ 0xD1B5_4A32_D192_ED03
        let deck = shuffled(&rng)
        return deal(deck: deck, dealer: opening.firstSeat, nagari: 1, rng: rng)
    }

    /// 선에게 앞 10장, 상대에게 다음 10장, 바닥 8장, 나머지는 더미다. 바닥에 같은 월 넉 장이 깔리면 `rng`로 다시 섞는다.
    public static func deal(deck: [HwatuCard], dealer: Int, nagari: Int, rng: UInt64) -> State {
        var rng = rng
        var deck = deck
        while Dictionary(grouping: deck[20..<28], by: \.month).values.contains(where: { $0.count == 4 }) {
            deck = shuffled(&rng)
        }
        var hands: [[HwatuCard]] = [[], []]
        hands[dealer] = Array(deck[0..<10])
        hands[1 - dealer] = Array(deck[10..<20])
        var state = State(dealer: dealer, hands: hands, floor: Array(deck[20..<28]), deck: Array(deck[28...]),
                          nagari: nagari, rng: rng)
        state.phase = chongtongPhase(state, seats: [dealer, 1 - dealer]) ?? .play
        return state
    }

    /// 주어진 좌석 순서대로 처음 손패에 같은 월 넉 장이 있는 사람을 찾는다(월이 여럿이면 낮은 월).
    static func chongtongPhase(_ state: State, seats: [Int]) -> Phase? {
        for seat in seats {
            if let month = (1...12).first(where: { m in state.hands[seat].filter { $0.month == m }.count == 4 }) {
                return .chongtong(seat: seat, month: month)
            }
        }
        return nil
    }

    static func shuffled(_ rng: inout UInt64) -> [HwatuCard] {
        var cards = HwatuCard.allCases
        for i in stride(from: cards.count - 1, to: 0, by: -1) {
            let j = Int(next(&rng) % UInt64(i + 1))
            cards.swapAt(i, j)
        }
        return cards
    }

    /// SplitMix64.
    static func next(_ state: inout UInt64) -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    // MARK: Game

    public static func currentSeat(_ state: State) -> Int? {
        switch state.phase {
        case .chongtong(let seat, _), .chooseFloor(let seat, _, _), .gukjin(let seat), .goStop(let seat): seat
        case .play: state.turn
        case .finished: nil
        }
    }

    public static func outcome(_ state: State) -> Outcome? {
        if case .finished(let winner, _) = state.phase { return .win(seat: winner) }
        return nil
    }

    public static func canApply(_ move: Move, to state: State) -> Bool {
        legalMoves(state).contains(move)
    }

    public static func legalMoves(_ state: State) -> [Move] {
        switch state.phase {
        case .chongtong: return [.chongtong(win: true), .chongtong(win: false)]
        case .chooseFloor(_, _, let options): return options.map { .choose($0) }
        case .gukjin: return [.gukjin(asPi: false), .gukjin(asPi: true)]
        case .goStop: return [.go, .stop]
        case .finished: return []
        case .play:
            let seat = state.turn
            if state.drawOnly[seat] > 0 { return [.flip] }
            let hand = state.hands[seat]
            var moves: [Move] = []
            for card in hand {
                moves.append(.play(card, shake: false))
                if canShake(card, state: state) { moves.append(.play(card, shake: true)) }
            }
            for month in Set(hand.map(\.month)).sorted() where canBomb(month, state: state) {
                moves.append(.bomb(month: month))
            }
            return moves
        }
    }

    /// 손에 같은 월 석 장 이상이고 바닥에 그 월이 없다.
    public static func canShake(_ card: HwatuCard, state: State) -> Bool {
        state.hands[state.turn].filter { $0.month == card.month }.count >= 3
            && !state.floor.contains { $0.month == card.month }
    }

    /// 손에 같은 월 석 장이고 바닥에 그 월이 한 장이다.
    public static func canBomb(_ month: Int, state: State) -> Bool {
        state.hands[state.turn].filter { $0.month == month }.count == 3
            && state.floor.filter { $0.month == month }.count == 1
    }

    public static func apply(_ move: Move, to state: State) -> State {
        guard canApply(move, to: state) else { return state }
        var s = state
        s.events = []
        MatgoTurn.apply(move, to: &s)
        return s
    }

    /// 지금 먹은 패의 점수.
    public static func score(_ state: State, seat: Int) -> MatgoScore {
        MatgoScore.score(state.captured[seat], gukjinAsPi: state.gukjinAsPi[seat])
    }
}
