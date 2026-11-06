import Foundation

/// 서버(plpgsql)와 앱이 주고받는 뱀주사위 JSON. 키 이름을 여기서 고정하고 nil은 키를 빼서, Swift가 연관값 enum에 자동으로 만드는
/// Codable 모양에 서버가 묶이지 않게 한다. 숨길 정보가 없어 상태는 씨앗만 빼고 그대로 서버 `log.snakes`이자 앱의 view다.
public enum SnakesWire {
    /// 사건 하나. `type`은 Swift 사건 이름 그대로(`iceSlid`·`roundEnded`·`lastStanding` 꼴)이고 그 사건에 쓰는 키만 둔다.
    public struct Event: Codable, Equatable, Sendable {
        public var type: String
        public var seat: Int?
        public var dice: Snakes.Dice?
        public var path: [Int]?
        public var from: Int?
        public var to: Int?
        public var cell: Int?
        public var seats: [Int]?
        public var round: Int?
        public var pushes: [Snakes.Push]?

        public init(type: String, seat: Int? = nil, dice: Snakes.Dice? = nil, path: [Int]? = nil, from: Int? = nil, to: Int? = nil,
                    cell: Int? = nil, seats: [Int]? = nil, round: Int? = nil, pushes: [Snakes.Push]? = nil) {
            self.type = type; self.seat = seat; self.dice = dice; self.path = path; self.from = from; self.to = to
            self.cell = cell; self.seats = seats; self.round = round; self.pushes = pushes
        }

        public init(_ e: Snakes.Event) {
            switch e {
            case .turn(let seat): self.init(type: "turn", seat: seat)
            case .rolled(let seat, let dice): self.init(type: "rolled", seat: seat, dice: dice)
            case .walked(let seat, let path): self.init(type: "walked", seat: seat, path: path)
            case .bounced(let seat): self.init(type: "bounced", seat: seat)
            case .iceSlid(let seat, let path): self.init(type: "iceSlid", seat: seat, path: path)
            case .climbed(let seat, let from, let to): self.init(type: "climbed", seat: seat, from: from, to: to)
            case .descended(let seat, let from, let to): self.init(type: "descended", seat: seat, from: from, to: to)
            case .conveyed(let seat, let path): self.init(type: "conveyed", seat: seat, path: path)
            case .cratered(let seat, let from, let to): self.init(type: "cratered", seat: seat, from: from, to: to)
            case .stacked(let cell, let seats): self.init(type: "stacked", cell: cell, seats: seats)
            case .double(let seat): self.init(type: "double", seat: seat)
            case .roundEnded(let round): self.init(type: "roundEnded", round: round)
            case .wave(let pushes): self.init(type: "wave", pushes: pushes)
            case .won(let seat): self.init(type: "won", seat: seat)
            case .left(let seat): self.init(type: "left", seat: seat)
            case .lastStanding(let seat): self.init(type: "lastStanding", seat: seat)
            }
        }

        /// 엔진 사건. 이름을 모르거나 필요한 키가 없으면 nil이다.
        public var event: Snakes.Event? {
            switch type {
            case "turn": seat.map { .turn(seat: $0) }
            case "rolled": seat.flatMap { s in dice.map { .rolled(seat: s, dice: $0) } }
            case "walked": seat.flatMap { s in path.map { .walked(seat: s, path: $0) } }
            case "bounced": seat.map { .bounced(seat: $0) }
            case "iceSlid": seat.flatMap { s in path.map { .iceSlid(seat: s, path: $0) } }
            case "climbed": seat.flatMap { s in from.flatMap { f in to.map { .climbed(seat: s, from: f, to: $0) } } }
            case "descended": seat.flatMap { s in from.flatMap { f in to.map { .descended(seat: s, from: f, to: $0) } } }
            case "conveyed": seat.flatMap { s in path.map { .conveyed(seat: s, path: $0) } }
            case "cratered": seat.flatMap { s in from.flatMap { f in to.map { .cratered(seat: s, from: f, to: $0) } } }
            case "stacked": cell.flatMap { c in seats.map { .stacked(cell: c, seats: $0) } }
            case "double": seat.map { .double(seat: $0) }
            case "roundEnded": round.map { .roundEnded(round: $0) }
            case "wave": pushes.map { .wave(pushes: $0) }
            case "won": seat.map { .won(seat: $0) }
            case "left": seat.map { .left(seat: $0) }
            case "lastStanding": seat.map { .lastStanding(seat: $0) }
            default: nil
            }
        }
    }

    /// 엔진 상태에서 씨앗(`rng`)만 뺀 같은 이름의 필드.
    public struct State: Codable, Equatable, Sendable {
        public var map: Snakes.MapID
        public var players: Int
        public var first: Int
        public var clockwise: Bool
        public var positions: [Int]
        public var turn: Int?
        public var rounds: Int
        public var rolls: Int
        public var dice: Snakes.Dice?
        public var winner: Int?
        public var events: [Event]
        public var bots: [Bool]?
        public var left: [Int]?

        public init(_ s: Snakes.State) {
            map = s.map; players = s.players; first = s.first; clockwise = s.clockwise; positions = s.positions; turn = s.turn
            rounds = s.rounds; rolls = s.rolls; dice = s.dice; winner = s.winner; events = s.events.map(Event.init); bots = s.bots; left = s.left
        }

        /// 엔진 상태. 사건 하나라도 읽지 못하면 nil이다.
        public func state(rng: UInt64 = 0) -> Snakes.State? {
            let decoded = events.compactMap(\.event)
            guard decoded.count == events.count else { return nil }
            return Snakes.State(map: map, players: players, first: first, clockwise: clockwise, positions: positions, turn: turn,
                                rounds: rounds, rolls: rolls, dice: dice, winner: winner, rng: rng, events: decoded, bots: bots, left: left)
        }
    }
}
