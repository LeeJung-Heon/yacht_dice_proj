import Foundation
import GameCore
import Supabase

/// 서버가 돌려주는 온라인 사과 게임의 한 순간(`apple_state`·`apple_clear`·`apple_done`의 응답). `board`는 부른 좌석의 서버 판이고,
/// 다른 좌석은 점수·신고·나감만 싣는다. 시각은 서버 시각이다.
struct AppleSnapshot: Decodable, Equatable, Sendable {
    /// `matches.status`.
    enum Status: String, Codable, Sendable { case playing, finished, abandoned }
    /// 끝난 이유. `time`·`done`은 `log.apple.ending`이고 `away`·`last`·`void`는 `clock.end.reason`이다.
    enum Ending: String, Codable, Sendable { case time, done, away, last, void }

    var seat: Int
    /// `matches.event_count`. 지우기·신고·나감·끝마다 오른다.
    var revision: Int
    var status: Status
    var board: AppleGame.State
    var scores: [Int]
    var done: [Bool]
    var left: [Bool]
    var startsAt: Date
    var endsAt: Date
    var ending: Ending?
    /// 끝난 판의 좌석별 순위(1부터, 동점은 같은 순위). 진행 중이거나 무효인 판은 nil이다.
    var ranks: [Int]?
    /// 이 요청을 서버가 받아들였는가. `apple_clear`·`apple_done` 응답에만 있다.
    var applied: Bool?

    init(seat: Int, revision: Int, status: Status, board: AppleGame.State, scores: [Int], done: [Bool], left: [Bool],
         startsAt: Date, endsAt: Date, ending: Ending? = nil, ranks: [Int]? = nil, applied: Bool? = nil) {
        self.seat = seat; self.revision = revision; self.status = status; self.board = board; self.scores = scores
        self.done = done; self.left = left; self.startsAt = startsAt; self.endsAt = endsAt; self.ending = ending
        self.ranks = ranks; self.applied = applied
    }

    private enum CodingKeys: String, CodingKey {
        case seat, revision, status, board, scores, done, left, startsAt, endsAt, ending, ranks, applied
    }

    /// 판은 `AppleGame.State`의 디코딩(크기·칸 값·점수 검사)을 거치고, 좌석은 2–4이며 좌석별 배열은 모두 같은 길이다.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(seat: try c.decode(Int.self, forKey: .seat), revision: try c.decode(Int.self, forKey: .revision),
                  status: try c.decode(Status.self, forKey: .status), board: try c.decode(AppleGame.State.self, forKey: .board),
                  scores: try c.decode([Int].self, forKey: .scores), done: try c.decode([Bool].self, forKey: .done),
                  left: try c.decode([Bool].self, forKey: .left),
                  startsAt: try ClockDate.parse(c.decode(String.self, forKey: .startsAt)),
                  endsAt: try ClockDate.parse(c.decode(String.self, forKey: .endsAt)),
                  ending: try c.decodeIfPresent(Ending.self, forKey: .ending), ranks: try c.decodeIfPresent([Int].self, forKey: .ranks),
                  applied: try c.decodeIfPresent(Bool.self, forKey: .applied))
        let seats = scores.count
        guard (2...4).contains(seats), done.count == seats, left.count == seats, (0..<seats).contains(seat), revision >= 0,
              scores.allSatisfy({ $0 >= 0 }), ranks.map({ $0.count == seats && $0.allSatisfy { (1...seats).contains($0) } }) ?? true,
              endsAt > startsAt else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "사과 판 스냅샷의 좌석이 맞지 않는다"))
        }
    }
}

/// 판 행 방송의 `log.apple`. 다른 좌석의 점수·신고·나감과 앱이 끝낸 판의 이유(`time`·`done`)를 읽는다. 좌석별 판은 싣지 않는다.
struct AppleWire: Codable, Equatable, Sendable {
    var rulesVersion: Int
    var columns: Int
    var rows: Int
    var startsAt: Date
    var endsAt: Date
    var scores: [Int]
    var done: [Bool]
    var left: [Bool]
    var ending: AppleSnapshot.Ending?

    init(rulesVersion: Int = AppleGame.rulesVersion, columns: Int, rows: Int, startsAt: Date, endsAt: Date, scores: [Int],
         done: [Bool], left: [Bool], ending: AppleSnapshot.Ending? = nil) {
        self.rulesVersion = rulesVersion; self.columns = columns; self.rows = rows; self.startsAt = startsAt; self.endsAt = endsAt
        self.scores = scores; self.done = done; self.left = left; self.ending = ending
    }

    /// 판 기록 전체(`{"apple": …}`)에서 읽는다. 사과 판이 없거나 모양이 틀리면 nil이다.
    static func decode(log: Data) -> AppleWire? {
        struct Log: Decodable { let apple: AppleWire }
        return try? JSONDecoder().decode(Log.self, from: log).apple
    }

    private enum CodingKeys: String, CodingKey {
        case rulesVersion, columns, rows, startsAt, endsAt, scores, done, left, ending
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(rulesVersion: try c.decode(Int.self, forKey: .rulesVersion), columns: try c.decode(Int.self, forKey: .columns),
                  rows: try c.decode(Int.self, forKey: .rows), startsAt: try ClockDate.parse(c.decode(String.self, forKey: .startsAt)),
                  endsAt: try ClockDate.parse(c.decode(String.self, forKey: .endsAt)), scores: try c.decode([Int].self, forKey: .scores),
                  done: try c.decode([Bool].self, forKey: .done), left: try c.decode([Bool].self, forKey: .left),
                  ending: try c.decodeIfPresent(AppleSnapshot.Ending.self, forKey: .ending))
        let seats = scores.count
        guard (2...4).contains(seats), done.count == seats, left.count == seats, columns > 0, rows > 0,
              scores.allSatisfy({ $0 >= 0 }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "사과 판 기록의 좌석이 맞지 않는다"))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(rulesVersion, forKey: .rulesVersion); try c.encode(columns, forKey: .columns); try c.encode(rows, forKey: .rows)
        try c.encode(ClockDate.string(startsAt), forKey: .startsAt); try c.encode(ClockDate.string(endsAt), forKey: .endsAt)
        try c.encode(scores, forKey: .scores); try c.encode(done, forKey: .done); try c.encode(left, forKey: .left)
        try c.encode(ending, forKey: .ending)
    }
}

enum AppleBackendError: LocalizedError, Equatable {
    /// 판이 없거나 사과 판이 아니거나 내가 앉지 않았다.
    case notParticipant

    var errorDescription: String? {
        switch self {
        case .notParticipant: "이 판에 내 좌석이 없다"
        }
    }
}

/// 온라인 사과 게임의 서버 함수. 판은 서버가 만들고, 지우기 판정·점수·끝·정산도 서버가 한다. 거절은 오류가 아니라 `applied: false`다.
protocol AppleBackend: Sendable {
    func state(match: UUID) async throws -> AppleSnapshot
    func clear(match: UUID, rect: AppleGame.Rect) async throws -> AppleSnapshot
    /// 내 판에 더 지울 수 있는 수가 없다고 알린다. 이미 알렸으면 `applied: false`다.
    func done(match: UUID) async throws -> AppleSnapshot
    /// 내가 나갔다(`leave_match`를 보낸 뒤). 운영 서버는 그 호출로 이미 처리했으므로 아무것도 하지 않는다(가짜 서버가 내보낸다).
    func left(match: UUID) async
}

extension AppleBackend {
    func left(match: UUID) async {}
}

struct SupabaseAppleBackend: AppleBackend {
    let client: SupabaseClient

    private struct ClearParams: Encodable {
        let p_match: UUID
        let p_min_column: Int
        let p_min_row: Int
        let p_max_column: Int
        let p_max_row: Int
    }

    func state(match: UUID) async throws -> AppleSnapshot {
        do { return try await client.rpc("apple_state", params: ["p_match": match]).execute().value }
        catch { throw Self.mapped(error) }
    }

    func clear(match: UUID, rect: AppleGame.Rect) async throws -> AppleSnapshot {
        let params = ClearParams(p_match: match, p_min_column: rect.minColumn, p_min_row: rect.minRow,
                                 p_max_column: rect.maxColumn, p_max_row: rect.maxRow)
        do { return try await client.rpc("apple_clear", params: params).execute().value }
        catch { throw Self.mapped(error) }
    }

    func done(match: UUID) async throws -> AppleSnapshot {
        do { return try await client.rpc("apple_done", params: ["p_match": match]).execute().value }
        catch { throw Self.mapped(error) }
    }

    static func mapped(_ error: any Error) -> any Error {
        guard let error = error as? PostgrestError else { return error }
        switch error.message {
        case "not a participant": return AppleBackendError.notParticipant
        case "not signed in": return SupabaseService.ServiceError.notSignedIn
        default: return SupabaseService.mappedError(error)
        }
    }
}

/// 테스트·UI 테스트용 가짜 서버. Swift 엔진으로 좌석별 판을 들고 서버 함수(`apple_clear`·`apple_done`·`apple_tick`·`apple_leave`)와
/// 같은 조건으로 받고 거절하며, 판 행이 바뀔 때마다 붙은 전송에 행 갱신(`log.apple`)을, 상태가 바뀔 때 시계를 흘린다.
/// 지우기마다 시계를 다시 쓰지 않는 것도 서버와 같다. 시각은 기기 시각을 서버 시각으로 쓴다.
actor InMemoryAppleServer {
    /// 받은 지우기 하나(좌석, 사각형, 받아들였는가).
    struct Clear: Equatable, Sendable {
        let seat: Int
        let rect: AppleGame.Rect
        let applied: Bool
    }

    /// 늦은 지우기 여유(서버 상수와 같다).
    static let grace: TimeInterval = 1

    let seats: Int
    private(set) var boards: [AppleGame.State]
    private(set) var done: [Bool]
    private(set) var left: [Bool]
    private(set) var revision = 0
    private(set) var status: AppleSnapshot.Status = .playing
    private(set) var startsAt: Date
    private(set) var endsAt: Date
    /// 처리한 지우기와 신고 좌석(받은 순서, 거절한 것도 적는다). 통신 실패로 닿지 않은 요청은 적지 않는다.
    private(set) var clears: [Clear] = []
    private(set) var reports: [Int] = []
    /// `log.apple.ending`(`time`·`done`).
    private var logEnding: AppleSnapshot.Ending?
    /// `clock.end`(`away`·`last`·`void`)와 그 이긴 좌석.
    private var clockEnd: MatchClock.Reason?
    private var clockWinner: Int?
    private var present: [Bool]
    /// 3–4좌석 판에서 나간 순서. 순위에서 늦게 나간 사람이 위에 선다.
    private var drops: [Int] = []
    private var transports: [Int: InMemoryTurnTransport] = [:]
    private var failures = 0
    private var failAfterApplying = false
    private var rejections = 0

    var scores: [Int] { boards.map(\.score) }

    init(board: AppleGame.State = AppleGame.initial(seed: 1), seats: Int = 2, startsAt: Date = Date(),
         seconds: TimeInterval = TimeInterval(AppleGame.defaultSeconds)) {
        self.seats = seats
        boards = Array(repeating: board, count: seats)
        done = Array(repeating: false, count: seats)
        left = Array(repeating: false, count: seats)
        present = Array(repeating: true, count: seats)
        self.startsAt = startsAt
        endsAt = startsAt.addingTimeInterval(seconds)
    }

    /// 그 좌석의 전송을 붙이고 지금 시계를 흘린다(앱의 첫 접속 응답처럼 서버 시각을 동기화한다).
    func attach(_ transport: InMemoryTurnTransport, seat: Int) {
        transports[seat] = transport
        transport.emitClock(clockUpdate())
    }

    func backend(seat: Int, latency: Duration = .zero) -> InMemoryAppleBackend {
        InMemoryAppleBackend(server: self, seat: seat, latency: latency)
    }

    // MARK: 테스트 조작

    /// 다음 지우기·신고 `count`개를 통신 실패로 만든다. `afterApplying`이면 서버는 처리하고 응답만 잃는다.
    func failNext(_ count: Int, afterApplying: Bool = false) {
        failures = count
        failAfterApplying = afterApplying
    }

    /// 다음 지우기 `count`개를 판과 무관하게 거절한다(서버 판이 앱과 어긋난 경우).
    func rejectNext(_ count: Int) { rejections = count }

    /// 시작·끝 시각을 서버 권한으로 옮기고 시계를 흘린다.
    func move(startsAt: Date, endsAt: Date) {
        self.startsAt = startsAt
        self.endsAt = endsAt
        emitClock()
    }

    /// 그 좌석의 접속 표시를 바꾸고 시계를 흘린다.
    func setPresent(_ value: Bool, seat: Int) {
        present[seat] = value
        emitClock()
    }

    // MARK: 서버 함수

    func snapshot(seat: Int, applied: Bool? = nil) -> AppleSnapshot {
        AppleSnapshot(seat: seat, revision: revision, status: status, board: boards[seat], scores: scores, done: done, left: left,
                      startsAt: startsAt, endsAt: endsAt, ending: logEnding ?? clockEnd.flatMap { AppleSnapshot.Ending(rawValue: $0.rawValue) },
                      ranks: ranks, applied: applied)
    }

    /// `apple_clear`. 끝 시각 + 여유가 지났으면 먼저 시간으로 끝낸다.
    func clear(seat: Int, rect: AppleGame.Rect) throws -> AppleSnapshot {
        try failBefore()
        tick()
        var applied = false
        if rejections > 0 {
            rejections -= 1
        } else if accepting(seat), AppleGame.canApply(rect, to: boards[seat]) {
            boards[seat] = AppleGame.apply(rect, to: boards[seat])
            revision += 1
            applied = true
            publish()
        }
        clears.append(Clear(seat: seat, rect: rect, applied: applied))
        try failAfter()
        return snapshot(seat: seat, applied: applied)
    }

    /// `apple_done`. 나가지 않은 좌석이 모두 신고했으면 `done`으로 끝낸다.
    func reportDone(seat: Int) throws -> AppleSnapshot {
        try failBefore()
        tick()
        var applied = false
        reports.append(seat)
        if accepting(seat) {
            done[seat] = true
            revision += 1
            applied = true
            publish()
            if staying.allSatisfy({ done[$0] }) { finish(.done) }
        }
        try failAfter()
        return snapshot(seat: seat, applied: applied)
    }

    /// `apple_tick`(앱의 `match_tick`, `clock_sweep`). 끝 시각 + 여유가 지났으면 시간으로 끝낸다.
    func tick() {
        if status == .playing, Date() >= endsAt.addingTimeInterval(Self.grace) { finish(.time) }
    }

    /// `leave_match`의 사과 분기(`apple_leave`). 이미 나갔거나 끝난 판이면 그대로다.
    func leave(seat: Int) {
        tick()
        guard status == .playing, !left[seat] else { return }
        revision += 1
        if Date() < startsAt {
            // 시작 전이면 판이 무효이고 모두 돌려받는다.
            left[seat] = true
            clockEnd = .void
            status = .abandoned
        } else if seats == 2 {
            // 2좌석은 남은 사람이 곧바로 이긴다. 운영 서버처럼 판 기록의 `left`도 쓴다.
            left[seat] = true
            present[seat] = false
            clockEnd = .away
            clockWinner = 1 - seat
            status = .finished
        } else {
            left[seat] = true
            drops.append(seat)
            if staying.count == 1 {
                clockEnd = .last
                clockWinner = staying[0]
                status = .finished
            }
        }
        publish()
        if status == .playing, staying.allSatisfy({ done[$0] }) { finish(.done) } else { emitClock() }
    }

    // MARK: 내부

    private var staying: [Int] { (0..<seats).filter { !left[$0] } }

    private func accepting(_ seat: Int) -> Bool {
        let now = Date()
        return status == .playing && startsAt <= now && now < endsAt.addingTimeInterval(Self.grace) && !done[seat] && !left[seat]
    }

    private func failBefore() throws {
        guard failures > 0, !failAfterApplying else { return }
        failures -= 1
        throw URLError(.notConnectedToInternet)
    }

    private func failAfter() throws {
        guard failures > 0, failAfterApplying else { return }
        failures -= 1
        throw URLError(.networkConnectionLost)
    }

    /// `apple_finish`. 진행 중일 때만 끝낸다.
    private func finish(_ ending: AppleSnapshot.Ending) {
        guard status == .playing else { return }
        status = .finished
        logEnding = ending
        revision += 1
        publish()
        emitClock()
    }

    /// 끝난 판의 순위. 2좌석은 점수(동점은 공동, `away`는 이긴 좌석 1·나간 좌석 2), 3–4좌석은 남은 좌석을 점수로 세우고 나간 좌석을
    /// 그 아래에 늦게 나간 사람부터 세운다(`group_ranking`).
    private var ranks: [Int]? {
        guard status == .finished else { return nil }
        let scores = scores
        if seats == 2, clockEnd == .away, let clockWinner { return (0..<2).map { $0 == clockWinner ? 1 : 2 } }
        var ranks = Array(repeating: 0, count: seats)
        let staying = staying
        for seat in staying { ranks[seat] = 1 + staying.filter { scores[$0] > scores[seat] }.count }
        for (index, seat) in drops.reversed().enumerated() { ranks[seat] = staying.count + index + 1 }
        return ranks
    }

    private var wire: AppleWire {
        AppleWire(columns: boards[0].columns, rows: boards[0].rows, startsAt: startsAt, endsAt: endsAt, scores: scores, done: done,
                  left: left, ending: logEnding)
    }

    /// 판 행이 바뀌었다는 방송.
    private func publish() {
        let log = (try? JSONEncoder().encode(["apple": wire])) ?? Data()
        for transport in transports.values { transport.emitIncoming(RemoteUpdate(log: log, eventCount: revision, hints: [])) }
    }

    private func emitClock() {
        for transport in transports.values { transport.emitClock(clockUpdate()) }
    }

    /// 턴이 없는 시계: `actors = []`, 마감은 끝 시각(끝난 판은 null), 3–4좌석은 빠진 좌석을 싣는다.
    private func clockUpdate() -> ClockUpdate {
        let now = Date()
        var clock = MatchClock(phase: .play, actors: [], limitMs: max(1, Int(endsAt.timeIntervalSince(startsAt) * 1000)),
                               deadline: status == .playing ? endsAt : nil, misses: Array(repeating: 0, count: seats),
                               present: present, seen: Array(repeating: now, count: seats), awayUsedMs: Array(repeating: 0, count: seats),
                               awaySince: Array(repeating: nil, count: seats), started: true,
                               end: clockEnd.map { MatchClock.End(reason: $0, winner: $0 == .void ? nil : clockWinner) })
        if seats > 2 {
            clock.dropped = left
            clock.bots = Array(repeating: false, count: seats)
        }
        let winner: Int?
        if clockEnd != nil {
            winner = clockWinner
        } else if let ranks, ranks.filter({ $0 == 1 }).count == 1 {
            winner = ranks.firstIndex(of: 1)
        } else {
            winner = nil
        }
        return ClockUpdate(clock: clock, status: status.rawValue, winnerSeat: winner, serverNow: now, eventCount: revision,
                           revision: now, endReason: clockEnd)
    }
}

struct InMemoryAppleBackend: AppleBackend {
    let server: InMemoryAppleServer
    let seat: Int
    /// 서버가 처리한 뒤 응답이 닿기까지 기다리는 시간. 큐와 끝 시각 테스트가 응답을 늦춘다.
    var latency: Duration = .zero

    func state(match: UUID) async throws -> AppleSnapshot { await server.snapshot(seat: seat) }

    func clear(match: UUID, rect: AppleGame.Rect) async throws -> AppleSnapshot {
        let reply = try await server.clear(seat: seat, rect: rect)
        if latency > .zero { try? await Task.sleep(for: latency) }
        return reply
    }

    func done(match: UUID) async throws -> AppleSnapshot {
        let reply = try await server.reportDone(seat: seat)
        if latency > .zero { try? await Task.sleep(for: latency) }
        return reply
    }

    func left(match: UUID) async { await server.leave(seat: seat) }
}
