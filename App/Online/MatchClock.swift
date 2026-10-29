import Foundation

/// 서버 시계의 원문 모형이다. 초 단위 표시는 화면에서만 계산한다.
struct MatchClock: Codable, Equatable, Sendable {
    enum Phase: String, Codable, Sendable { case opening, play }
    /// `last`는 3–4좌석 판에서 사람이 하나만 남아 끝난 경우다.
    enum Reason: String, Codable, Sendable { case timeout, away, void, last }
    struct End: Codable, Equatable, Sendable { let reason: Reason; let winner: Int? }
    var phase: Phase
    var actors: [Int]
    var limitMs: Int
    var deadline: Date?
    var leftMs: Int?
    var turnMissed: Bool
    var misses: [Int]
    var present: [Bool]
    var seen: [Date?]
    var awayUsedMs: [Int]
    var awaySince: [Date?]
    var started: Bool
    var end: End?
    /// 3–4좌석 판에만 있다: 빠진 좌석과 컴퓨터 좌석.
    var dropped: [Bool]?
    var bots: [Bool]?
    /// 서버가 빠진 좌석마다 남긴 이유다. 옛 시계에는 없을 수 있다.
    var dropReasons: [String?]?

    init(phase: Phase = .opening, actors: [Int] = [0, 1], limitMs: Int = 8000, deadline: Date? = nil,
         leftMs: Int? = nil, turnMissed: Bool = false, misses: [Int] = [0, 0], present: [Bool] = [false, false],
         seen: [Date?] = [nil, nil], awayUsedMs: [Int] = [0, 0], awaySince: [Date?] = [nil, nil],
         started: Bool = false, end: End? = nil) {
        self.phase = phase; self.actors = actors; self.limitMs = limitMs; self.deadline = deadline; self.leftMs = leftMs
        self.turnMissed = turnMissed; self.misses = misses; self.present = present; self.seen = seen
        self.awayUsedMs = awayUsedMs; self.awaySince = awaySince; self.started = started; self.end = end
    }
    private enum CodingKeys: String, CodingKey {
        case phase, actors, limitMs, deadline, leftMs, turnMissed, misses, present, seen, awayUsedMs, awaySince, started, end
        case dropped, bots, dropReasons
    }
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        phase = try c.decode(Phase.self, forKey: .phase)
        actors = try c.decode([Int].self, forKey: .actors)
        limitMs = try c.decode(Int.self, forKey: .limitMs)
        deadline = try c.decodeIfPresent(String.self, forKey: .deadline).map(ClockDate.parse)
        leftMs = try c.decodeIfPresent(Int.self, forKey: .leftMs)
        turnMissed = try c.decode(Bool.self, forKey: .turnMissed)
        misses = try c.decode([Int].self, forKey: .misses)
        present = try c.decode([Bool].self, forKey: .present)
        seen = try c.decode([String?].self, forKey: .seen).map { try $0.map(ClockDate.parse) }
        awayUsedMs = try c.decode([Int].self, forKey: .awayUsedMs)
        awaySince = try c.decode([String?].self, forKey: .awaySince).map { try $0.map(ClockDate.parse) }
        started = try c.decode(Bool.self, forKey: .started)
        end = try c.decodeIfPresent(End.self, forKey: .end)
        dropped = try c.decodeIfPresent([Bool].self, forKey: .dropped)
        bots = try c.decodeIfPresent([Bool].self, forKey: .bots)
        dropReasons = try c.decodeIfPresent([String?].self, forKey: .dropReasons)
        // 좌석 수는 2–4이고 좌석별 배열은 모두 같은 길이다. 2좌석 시계에는 dropped·bots가 없다.
        let seats = misses.count
        guard (2...4).contains(seats),
              [present.count, seen.count, awayUsedMs.count, awaySince.count].allSatisfy({ $0 == seats }),
              [dropped?.count, bots?.count, dropReasons?.count].allSatisfy({ $0 == nil || $0 == seats }),
              actors.allSatisfy({ (0..<seats).contains($0) }), Set(actors).count == actors.count, limitMs > 0,
              misses.allSatisfy({ $0 >= 0 }), awayUsedMs.allSatisfy({ $0 >= 0 }),
              end?.winner.map({ (0..<seats).contains($0) }) ?? true else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "경기 시계의 좌석이 맞지 않는다"))
        }
    }
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(phase, forKey: .phase); try c.encode(actors, forKey: .actors); try c.encode(limitMs, forKey: .limitMs)
        try c.encode(deadline.map(ClockDate.string), forKey: .deadline); try c.encode(leftMs, forKey: .leftMs)
        try c.encode(turnMissed, forKey: .turnMissed); try c.encode(misses, forKey: .misses); try c.encode(present, forKey: .present)
        try c.encode(seen.map { $0.map(ClockDate.string) }, forKey: .seen)
        try c.encode(awayUsedMs, forKey: .awayUsedMs); try c.encode(awaySince.map { $0.map(ClockDate.string) }, forKey: .awaySince)
        try c.encode(started, forKey: .started); try c.encode(end, forKey: .end)
        try c.encodeIfPresent(dropped, forKey: .dropped); try c.encodeIfPresent(bots, forKey: .bots)
        try c.encodeIfPresent(dropReasons, forKey: .dropReasons)
    }
}

enum ClockDate {
    static func parse(_ text: String) throws -> Date {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = f.date(from: text) { return date }
        f.formatOptions = [.withInternetDateTime]
        guard let date = f.date(from: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "서버 시각을 읽을 수 없다"))
        }
        return date
    }
    static func string(_ date: Date) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }
}

struct ServerEnd: Equatable, Sendable {
    let reason: MatchClock.Reason
    let winnerSeat: Int?
}

/// 행의 수 개수와 수정 시각으로 늦게 온 시계가 다음 차례에 적용되지 않게 한다.
struct ClockUpdate: Equatable, Sendable {
    let clock: MatchClock
    let status: String
    let winnerSeat: Int?
    let serverNow: Date?
    var eventCount: Int? = nil
    var revision: Date? = nil
    var sentAt: Date? = nil
    var receivedAt: Date? = nil
    var receivedInstant: ContinuousClock.Instant? = nil
    var sentInstant: ContinuousClock.Instant? = nil
    var endReason: MatchClock.Reason? = nil

    var serverEnd: ServerEnd? {
        guard status == "finished" || status == "abandoned", let reason = endReason ?? clock.end?.reason else { return nil }
        return ServerEnd(reason: reason, winnerSeat: reason == .void ? nil : winnerSeat ?? clock.end?.winner)
    }
}

/// 각 구독자가 마지막 시계를 복원하며, 끝난 판은 늦은 진행 상태로 돌아가지 않는다.
final class MatchClockChannel: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: ClockUpdate?
    private var subscribers: [UUID: AsyncStream<ClockUpdate>.Continuation] = [:]
    init(_ initial: ClockUpdate? = nil) { latest = initial }
    var stream: AsyncStream<ClockUpdate> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let id = UUID()
            continuation.onTermination = { [weak self] _ in _ = self?.lock.withLock { self?.subscribers.removeValue(forKey: id) } }
            lock.withLock { subscribers[id] = continuation; if let latest { continuation.yield(latest) } }
        }
    }
    func send(_ update: ClockUpdate) {
        lock.withLock {
            var accepted = update
            if let latest {
                if latest.serverEnd != nil { return }
                let olderRevision = latest.revision.flatMap { old in update.revision.map { $0 < old } } ?? false
                let olderCount = latest.eventCount.flatMap { old in update.eventCount.map { $0 < old } } ?? false
                if (olderRevision || olderCount), update.serverEnd == nil {
                    guard update.serverNow != nil else { return }
                    // Realtime이 RPC 응답을 앞질러도 새 시각 표본까지 버리면 복귀 입력이 잠긴다.
                    // 경기 상태는 최신 행, 왕복 표본은 실제 RPC의 발신·수신 시각을 보존한다.
                    accepted = ClockUpdate(clock: latest.clock, status: latest.status, winnerSeat: latest.winnerSeat,
                                           serverNow: update.serverNow, eventCount: latest.eventCount, revision: latest.revision,
                                           sentAt: update.sentAt, receivedAt: update.receivedAt,
                                           receivedInstant: update.receivedInstant, sentInstant: update.sentInstant,
                                           endReason: latest.endReason)
                }
                if latest == accepted { return }
            }
            latest = accepted
            for continuation in subscribers.values { continuation.yield(accepted) }
        }
    }
}
