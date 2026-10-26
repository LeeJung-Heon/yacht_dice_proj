/// 세 라운드의 아홉 발 합계와 한 발씩의 연장으로 승부한다.
public enum Archery: Game {
    public static let id = "archery"
    public static let displayName = "활쏘기"
    public static let seatCount = 2
    public static let rulesVersion = 1

    public struct Shot: Codable, Equatable, Sendable {
        public let yaw: Int
        public let pitch: Int
        public let power: Int
        public let holdMillis: Int
        public init(yaw: Int, pitch: Int, power: Int, holdMillis: Int) {
            self.yaw = yaw; self.pitch = pitch; self.power = power; self.holdMillis = holdMillis
        }
    }

    public enum Move: Codable, Equatable, Sendable {
        case start(seed: UInt32, firstSeat: Int)
        case shoot(Shot)
    }

    public struct Wind: Codable, Equatable, Sendable {
        public let x: Int
        public let z: Int
        public init(x: Int, z: Int) { self.x = x; self.z = z }
    }

    public struct Impact: Codable, Equatable, Sendable {
        public let x: Int
        public let y: Int
        public init(x: Int, y: Int) { self.x = x; self.y = y }
    }

    public struct Result: Codable, Equatable, Sendable {
        public let seat: Int
        public let round: Int
        public let turnIndex: Int
        public let shot: Shot
        public let impact: Impact?
        public let points: Int
        public let centerDistance: Int
    }

    public struct State: Codable, Equatable, Sendable {
        public internal(set) var seed: UInt32?
        public internal(set) var firstSeat = 0
        public internal(set) var round = 1
        public internal(set) var roundScores = Array(repeating: [[Int](), [Int]()], count: 3)
        public internal(set) var overtime: [[Result]] = []
        public internal(set) var nextSeat = 0
        public internal(set) var lastResult: Result?
        public internal(set) var outcome: Outcome?
        public internal(set) var turnIndex = 0
        public var totals: [Int] {
            (0..<2).map { seat in roundScores.reduce(0) { $0 + $1[seat].reduce(0, +) } }
        }
        public func shotsTaken(by seat: Int) -> Int {
            guard (0..<2).contains(seat) else { return 0 }
            return roundScores.reduce(0) { $0 + $1[seat].count }
                + overtime.flatMap { $0 }.filter { $0.seat == seat }.count
        }
    }

    public static func initial() -> State { State() }
    public static func currentSeat(_ state: State) -> Int? {
        state.seed == nil || state.outcome != nil ? nil : state.nextSeat
    }
    public static func outcome(_ state: State) -> Outcome? { state.outcome }

    public static func canApply(_ move: Move, to state: State) -> Bool {
        switch move {
        case .start(_, let firstSeat):
            return state.seed == nil && (0..<2).contains(firstSeat)
        case .shoot(let shot):
            return state.seed != nil && state.outcome == nil && valid(shot)
        }
    }

    static func valid(_ shot: Shot) -> Bool {
        (-4500...4500).contains(shot.yaw) && (-1500...6000).contains(shot.pitch)
            && (0...1000).contains(shot.power) && (0...60_000).contains(shot.holdMillis)
    }

    public static func apply(_ move: Move, to state: State) -> State {
        guard canApply(move, to: state) else { return state }
        switch move {
        case .start(let seed, let firstSeat):
            var next = state
            next.seed = seed; next.firstSeat = firstSeat; next.nextSeat = firstSeat
            return next
        case .shoot(let shot):
            return record(impact: resolve(shot, in: state), shot: shot, in: state)
        }
    }

    /// 비행 계산과 분리해 점수와 차례를 갱신한다.
    static func record(impact: Impact?, shot: Shot, in state: State) -> State {
        guard canApply(.shoot(shot), to: state) else { return state }
        var next = state
        let scored = score(impact: impact)
        let result = Result(seat: state.nextSeat, round: state.round, turnIndex: state.turnIndex,
                            shot: shot, impact: impact, points: scored.points, centerDistance: scored.centerDistance)
        next.lastResult = result
        next.turnIndex += 1
        next.nextSeat = 1 - state.nextSeat
        if state.round <= 3 {
            next.roundScores[state.round - 1][state.nextSeat].append(scored.points)
            if next.turnIndex.isMultiple(of: 6) {
                if state.round == 3, next.totals[0] != next.totals[1] {
                    next.outcome = .win(seat: next.totals[0] > next.totals[1] ? 0 : 1)
                } else {
                    next.round += 1
                    next.nextSeat = next.round.isMultiple(of: 2) ? 1 - next.firstSeat : next.firstSeat
                }
            }
        } else {
            if next.overtime.count < state.round - 3 { next.overtime.append([]) }
            next.overtime[state.round - 4].append(result)
            let pair = next.overtime[state.round - 4]
            if pair.count == 2 {
                let a = pair[0], b = pair[1]
                if a.points != b.points {
                    next.outcome = .win(seat: a.points > b.points ? a.seat : b.seat)
                } else if a.points > 0, squaredDistance(a.impact) != squaredDistance(b.impact) {
                    next.outcome = .win(seat: squaredDistance(a.impact) < squaredDistance(b.impact) ? a.seat : b.seat)
                } else {
                    next.round += 1
                    next.nextSeat = next.round.isMultiple(of: 2) ? 1 - next.firstSeat : next.firstSeat
                }
            }
        }
        return next
    }

    // 작업 2에서 결정적 비행 계산으로 교체한다.
    static func resolve(_ shot: Shot, in state: State) -> Impact? { Impact(x: 0, y: 0) }

    public static func distance(round: Int) -> Int { round <= 1 ? 20_000 : round == 2 ? 40_000 : 60_000 }

    public static func score(impact: Impact?) -> (points: Int, centerDistance: Int) {
        let squared = squaredDistance(impact)
        guard squared != Int.max else { return (0, Int.max) }
        let radius = integerRoot(squared)
        return (squared <= 610 * 610 ? max(1, 10 - radius / 61) : 0, radius)
    }

    static func squaredDistance(_ impact: Impact?) -> Int {
        guard let impact, (-1_000_000...1_000_000).contains(impact.x),
              (-1_000_000...1_000_000).contains(impact.y) else { return Int.max }
        return impact.x * impact.x + impact.y * impact.y
    }

    static func integerRoot(_ value: Int) -> Int {
        guard value > 0 else { return 0 }
        var x = value, y = (x + 1) / 2
        while y < x { x = y; y = (x + value / x) / 2 }
        return x
    }

    static func mixed(_ value: UInt64) -> UInt64 {
        var z = value &+ 0x9e3779b97f4a7c15
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }

    public static func wind(seed: UInt32, round: Int, turn: Int) -> Wind {
        guard round >= 2 else { return Wind(x: 0, z: 0) }
        let input = UInt64(seed) ^ (UInt64(clamping: round) &* 0x9e3779b9)
            ^ (round == 2 ? 0 : UInt64(clamping: turn) &* 0x85ebca6b)
        let random = mixed(input)
        let magnitude = (round == 2 ? 1200 : 2000) + Int(random % (round == 2 ? 801 : 1801))
        let z = Int((random >> 16) % UInt64(magnitude / 2 + 1)) - magnitude / 4
        let x = integerRoot(magnitude * magnitude - z * z) * (random & 1 == 0 ? 1 : -1)
        return Wind(x: x, z: z)
    }
}
