import Foundation

/// 한 판의 이벤트 로그. 저장·복원·리플레이·(P3의) 재접속이 전부 이것 하나로 처리된다.
public struct MatchLog: Equatable, Codable, Sendable {
    public static let formatVersion = 1
    public static let rulesVersion = 2

    public struct Opening: Codable, Equatable, Sendable {
        public let firstSeat: Int
        public let seed: UInt32
        /// 3–4인 판에서 서버가 정한 차례 방향(1 시계, -1 반시계). 2인 판에는 키가 없고, 받은 그대로 다시 쓴다.
        public let direction: Int?
        public init(firstSeat: Int, seed: UInt32, direction: Int? = nil) {
            self.firstSeat = firstSeat; self.seed = seed; self.direction = direction
        }
        public var turnDirection: Int { direction ?? 1 }
    }

    /// 서버 시계가 빠뜨린 좌석. `at`은 그때까지 로그에 쌓인 사건 수라, 그 사건부터 그 좌석을 건너뛴다.
    public struct Drop: Codable, Equatable, Sendable {
        public let seat: Int
        public let at: Int
        public init(seat: Int, at: Int) { self.seat = seat; self.at = at }
    }
    public private(set) var rulesVersion: Int
    public private(set) var opening: Opening?
    public var isLegacy: Bool { rulesVersion < 2 }
    public var needsOpening: Bool { !isLegacy && opening == nil && playerCount > 1 }
    public var firstPlayer: Int { opening?.firstSeat ?? 0 }


    public enum DecodingFailure: Error, Equatable {
        case unsupportedVersion(Int)
        case invalidPlayerCount(Int)
        case corruptedLog(eventIndex: Int)
        case invalidOpening
        case unsupportedRulesVersion(Int)
    }

    public private(set) var formatVersion: Int
    public private(set) var playerCount: Int
    public private(set) var events: [Event]
    /// 서버만 쓴다. 키가 없던 로그는 다시 써도 키가 생기지 않는다(2인 판의 바이트가 그대로다).
    private var dropList: [Drop]?
    public var drops: [Drop] { dropList ?? [] }

    public init(playerCount: Int) {
        self.rulesVersion = Self.rulesVersion
        self.opening = Opening(firstSeat: 0, seed: 0)
        self.formatVersion = Self.formatVersion
        self.playerCount = playerCount
        self.events = []
    }

    public static func awaitingOpening(playerCount: Int) -> Self {
        var log = Self(playerCount: playerCount)
        log.opening = nil
        return log
    }

    @discardableResult
    public mutating func open(_ opening: Opening) -> Bool {
        guard needsOpening, events.isEmpty, (0..<playerCount).contains(opening.firstSeat) else { return false }
        self.opening = opening
        return true
    }

    public mutating func append(_ event: Event) {
        guard !needsOpening else { return }
        events.append(event)
    }

    /// 서버가 쓴 빠짐을 받는다. 지금 아는 빠짐이 앞에 그대로 있고 새 빠짐이 지금 사건 수 안에 있어야 받는다.
    /// 아는 것과 같으면 아무것도 바꾸지 않아 빠짐 키가 없던 로그는 그대로 키가 없다. 사건이 새 빠짐과 맞는지는 부른 쪽이 본다.
    @discardableResult
    public mutating func adoptDrops(_ incoming: [Drop]) -> Bool {
        guard incoming.count >= drops.count, Array(incoming.prefix(drops.count)) == drops,
              incoming.allSatisfy({ (0..<playerCount).contains($0.seat) && (0...events.count).contains($0.at) }),
              Set(incoming.map(\.seat)).count == incoming.count else { return false }
        if incoming.count > drops.count { dropList = incoming }
        return true
    }

    enum CodingKeys: String, CodingKey { case formatVersion, rulesVersion, opening, playerCount, events, drops }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try c.decode(Int.self, forKey: .formatVersion)
        rulesVersion = try c.decodeIfPresent(Int.self, forKey: .rulesVersion) ?? 1
        playerCount = try c.decode(Int.self, forKey: .playerCount)
        opening = try c.decodeIfPresent(Opening.self, forKey: .opening)
        events = try c.decode([Event].self, forKey: .events)
        dropList = try c.decodeIfPresent([Drop].self, forKey: .drops)
        guard (1...Self.rulesVersion).contains(rulesVersion) else { throw DecodingFailure.unsupportedRulesVersion(rulesVersion) }
        guard (1...YachtCore.maxPlayers).contains(playerCount) else { throw DecodingFailure.invalidPlayerCount(playerCount) }
        guard opening.map({ (0..<playerCount).contains($0.firstSeat) }) ?? true,
              !isLegacy || opening == nil, !needsOpening || events.isEmpty else { throw DecodingFailure.invalidOpening }
        guard [nil, 1, -1].contains(opening?.direction) else { throw DecodingFailure.invalidOpening }
        guard drops.allSatisfy({ (0..<playerCount).contains($0.seat) && (0...events.count).contains($0.at) }),
              Set(drops.map(\.seat)).count == drops.count else { throw DecodingFailure.invalidOpening }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(formatVersion, forKey: .formatVersion)
        try c.encode(rulesVersion, forKey: .rulesVersion)
        try c.encodeIfPresent(opening, forKey: .opening)
        try c.encode(playerCount, forKey: .playerCount)
        try c.encode(events, forKey: .events)
        try c.encodeIfPresent(dropList, forKey: .drops)
    }

    /// 매번 처음부터 접는다. 한 판은 최대 수백 이벤트라 비용이 문제되지 않는다.
    /// 캐시를 두면 캐시 무효화 버그가 리플레이 정확성을 갉아먹는다.
    public var state: GameState {
        GameState.replaying(events, playerCount: playerCount, firstPlayer: firstPlayer,
                            direction: opening?.turnDirection ?? 1, drops: drops)
    }

    public var isFinished: Bool { state.phase == .finished }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// 저장 파일은 신뢰할 수 없는 입력이다. JSON 구조가 멀쩡해도 내용이 깨져 있을 수 있고,
    /// 그런 로그를 그대로 돌려주면 나중에 state를 읽는 순간 프로세스가 죽는다.
    /// 여기서 끝까지 재생해보고, 안 되면 던진다.
    public static func decoded(from data: Data) throws -> MatchLog {
        let log = try JSONDecoder().decode(MatchLog.self, from: data)
        guard log.formatVersion == Self.formatVersion else {
            throw DecodingFailure.unsupportedVersion(log.formatVersion)
        }
        guard (1...YachtCore.maxPlayers).contains(log.playerCount) else {
            throw DecodingFailure.invalidPlayerCount(log.playerCount)
        }

        var state = GameState(playerCount: log.playerCount, firstPlayer: log.firstPlayer, direction: log.opening?.turnDirection ?? 1)
        for (index, event) in log.events.enumerated() {
            state = state.applyingDrops(log.drops, through: index)
            guard state.canApply(event) else {
                throw DecodingFailure.corruptedLog(eventIndex: index)
            }
            state = state.applying(event)
        }
        return log
    }
}
