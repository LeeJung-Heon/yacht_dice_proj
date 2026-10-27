import Foundation

/// 수 목록이 곧 판이다. 상태는 처음부터 다시 적용해 만들며, 디코드도 같은 길을 지나 신뢰 경계를 지킨다.
public struct MoveLog<G: Game>: Codable, Equatable, Sendable {
    public private(set) var moves: [G.Move]
    public private(set) var state: G.State

    public private(set) var rulesVersion: Int
    public private(set) var opening: Opening?
    public var isLegacy: Bool { rulesVersion == G.legacyRulesVersion }
    public var needsOpening: Bool { !isLegacy && opening == nil }

    public init() { self.init(opening: .standard) }
    public init(opening: Opening) {
        precondition((0..<G.seatCount).contains(opening.firstSeat))
        rulesVersion = G.rulesVersion
        self.opening = opening
        moves = []
        state = G.initial(opening)
    }

    public static func awaitingOpening() -> Self {
        var log = Self()
        log.opening = nil
        return log
    }

    @discardableResult
    public mutating func open(_ opening: Opening) -> Bool {
        guard needsOpening, moves.isEmpty, (0..<G.seatCount).contains(opening.firstSeat) else { return false }
        self.opening = opening
        state = G.initial(opening)
        return true
    }

    /// 규칙에 맞으면 더하고 참, 아니면 그대로 두고 거짓.
    @discardableResult
    public mutating func append(_ move: G.Move) -> Bool {
        guard !needsOpening, G.canApply(move, to: state) else { return false }
        moves.append(move)
        state = G.apply(move, to: state)
        return true
    }

    public var isFinished: Bool { G.outcome(state) != nil }

    enum CodingKeys: String, CodingKey { case rulesVersion, opening, moves }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .rulesVersion) ?? 1
        guard version == G.rulesVersion || version == G.legacyRulesVersion else {
            throw RulesVersionError(expected: G.rulesVersion, actual: version)
        }
        let moves = try container.decode([G.Move].self, forKey: .moves)
        self.init()
        rulesVersion = version
        opening = try container.decodeIfPresent(Opening.self, forKey: .opening)
        guard !isLegacy || opening == nil,
              opening.map({ (0..<G.seatCount).contains($0.firstSeat) }) ?? true,
              !needsOpening || moves.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .opening, in: container, debugDescription: "여는 수가 올바르지 않다")
        }
        state = G.initial(opening ?? .standard)
        for (index, move) in moves.enumerated() {
            guard append(move) else {
                throw DecodingError.dataCorruptedError(forKey: .moves, in: container,
                                                       debugDescription: "\(index)번째 수를 적용할 수 없다")
            }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rulesVersion, forKey: .rulesVersion)
        try container.encodeIfPresent(opening, forKey: .opening)
        try container.encode(moves, forKey: .moves)
    }

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }
    public static func decoded(from data: Data) throws -> Self { try JSONDecoder().decode(Self.self, from: data) }
}
