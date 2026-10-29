import Foundation
import GameCore

/// 둘 다 낸 뒤의 손만 포함한다. 아직 내지 않은 손은 이 JSON에 들어오지 않는다.
struct OpeningStatus: Codable, Equatable, Sendable {
    struct Reveal: Codable, Equatable, Sendable {
        let round: Int
        let hands: [Int]
    }
    var round: Int
    var thrown: [Bool]
    var last: Reveal?
    var winner: Int?
    var firstSeat: Int?
    var seed: UInt32?
    /// 3–4좌석 판에만 있다: 이번 판에 내는 좌석, 직전 판의 공개 손(안 낸 좌석은 nil), 다시 내는 까닭
    /// ("allSame"·"allThree"), 방향을 고를 사람, 고른 방향(1 시계, -1 반시계).
    var active: [Int]?
    var lastHands: [Int?]?
    var redo: String?
    var chooser: Int?
    var direction: Int?
    static let initial = OpeningStatus(round: 1, thrown: [false, false])

    var decision: Opening? {
        guard let firstSeat, (0..<thrown.count).contains(firstSeat), let seed else { return nil }
        return Opening(firstSeat: firstSeat, seed: seed)
    }

    /// RPC 응답과 폴링이 늦게 돌아와도 새 상태를 과거로 되돌리지 않는다.
    func isOlder(than other: Self) -> Bool {
        if other.decision != nil { return decision == nil }
        if round != other.round { return round < other.round }
        if other.winner != nil && winner == nil { return true }
        return zip(thrown, other.thrown).contains { !$0 && $1 }
    }
}

/// 다시 구독하면 마지막 상태를 받는다. 판과 가위바위보 화면은 독립적으로 구독할 수 있다.
final class OpeningStatusChannel: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: OpeningStatus?
    private var continuations: [UUID: AsyncStream<OpeningStatus>.Continuation] = [:]

    init(_ initial: OpeningStatus? = nil) { latest = initial }

    var stream: AsyncStream<OpeningStatus> {
        let id = UUID()
        return AsyncStream { continuation in
            continuation.onTermination = { [weak self] _ in
                _ = self?.lock.withLock { self?.continuations.removeValue(forKey: id) }
            }
            lock.withLock {
                continuations[id] = continuation
                if let latest { continuation.yield(latest) }
            }
        }
    }

    /// 좌석 수(2–4)가 맞고 지금 상태보다 새로우면 받는다.
    static func accepts(_ status: OpeningStatus, after latest: OpeningStatus?) -> Bool {
        (2...4).contains(status.thrown.count) && status.round > 0
            && status != latest && (latest.map { !status.isOlder(than: $0) } ?? true)
    }

    func send(_ status: OpeningStatus) {
        lock.withLock {
            guard Self.accepts(status, after: latest) else { return }
            latest = status
            for continuation in continuations.values { continuation.yield(status) }
        }
    }

    deinit { for continuation in continuations.values { continuation.finish() } }
}

enum OpeningTransportError: String, LocalizedError {
    case unavailable = "가위바위보에 연결하지 못했다"
    case alreadyThrown = "already thrown"
    case notWinner = "only winner can choose"
    case closed = "opening is decided"
    var errorDescription: String? { rawValue }
}

/// SQL 심판과 같은 규칙. 실제 서버 대신 두 테스트 전송이 함께 쓴다.
final class InMemoryOpeningReferee: @unchecked Sendable {
    let updates = OpeningStatusChannel(.initial)
    private let lock = NSLock()
    private var status = OpeningStatus.initial
    private var hands: [Hand?] = [nil, nil]
    private let seed: UInt32?
    init(seed: UInt32?) { self.seed = seed }

    func throwHand(_ hand: Hand, seat: Int) throws -> OpeningStatus {
        try lock.withLock {
            guard status.winner == nil, status.firstSeat == nil else { throw OpeningTransportError.closed }
            guard hands[seat] == nil else { throw OpeningTransportError.alreadyThrown }
            hands[seat] = hand; status.thrown[seat] = true
            if let a = hands[0], let b = hands[1] {
                status.last = .init(round: status.round, hands: [a.rawValue, b.rawValue])
                status.winner = Hand.winner(a, b)
                if status.winner == nil {
                    status.round += 1; status.thrown = [false, false]; hands = [nil, nil]
                }
            }
            updates.send(status)
            return status
        }
    }

    func chooseFirst(_ first: Bool, seat: Int) throws -> OpeningStatus {
        try lock.withLock {
            guard status.firstSeat == nil else { throw OpeningTransportError.closed }
            guard status.winner == seat else { throw OpeningTransportError.notWinner }
            status.firstSeat = first ? seat : 1 - seat
            status.seed = seed ?? .random(in: .min ... .max)
            updates.send(status)
            return status
        }
    }
}
