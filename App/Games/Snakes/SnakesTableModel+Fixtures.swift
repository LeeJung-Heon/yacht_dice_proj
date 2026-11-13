import Foundation
import GameCore

/// 판 화면을 짓고 시험하는 고정 장면. 모두 `Snakes.start` 뒤 위치·차례를 고치고 정한 눈을 `apply`해 만든 실제 상태이고, 내 좌석은 0이다.
/// UI 시험은 실행 인자 `-snakesFixture <rawValue>`로 연다(화면 연결은 Codex).
enum SnakesFixtureScene: String, CaseIterable {
    case introGym = "intro-gym", introIce = "intro-ice", introPool = "intro-pool", introWorkshop = "intro-workshop", introMoon = "intro-moon"
    case twoMyTurn = "two-my-turn", threeMyTurn = "three-my-turn", fourMyTurn = "four-my-turn", opponentTurn = "opponent-turn"
    case climb, descend, double, bounce, stackFour = "stack-four", iceSlide = "ice-slide", wave, conveyor, crater
    case won, lost, wonFour = "won-four"
    case rewardCapped = "reward-capped"
    /// 온라인(21b): 판돈 1만 원 4인 판. 내 차례(두 시계), 상대 자리 비움, 상대 나감, 나가기 확인, 이긴 결과, 내가 나간 결과, 혼자 남아 이김.
    case onlineMyTurn = "online-my-turn", onlineAway = "online-away", onlineLeft = "online-left", onlineLeave = "online-leave"
    case onlineResultWin = "online-result-win", onlineResultLost = "online-result-lost", onlineLast = "online-last"

    private static let man = 10_000

    var isOnline: Bool { rawValue.hasPrefix("online-") }

    /// 온라인 장면의 좌석: 사람은 나·하늘·바다, 컴퓨터는 하나면 "컴퓨터", 여럿이면 좌석 순 "컴퓨터 1"…이다.
    static func onlinePlayers(_ bots: [Bool]) -> [SnakesSession.Seat] {
        var humans = ["나", "하늘", "바다", "들"].makeIterator()
        let computers = bots.filter { $0 }.count
        var number = 0
        return bots.map { isBot in
            if isBot { number += 1; return .init(name: computers == 1 ? "컴퓨터" : "컴퓨터 \(number)", isComputer: true) }
            return .init(name: humans.next() ?? "손님", isComputer: false)
        }
    }

    /// 사람 둘·컴퓨터 둘(나·컴퓨터 1·하늘·컴퓨터 2)과 사람 셋·컴퓨터 하나(나·하늘·바다·컴퓨터).
    private static let pairBots = [false, true, false, true], trioBots = [false, false, false, true]

    static func players(_ count: Int) -> [SnakesSession.Seat] {
        [SnakesSession.Seat(name: "나", isComputer: false)]
            + (1..<count).map { SnakesSession.Seat(name: count == 2 ? "컴퓨터" : "컴퓨터 \($0)", isComputer: true) }
    }

    private static func table(_ map: Snakes.MapID, players: Int = 2, positions: [Int]? = nil, turn: Int = 0, rounds: Int = 0,
                              bots: [Bool]? = nil) -> Snakes.State {
        var s = Snakes.start(map: map, players: players, first: 0, clockwise: true, seed: 11, bots: bots)
        if let positions { s.positions = positions }
        s.turn = turn
        s.rounds = rounds
        return s
    }

    private static func rolled(_ s: Snakes.State, _ a: Int, _ b: Int) -> Snakes.State { Snakes.apply(Snakes.Dice(a, b), to: s) }

    /// 장면의 엔진 상태.
    var state: Snakes.State {
        typealias T = SnakesFixtureScene
        switch self {
        case .introGym: return T.table(.gym)
        case .introIce: return T.table(.ice)
        case .introPool: return T.table(.pool)
        case .introWorkshop: return T.table(.workshop)
        case .introMoon: return T.table(.moon)
        case .twoMyTurn: return T.rolled(T.table(.gym, positions: [12, 20], turn: 1), 1, 3)
        case .threeMyTurn: return T.rolled(T.table(.gym, players: 3, positions: [12, 20, 33], turn: 2), 1, 2)
        case .fourMyTurn: return T.rolled(T.table(.gym, players: 4, positions: [12, 20, 33, 45], turn: 3), 2, 3)
        case .opponentTurn: return T.rolled(T.table(.gym, positions: [12, 20]), 1, 3)
        case .climb: return T.rolled(T.table(.gym), 2, 3)
        case .descend: return T.rolled(T.table(.gym, positions: [25, 1]), 2, 3)
        case .double: return T.rolled(T.table(.gym), 2, 2)
        case .bounce: return T.rolled(T.table(.gym, positions: [99, 1]), 1, 2)
        case .stackFour: return T.rolled(T.table(.gym, players: 4, positions: [1, 5, 5, 5]), 1, 3)
        case .iceSlide: return T.rolled(T.table(.ice, positions: [24, 1]), 1, 2)
        case .wave: return T.rolled(T.table(.pool, players: 4, positions: [24, 39, 68, 45], turn: 3, rounds: 2), 2, 3)
        case .conveyor: return T.rolled(T.table(.workshop, positions: [28, 1]), 1, 3)
        case .crater: return T.rolled(T.table(.moon, positions: [30, 1]), 1, 2)
        case .won: return T.rolled(T.table(.gym, positions: [98, 40]), 1, 1)
        case .lost: return T.rolled(T.table(.gym, positions: [40, 98], turn: 1), 1, 1)
        case .wonFour, .rewardCapped: return T.rolled(T.table(.gym, players: 4, positions: [98, 40, 40, 12]), 1, 1)
        case .onlineMyTurn, .onlineAway, .onlineLeave:
            return T.rolled(T.table(.gym, players: 4, positions: [12, 20, 33, 45], turn: 3, bots: T.pairBots), 2, 3)
        case .onlineLeft:
            return Snakes.leave(1, from: T.table(.ice, players: 4, positions: [12, 20, 33, 45], turn: 2, bots: T.trioBots))
        case .onlineResultWin: return T.rolled(T.table(.gym, players: 4, positions: [98, 40, 40, 12], bots: T.trioBots), 1, 1)
        case .onlineResultLost:
            return Snakes.leave(0, from: T.table(.pool, players: 4, positions: [12, 20, 33, 45], turn: 1, bots: T.trioBots))
        case .onlineLast:
            return Snakes.leave(2, from: T.table(.moon, players: 4, positions: [30, 80, 20, 90], turn: 1, bots: T.pairBots))
        }
    }

    var isIntro: Bool { rawValue.hasPrefix("intro-") }

    private var result: SnakesTableModel.Result? {
        let s = state
        switch self {
        case .won: return .init(won: true, reward: 5_000, ranking: SnakesSession.ranking(s))
        case .lost: return .init(won: false, reward: nil, ranking: SnakesSession.ranking(s))
        case .wonFour: return .init(won: true, reward: 15_000, ranking: SnakesSession.ranking(s))
        case .rewardCapped: return .init(won: true, reward: 0, ranking: SnakesSession.ranking(s), rewardLimit: .init(today: 500_000, cap: 500_000))
        case .onlineResultWin: return .init(won: true, reward: nil, ranking: SnakesSession.ranking(s), net: 2 * Self.man)
        case .onlineResultLost: return .init(won: false, reward: nil, ranking: SnakesSession.ranking(s), net: -Self.man)
        case .onlineLast: return .init(won: true, reward: nil, ranking: SnakesSession.ranking(s), net: Self.man)
        default: return nil
        }
    }

    var model: SnakesTableModel {
        let s = state
        guard isOnline, let bots = s.bots else {
            return SnakesSession.model(s, mySeat: 0, players: Self.players(s.players), introSeen: !isIntro, result: result)
        }
        var present: [Int: Bool] = [:]
        for seat in bots.indices where !bots[seat] { present[seat] = !(self == .onlineAway && seat == 2) }
        var model = SnakesSession.model(view: SnakesWire.State(s), mySeat: 0, players: Self.onlinePlayers(bots), introSeen: true, result: result,
                                        online: .init(stake: Self.man, present: present))
            ?? SnakesSession.model(s, mySeat: 0, players: Self.onlinePlayers(bots), introSeen: true, result: result)
        // 사람 좌석에는 자릿수가 다른 눈에 띄는 보유금을 싣는다.
        for index in model.seats.indices where !model.seats[index].isComputer {
            model.seats[index].money = FixtureSeatMoneyBackend.money[model.seats[index].seat]
        }
        if ProcessInfo.processInfo.arguments.contains("-p22LongNames") {
            for index in model.seats.indices {
                model.seats[index].name = "가나다라마바사아자차카타"
                model.seats[index].isComputer = false
                model.seats[index].money = FixtureSeatMoneyBackend.money[index]
            }
        }
        return model
    }

    /// 녹화할 맵과 경로를 고르되 실제 주사위와 엔진 사건으로 재생한다.
    func model(arguments: [String]) -> SnakesTableModel {
        guard self == .climb || self == .descend || self == .stackFour else { return model }
        func argument(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        guard let raw = argument("-snakesFixtureMap"), let map = Snakes.MapID(rawValue: raw) else { return model }
        let state: Snakes.State
        if self == .stackFour {
            state = Self.rolled(Self.table(map, players: 4, positions: [1, 5, 5, 5]), 1, 3)
        } else {
            let board = SnakesMap.of(map)
            let routes = self == .climb ? board.ups : board.downs
            let from = if let raw = argument("-snakesFixtureFrom") { Int(raw) } else { routes.keys.min() }
            guard let from, routes[from] != nil else { return model }
            state = Self.rolled(Self.table(map, positions: [from - 5, 1]), 2, 3)
        }
        return SnakesSession.model(state, mySeat: 0, players: Self.players(state.players), introSeen: true, result: nil)
    }

    /// 온라인 장면의 시계: 차례 좌석은 30초 가운데 18초가 남았고, 자리 비움 장면의 하늘은 300초 가운데 45초가 남았다.
    var clock: SnakesClockReading? {
        guard isOnline else { return nil }
        let turnSeat = state.turn
        let turn = OpeningSession.Countdown(deadline: .now.advanced(by: .seconds(18)), total: .seconds(30))
        let away = OpeningSession.Countdown(deadline: .now.advanced(by: .seconds(45)), total: .seconds(300))
        let scene = self
        return SnakesClockReading(turn: { $0 == turnSeat ? turn : nil }, away: { scene == .onlineAway && $0 == 2 ? away : nil })
    }
}
