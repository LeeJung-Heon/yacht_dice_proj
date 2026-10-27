import Foundation

/// 한 판의 이벤트 로그. 저장·복원·리플레이·(P3의) 재접속이 전부 이것 하나로 처리된다.
public struct MatchLog: Equatable, Codable, Sendable {
    public static let formatVersion = 1
    public static let rulesVersion = 2

    public struct Opening: Codable, Equatable, Sendable {
        public let firstSeat: Int
        public let seed: UInt32
        public init(firstSeat: Int, seed: UInt32) { self.firstSeat = firstSeat; self.seed = seed }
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

    enum CodingKeys: String, CodingKey { case formatVersion, rulesVersion, opening, playerCount, events }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try c.decode(Int.self, forKey: .formatVersion)
        rulesVersion = try c.decodeIfPresent(Int.self, forKey: .rulesVersion) ?? 1
        playerCount = try c.decode(Int.self, forKey: .playerCount)
        opening = try c.decodeIfPresent(Opening.self, forKey: .opening)
        events = try c.decode([Event].self, forKey: .events)
        guard (1...Self.rulesVersion).contains(rulesVersion) else { throw DecodingFailure.unsupportedRulesVersion(rulesVersion) }
        guard (1...YachtCore.maxPlayers).contains(playerCount) else { throw DecodingFailure.invalidPlayerCount(playerCount) }
        guard opening.map({ (0..<playerCount).contains($0.firstSeat) }) ?? true,
              !isLegacy || opening == nil, !needsOpening || events.isEmpty else { throw DecodingFailure.invalidOpening }
    }

    /// 매번 처음부터 접는다. 한 판은 최대 수백 이벤트라 비용이 문제되지 않는다.
    /// 캐시를 두면 캐시 무효화 버그가 리플레이 정확성을 갉아먹는다.
    public var state: GameState { GameState.replaying(events, playerCount: playerCount, firstPlayer: firstPlayer) }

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

        var state = GameState(playerCount: log.playerCount, firstPlayer: log.firstPlayer)
        for (index, event) in log.events.enumerated() {
            guard state.canApply(event) else {
                throw DecodingFailure.corruptedLog(eventIndex: index)
            }
            state = state.applying(event)
        }
        return log
    }
}
