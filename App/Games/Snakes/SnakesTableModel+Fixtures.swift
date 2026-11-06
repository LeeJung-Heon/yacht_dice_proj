import Foundation
import GameCore

/// 판 화면을 짓고 시험하는 고정 장면. 모두 `Snakes.start` 뒤 위치·차례를 고치고 정한 눈을 `apply`해 만든 실제 상태이고, 내 좌석은 0이다.
/// UI 시험은 실행 인자 `-snakesFixture <rawValue>`로 연다(화면 연결은 Codex).
enum SnakesFixtureScene: String, CaseIterable {
    case introGym = "intro-gym", introIce = "intro-ice", introPool = "intro-pool", introWorkshop = "intro-workshop", introMoon = "intro-moon"
    case twoMyTurn = "two-my-turn", threeMyTurn = "three-my-turn", fourMyTurn = "four-my-turn", opponentTurn = "opponent-turn"
    case climb, descend, double, bounce, stackFour = "stack-four", iceSlide = "ice-slide", wave, conveyor, crater
    case won, lost, wonFour = "won-four"

    static func players(_ count: Int) -> [SnakesSession.Seat] {
        [SnakesSession.Seat(name: "나", isComputer: false)]
            + (1..<count).map { SnakesSession.Seat(name: count == 2 ? "컴퓨터" : "컴퓨터 \($0)", isComputer: true) }
    }

    private static func table(_ map: Snakes.MapID, players: Int = 2, positions: [Int]? = nil, turn: Int = 0, rounds: Int = 0) -> Snakes.State {
        var s = Snakes.start(map: map, players: players, first: 0, clockwise: true, seed: 11)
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
        case .wonFour: return T.rolled(T.table(.gym, players: 4, positions: [98, 40, 40, 12]), 1, 1)
        }
    }

    var isIntro: Bool { rawValue.hasPrefix("intro-") }

    private var result: SnakesTableModel.Result? {
        let s = state
        switch self {
        case .won: return .init(won: true, reward: 5_000, ranking: SnakesSession.ranking(s))
        case .lost: return .init(won: false, reward: nil, ranking: SnakesSession.ranking(s))
        case .wonFour: return .init(won: true, reward: 15_000, ranking: SnakesSession.ranking(s))
        default: return nil
        }
    }

    var model: SnakesTableModel {
        let s = state
        return SnakesSession.model(s, mySeat: 0, players: Self.players(s.players), introSeen: !isIntro, result: result)
    }
}
