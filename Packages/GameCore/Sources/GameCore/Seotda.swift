import Foundation

/// 섯다 규칙. 좌석 수가 2–4로 바뀌므로 `Game` 규약을 따르지 않는 값 엔진이고, 섞기는 상태 안의 씨앗 난수로 해서
/// 같은 씨앗·같은 수열이면 늘 같은 판이 된다(20b 서버가 같은 엔진의 기준 수열로 맞춘다).
public enum Seotda {
    public static let id = "seotda"
    public static let rulesVersion = 1
    /// 모든 베팅 금액을 끊는 단위(사용자 결정: 만 원 단위).
    public static let unit = 10_000

    /// 1–10월 각 2장. 광·열끗과 띠(8월은 피)로 맞고와 같은 그림을 쓴다.
    public static let deck: [HwatuCard] = [
        .m01Gwang, .m01Hongdan, .m02Yeol, .m02Hongdan, .m03Gwang, .m03Hongdan, .m04Yeol, .m04Chodan,
        .m05Yeol, .m05Chodan, .m06Yeol, .m06Cheongdan, .m07Yeol, .m07Chodan, .m08Gwang, .m08Pi1,
        .m09Yeol, .m09Cheongdan, .m10Yeol, .m10Cheongdan
    ]

    public enum Move: String, Codable, CaseIterable, Sendable {
        case die, check, call, ttadang, half
    }

    /// 마지막 수(또는 시작)가 낳은 사건. 화면은 이 순서대로 움직임과 소리를 낸다.
    public enum Event: Codable, Equatable, Sendable {
        case ante(seats: [Int], amount: Int)
        /// 패 한 장을 나눴다. 패는 그 사람의 손에만 있다.
        case dealt(seat: Int)
        case bet(seat: Int, move: Move, amount: Int)
        case secondRound
        case showdown(hands: [Int: [HwatuCard]], result: SeotdaShowdown)
        /// 혼자 남아 공개 없이 이겼다.
        case uncontested(seat: Int)
        case rematch(seats: [Int], reason: SeotdaRematchReason)
        /// 이긴 사람이 실제로 받은 돈. 집 좌석이 낀 판에서는 사람 몫이나 집 몫만이다.
        case won(seat: Int, pot: Int)
        case stoodUp(seat: Int)
        case matchOver(winner: Int)
        /// 공개 직전, 그 판의 선부터 방향대로 살아 있는 좌석. 화면은 이 순서로 편다.
        case reveal(order: [Int])
        /// 사람이 이겨 집(컴퓨터) 좌석이 낸 칩이 사라졌다.
        case vanished(amount: Int)
        /// 집 좌석이 이겨 그 사람이 이번 판에 낸 돈을 돌려받았다.
        case refunded(seat: Int, amount: Int)
    }

    public struct State: Codable, Equatable, Sendable {
        public var players: Int
        public var ante: Int
        /// 이번 판에 낸 돈을 뺀 판 칩.
        public var chips: [Int]
        /// 경기에 앉아 있다. 판 칩이 앤티보다 적어지면 판 시작 때 일어난다.
        public var seated: [Bool]
        public var dealer: Int
        /// 참이면 좌석 번호가 커지는 쪽으로 돈다.
        public var clockwise: Bool
        /// 이번 판(재경기 포함)에 살아 있다.
        public var alive: [Bool]
        public var hands: [[HwatuCard]]
        /// 앞에서부터 나눈다.
        public var deck: [HwatuCard]
        public var pot: Int
        /// 이번 판에 낸 돈(앤티와 재경기 전 베팅 포함).
        public var bets: [Int]
        public var roundBets: [Int]
        public var raised: [Bool]
        public var acted: [Bool]
        /// 이번 판에 한 사람이 낼 수 있는 돈(앤티 포함). 판 시작 때 앉은 사람의 판 칩 최솟값이다.
        public var cap: Int
        public var round: Int
        public var turn: Int?
        public var handNumber: Int
        public var rematch: SeotdaRematchReason?
        public var rng: UInt64
        public var events: [Event]
        /// 온라인 판의 집(서버 컴퓨터) 좌석. nil이면 20a처럼 모든 좌석의 칩이 같은 돈이다.
        /// 집 좌석이 있으면 사람이 이길 때 집 칩은 사라지고 집이 이길 때 사람은 낸 돈을 돌려받으며,
        /// 앉은 사람 좌석이 하나 이하가 되면 집 좌석이 남아도 경기가 끝난다.
        public var house: [Bool]?
    }

    /// 씨앗으로 섞어 첫 판을 연다.
    public static func start(chips: [Int], ante: Int, dealer: Int, clockwise: Bool, seed: UInt64, house: [Bool]? = nil) -> State {
        var rng = seed
        let deck = shuffled(&rng)
        return start(chips: chips, ante: ante, dealer: dealer, clockwise: clockwise, deck: deck, rng: rng, house: house)
    }

    /// 첫 판의 더미를 정해 연다(시험·서버 기준 수열). 재경기와 다음 판은 `rng`로 섞는다.
    public static func start(chips: [Int], ante: Int, dealer: Int, clockwise: Bool, deck: [HwatuCard], rng: UInt64 = 0,
                             house: [Bool]? = nil) -> State {
        let n = chips.count
        precondition((2...4).contains(n) && deck.count == 20 && (house == nil || house!.count == n))
        var s = State(players: n, ante: ante, chips: chips, seated: chips.map { $0 >= ante }, dealer: dealer, clockwise: clockwise,
                      alive: Array(repeating: false, count: n), hands: Array(repeating: [], count: n), deck: deck, pot: 0,
                      bets: Array(repeating: 0, count: n), roundBets: Array(repeating: 0, count: n),
                      raised: Array(repeating: false, count: n), acted: Array(repeating: false, count: n),
                      cap: 0, round: 1, turn: nil, handNumber: 0, rematch: nil, rng: rng, events: [], house: house)
        beginHand(&s, deck: deck)
        return s
    }

    public static func currentSeat(_ s: State) -> Int? { s.turn }

    /// 경기가 끝났으면 이긴 좌석. 앉은 사람이 하나면 그 좌석이고, 집 좌석이 있으면 끝났을 때 마지막 사건의 이긴 좌석이다.
    public static func winner(_ s: State) -> Int? {
        if s.house != nil {
            guard s.turn == nil else { return nil }
            for event in s.events.reversed() { if case .matchOver(let winner) = event { return winner } }
            return nil
        }
        let seated = s.seated.indices.filter { s.seated[$0] }
        return seated.count == 1 ? seated[0] : nil
    }

    /// 사람 좌석인가(집 좌석이 없으면 모두 사람이다).
    static func isHuman(_ seat: Int, in s: State) -> Bool { !(s.house?[seat] ?? false) }

    // MARK: 판 시작·나누기

    /// 일어날 사람을 일으키고, 앤티를 걷고, 첫 장을 나눠 첫 바퀴를 연다. `deck`이 없으면 `rng`로 섞는다.
    static func beginHand(_ s: inout State, deck: [HwatuCard]? = nil) {
        s.handNumber += 1
        s.rematch = nil
        for seat in 0..<s.players where s.seated[seat] && s.chips[seat] < s.ante {
            s.seated[seat] = false
            s.events.append(.stoodUp(seat: seat))
        }
        let seated = (0..<s.players).filter { s.seated[$0] }
        let seatedHumans = seated.filter { isHuman($0, in: s) }
        s.alive = s.seated
        s.bets = Array(repeating: 0, count: s.players)
        s.hands = Array(repeating: [], count: s.players)
        // 집 좌석이 있으면 앉은 사람이 하나 이하일 때 컴퓨터가 남아도 경기가 끝난다(설계 20b).
        if seated.count <= 1 || (s.house != nil && seatedHumans.count <= 1) {
            s.turn = nil
            s.alive = Array(repeating: false, count: s.players)
            s.deck = Seotda.deck
            if let winner = seatedHumans.first ?? seated.first { s.events.append(.matchOver(winner: winner)) }
            return
        }
        if !s.seated[s.dealer] { s.dealer = next(after: s.dealer, in: s) { s.seated[$0] } ?? seated[0] }
        s.cap = seated.map { s.chips[$0] }.min() ?? 0
        for seat in seated {
            s.chips[seat] -= s.ante
            s.bets[seat] = s.ante
        }
        s.pot = s.ante * seated.count
        s.events.append(.ante(seats: seated, amount: s.ante))
        s.deck = deck ?? shuffled(&s.rng)
        startRounds(&s)
    }

    /// 살아 있는 사람에게 첫 장을 나누고 첫 바퀴를 연다(새 판과 재경기가 함께 쓴다).
    static func startRounds(_ s: inout State) {
        s.round = 1
        dealOne(&s)
        openRound(&s)
    }

    static func dealOne(_ s: inout State) {
        for seat in order(from: s.dealer, in: s) where s.alive[seat] {
            s.hands[seat].append(s.deck.removeFirst())
            s.events.append(.dealt(seat: seat))
        }
    }

    static func openRound(_ s: inout State) {
        s.roundBets = Array(repeating: 0, count: s.players)
        s.raised = Array(repeating: false, count: s.players)
        s.acted = Array(repeating: false, count: s.players)
        s.turn = s.alive[s.dealer] ? s.dealer : next(after: s.dealer, in: s) { s.alive[$0] }
    }

    /// 선부터 방향대로 모든 좌석.
    static func order(from start: Int, in s: State) -> [Int] {
        (0..<s.players).map { k in s.clockwise ? (start + k) % s.players : (start - k + s.players) % s.players }
    }

    static func next(after seat: Int, in s: State, where ok: (Int) -> Bool) -> Int? {
        order(from: seat, in: s).dropFirst().first(where: ok)
    }

    static func shuffled(_ rng: inout UInt64) -> [HwatuCard] {
        var cards = deck
        for i in stride(from: cards.count - 1, to: 0, by: -1) {
            let j = Int(next(&rng) % UInt64(i + 1))
            cards.swapAt(i, j)
        }
        return cards
    }

    /// SplitMix64. 맞고 엔진과 같은 수열이다.
    static func next(_ state: inout UInt64) -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
