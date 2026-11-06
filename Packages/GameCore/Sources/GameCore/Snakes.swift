import Foundation

/// 뱀주사위게임 규칙. 좌석 수가 2–4로 바뀌므로 `Game` 규약을 따르지 않는 값 엔진이고, 두 눈은 상태 안의 씨앗 난수로 뽑거나
/// 밖에서 넣을 수 있어 같은 씨앗·같은 눈 수열이면 늘 같은 판이 된다(온라인 서버가 정한 눈을 같은 엔진으로 재생한다).
public enum Snakes {
    public static let id = "snakes"
    public static let rulesVersion = 1
    /// 정확히 닿아야 이기는 마지막 칸.
    public static let goal = 100
    /// 물놀이장의 파도는 이 바퀴마다 친다.
    public static let waveEvery = 3

    /// 다섯 맵(사용자 결정 2026-11-06).
    public enum MapID: String, Codable, CaseIterable, Sendable {
        case gym, ice, pool, workshop, moon
    }

    /// 두 주사위의 눈.
    public struct Dice: Codable, Equatable, Sendable {
        public var a: Int
        public var b: Int
        public init(_ a: Int, _ b: Int) { self.a = a; self.b = b }
        public var sum: Int { a + b }
        public var isDouble: Bool { a == b }
    }

    /// 파도에 밀린 말.
    public struct Push: Codable, Equatable, Sendable {
        public var seat: Int
        public var from: Int
        public var to: Int
        public init(seat: Int, from: Int, to: Int) { self.seat = seat; self.from = from; self.to = to }
    }

    /// 마지막 굴림(또는 시작)이 낳은 사건. 화면은 이 순서대로 움직임과 소리를 낸다.
    public enum Event: Codable, Equatable, Sendable {
        /// 이 좌석의 차례가 열렸다.
        case turn(seat: Int)
        case rolled(seat: Int, dice: Dice)
        /// 밟은 칸들(`walkPath`).
        case walked(seat: Int, path: [Int])
        /// 100을 넘쳐 되돌아왔다.
        case bounced(seat: Int)
        /// 빙판 다음 칸부터 끝까지 미끄러졌다.
        case iceSlid(seat: Int, path: [Int])
        case climbed(seat: Int, from: Int, to: Int)
        case descended(seat: Int, from: Int, to: Int)
        /// 컨베이어로 두 칸 더 갔다.
        case conveyed(seat: Int, path: [Int])
        /// 분화구에서 한 칸 뒤로 갔다.
        case cratered(seat: Int, from: Int, to: Int)
        /// 그 칸에 함께 선 모든 좌석(오름차순).
        case stacked(cell: Int, seats: [Int])
        case double(seat: Int)
        /// 마친 바퀴 수.
        case roundEnded(round: Int)
        /// 물놀이장의 파도(밀린 말이 없어도 친다).
        case wave(pushes: [Push])
        case won(seat: Int)
        /// 그 좌석이 판에서 나갔다(말이 빠지고 차례를 받지 않는다).
        case left(seat: Int)
        /// 사람이 하나만 남아(컴퓨터 좌석을 모르면 좌석이 하나만 남아) 그 좌석이 이기고 끝났다.
        case lastStanding(seat: Int)
    }

    public struct State: Codable, Equatable, Sendable {
        public var map: MapID
        public var players: Int
        /// 선(첫 차례) 좌석.
        public var first: Int
        /// 참이면 좌석 번호가 커지는 쪽으로 돈다.
        public var clockwise: Bool
        public var positions: [Int]
        public var turn: Int?
        /// 마친 바퀴 수.
        public var rounds: Int
        public var rolls: Int
        /// 마지막 굴림의 눈.
        public var dice: Dice?
        public var winner: Int?
        public var rng: UInt64
        /// 마지막 굴림(또는 시작)이 낳은 사건만.
        public var events: [Event]
        /// 온라인 판의 컴퓨터 좌석. 기기 안 판(21a)은 nil이다.
        public var bots: [Bool]? = nil
        /// 나간 좌석을 나간 차례대로. 21a 저장에는 없다.
        public var left: [Int]? = nil
    }

    /// 첫 판. 모든 말이 1칸에서 함께 출발하고 선부터 굴린다.
    public static func start(map: MapID, players: Int, first: Int, clockwise: Bool, seed: UInt64, bots: [Bool]? = nil) -> State {
        precondition((2...4).contains(players) && (0..<players).contains(first) && (bots == nil || bots?.count == players))
        return State(map: map, players: players, first: first, clockwise: clockwise, positions: Array(repeating: 1, count: players),
                     turn: first, rounds: 0, rolls: 0, dice: nil, winner: nil, rng: seed, events: [.turn(seat: first)], bots: bots)
    }

    /// 선부터 방향대로, 나간 좌석을 뺀 좌석.
    public static func active(_ s: State) -> [Int] {
        let left = s.left ?? []
        return order(s).filter { !left.contains($0) }
    }

    /// 순위: 이긴 좌석이 1등, 남은 다른 좌석은 1 + (이긴 좌석이 있으면 1) + (이긴 좌석 밖에서 칸이 더 높은 남은 좌석 수)이고,
    /// i번째(0부터)로 나간 좌석은 `players − i`등이다.
    public static func ranks(_ s: State) -> [Int] {
        let left = s.left ?? []
        var ranks = Array(repeating: 0, count: s.players)
        for (index, seat) in left.enumerated() { ranks[seat] = s.players - index }
        let remaining = (0..<s.players).filter { !left.contains($0) }
        for seat in remaining {
            if seat == s.winner { ranks[seat] = 1; continue }
            let ahead = remaining.filter { $0 != s.winner && s.positions[$0] > s.positions[seat] }.count
            ranks[seat] = 1 + (s.winner == nil ? 0 : 1) + ahead
        }
        return ranks
    }

    /// 선부터 방향대로 모든 좌석.
    public static func order(_ s: State) -> [Int] {
        (0..<s.players).map { k in s.clockwise ? (s.first + k) % s.players : (s.first - k + s.players) % s.players }
    }

    public static func currentSeat(_ s: State) -> Int? { s.turn }

    public static func winner(_ s: State) -> Int? { s.winner }

    /// 물놀이장이면 파도까지 남은 바퀴, 다른 맵은 nil.
    public static func wavesIn(_ s: State) -> Int? {
        s.map == .pool ? waveEvery - s.rounds % waveEvery : nil
    }

    /// 상태의 씨앗 수열로 두 눈을 뽑는다.
    public static func dice(_ rng: inout UInt64) -> Dice {
        let a = 1 + Int(next(&rng) % 6)
        let b = 1 + Int(next(&rng) % 6)
        return Dice(a, b)
    }

    /// 상태의 씨앗으로 두 눈을 뽑아 굴린다.
    public static func roll(_ s: State) -> State {
        guard s.winner == nil, s.turn != nil else { return s }
        var next = s
        let d = dice(&next.rng)
        return apply(d, to: next)
    }

    /// SplitMix64(섯다·맞고 엔진과 같은 수열).
    static func next(_ state: inout UInt64) -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 칸의 자리. 1칸은 아래 왼쪽(줄 0, 칸 0)이고 줄마다 방향이 바뀌어 100칸은 위 왼쪽(줄 9, 칸 0)이다.
    public static func grid(_ cell: Int) -> (row: Int, column: Int) {
        let index = cell - 1
        let row = index / 10
        let offset = index % 10
        return (row, row % 2 == 0 ? offset : 9 - offset)
    }

    /// 그 칸에서 `steps`만큼 갈 때 밟는 칸을 차례로 담는다. 100을 넘치면 100까지 간 뒤 남은 만큼 되돌아온 칸까지 담는다.
    public static func walkPath(from cell: Int, steps: Int) -> [Int] {
        var path: [Int] = []
        var at = cell
        var forward = true
        for _ in 0..<max(0, steps) {
            if forward && at == goal { forward = false }
            at += forward ? 1 : -1
            path.append(at)
        }
        return path
    }
}
