import Foundation
import YachtCore

/// `public.matches` 행. 서버 스키마와 1:1이다.
struct MatchRow: Codable, Equatable, Sendable {
    var id: UUID
    var code: String
    var hostUid: UUID
    var guestUid: UUID?
    var hostName: String
    var guestName: String?
    /// 원문 JSON. 게임마다 모양이 달라 전송·저장 계층은 이 로그를 모른 채 그대로 나른다.
    var log: Data
    var eventCount: Int
    var status: String
    var totals: [Int]?
    /// 굴림마다의 궤적 힌트. 열 이름은 `throws`.
    var hints: [ThrowHint] = []
    /// 다음에 둘 좌석. 끝났거나 대기 중이면 nil.
    var turnSeat: Int?
    /// 어떤 게임인지. `Packages/GameCore`의 `Game.id`와 같다.
    var game: String = "yacht"
    /// 호스트·게스트의 Game Center gamePlayerID. 미로그인이면 nil이며, 전적 연속성과 좌석 검증에 쓴다.
    var hostPlayer: String?
    var guestPlayer: String?
    /// 끝났을 때의 승자 좌석. 무승부나 진행 중이면 nil.
    var winnerSeat: Int?
    /// 공개 가위바위보 상태. 이전 방이면 nil이다.
    var opening: OpeningStatus?
    var clock: MatchClock?
    var endReason: String?
    /// 서버가 마지막으로 이 행을 고친 때. 최근 매치 목록의 순서와 날짜에 쓴다.
    var updatedAt: Date?
    /// 대기실에서 열린 판이면 그 방. 서버만 쓰는 열이라 읽기만 하고 인코드하지 않는다(앱이 쓰면 서버가 거절한다).
    var roomId: UUID?
    /// 좌석 수. 2좌석 판은 2이고, 아래 두 값은 3–4좌석 판에만 있다(모두 서버만 쓰므로 읽기만 한다).
    var seatCount: Int = 2
    /// 좌석별 계정. 컴퓨터 좌석은 nil이다.
    var seatUids: [UUID?] = []
    /// 좌석별 이름·아바타·컴퓨터 단계·빠짐·순위.
    var groupSeats: [GroupSeat] = []
    /// 2좌석 토너먼트 대진 판에서 손님 좌석이 컴퓨터면 그 단계("easy"·"normal"·"hard"). 손님 칸(`guestUid`)은 비어 있다.
    /// 아래 셋은 서버만 쓰는 열이라 읽기만 하고 인코드하지 않는다.
    var guestBot: String?
    /// 대진 판이면 그 토너먼트.
    var tournamentId: UUID?
    /// 대진 판의 자리. 0 준결승 A, 1 준결승 B, 2 결승.
    var bracketGame: Int?
    /// 판돈. 맞고는 점당 금액이다. 판돈 없는 판은 nil.
    var stake: Int?
    /// 서버에서 정한 사로다. 앱의 행 쓰기에는 싣지 않는다.
    var archeryVenue: String?

    enum CodingKeys: String, CodingKey {
        case id, code, log, status, totals, game, opening, clock
        case archeryVenue = "archery_venue"
        case endReason = "end_reason"
        case hostUid = "host_uid", guestUid = "guest_uid"
        case hostName = "host_name", guestName = "guest_name"
        case eventCount = "event_count"
        case hints = "throws"
        case turnSeat = "turn_seat"
        case hostPlayer = "host_player", guestPlayer = "guest_player"
        case winnerSeat = "winner_seat"
        case updatedAt = "updated_at"
        case roomId = "room_id"
        case seatCount = "seat_count", seatUids = "seat_uids", groupSeats = "seats"
        case guestBot = "guest_bot", tournamentId = "tournament_id", bracketGame = "bracket_game", stake
    }

    init(id: UUID, code: String, hostUid: UUID, guestUid: UUID?, hostName: String, guestName: String?,
         log: Data, eventCount: Int, status: String, totals: [Int]?, hints: [ThrowHint] = [], turnSeat: Int? = nil,
         game: String = "yacht", hostPlayer: String? = nil, guestPlayer: String? = nil, winnerSeat: Int? = nil,
         updatedAt: Date? = nil, opening: OpeningStatus? = nil, clock: MatchClock? = nil, endReason: String? = nil,
         roomId: UUID? = nil) {
        self.id = id; self.code = code; self.hostUid = hostUid; self.guestUid = guestUid
        self.hostName = hostName; self.guestName = guestName; self.log = log; self.eventCount = eventCount
        self.status = status; self.totals = totals; self.hints = hints; self.turnSeat = turnSeat
        self.game = game; self.hostPlayer = hostPlayer; self.guestPlayer = guestPlayer; self.winnerSeat = winnerSeat
        self.updatedAt = updatedAt; self.opening = opening; self.clock = clock; self.endReason = endReason
        self.roomId = roomId
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        code = try c.decode(String.self, forKey: .code)
        hostUid = try c.decode(UUID.self, forKey: .hostUid)
        guestUid = try c.decodeIfPresent(UUID.self, forKey: .guestUid)
        hostName = try c.decode(String.self, forKey: .hostName)
        guestName = try c.decodeIfPresent(String.self, forKey: .guestName)
        // 서버가 jsonb를 객체로 주므로 그대로 다시 인코드해 원문 Data로 둔다. 게임별 디코드는 호출자가 한다.
        let raw = try c.decode(JSONValue.self, forKey: .log)
        log = try JSONEncoder().encode(raw)
        opening = try c.decodeIfPresent(OpeningStatus.self, forKey: .opening)
        clock = try c.decodeIfPresent(MatchClock.self, forKey: .clock)
        endReason = try c.decodeIfPresent(String.self, forKey: .endReason)
        eventCount = try c.decode(Int.self, forKey: .eventCount)
        status = try c.decode(String.self, forKey: .status)
        totals = try c.decodeIfPresent([Int].self, forKey: .totals)
        hints = try c.decodeIfPresent([ThrowHint].self, forKey: .hints) ?? []
        turnSeat = try c.decodeIfPresent(Int.self, forKey: .turnSeat)
        game = try c.decodeIfPresent(String.self, forKey: .game) ?? "yacht"
        hostPlayer = try c.decodeIfPresent(String.self, forKey: .hostPlayer)
        guestPlayer = try c.decodeIfPresent(String.self, forKey: .guestPlayer)
        winnerSeat = try c.decodeIfPresent(Int.self, forKey: .winnerSeat)
        // 이 디코더의 dateDecodingStrategy는 Supabase SDK가 정하므로 문자열로 받아 직접 푼다.
        updatedAt = (try c.decodeIfPresent(String.self, forKey: .updatedAt)).flatMap(Self.date(fromISO8601:))
        roomId = try c.decodeIfPresent(UUID.self, forKey: .roomId)
        seatCount = try c.decodeIfPresent(Int.self, forKey: .seatCount) ?? 2
        seatUids = try c.decodeIfPresent([UUID?].self, forKey: .seatUids) ?? []
        groupSeats = try c.decodeIfPresent([GroupSeat].self, forKey: .groupSeats) ?? []
        guestBot = try c.decodeIfPresent(String.self, forKey: .guestBot)
        tournamentId = try c.decodeIfPresent(UUID.self, forKey: .tournamentId)
        bracketGame = try c.decodeIfPresent(Int.self, forKey: .bracketGame)
        stake = try c.decodeIfPresent(Int.self, forKey: .stake)
        archeryVenue = try c.decodeIfPresent(String.self, forKey: .archeryVenue)
    }

    /// Supabase는 `2026-09-10T01:02:03.456789+00:00`처럼 소수 초까지 준다. 없는 형태도 받아 준다.
    private static func date(fromISO8601 text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    private static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(opening, forKey: .opening)
        try container.encodeIfPresent(clock, forKey: .clock)
        try container.encodeIfPresent(endReason, forKey: .endReason)
        try container.encode(id, forKey: .id)
        try container.encode(code, forKey: .code)
        try container.encode(hostUid, forKey: .hostUid)
        try container.encode(guestUid, forKey: .guestUid)
        try container.encode(hostName, forKey: .hostName)
        try container.encode(guestName, forKey: .guestName)
        try container.encode(JSONDecoder().decode(JSONValue.self, from: log), forKey: .log)
        try container.encode(eventCount, forKey: .eventCount)
        try container.encode(status, forKey: .status)
        try container.encode(totals, forKey: .totals)
        try container.encode(hints, forKey: .hints)
        try container.encode(turnSeat, forKey: .turnSeat)
        try container.encode(game, forKey: .game)
        try container.encode(hostPlayer, forKey: .hostPlayer)
        try container.encode(guestPlayer, forKey: .guestPlayer)
        try container.encode(winnerSeat, forKey: .winnerSeat)
        try container.encode(updatedAt.map(Self.iso8601), forKey: .updatedAt)
    }

    var isWaiting: Bool { status == "waiting" }
    var isFinished: Bool { status == "finished" }
    var isAbandoned: Bool { status == "abandoned" }

    /// 좌석은 항상 [호스트, 게스트]. 내 uid가 어느 쪽인지로 human/remote를 정하고, 손님 좌석이 컴퓨터면 bot이다.
    func seats(localUid: UUID) -> [SeatPlayer] {
        if seatCount > 2, !groupSeats.isEmpty {
            return groupSeats.map { SeatPlayer(id: $0.uid?.uuidString, name: $0.name, bot: $0.bot) }
        }
        return [SeatPlayer(id: hostUid.uuidString, name: hostName),
                SeatPlayer(id: guestUid?.uuidString, name: guestName, bot: guestBot)]
    }

    /// 그 계정의 좌석. 2좌석은 방장 0·손님 1이다.
    func seat(of uid: UUID) -> Int? {
        if seatCount > 2 { return seatUids.firstIndex(of: uid) }
        return uid == hostUid ? 0 : uid == guestUid ? 1 : nil
    }

    /// 이 행의 로그를 요트 로그로 읽는다. 요트 행이 아니거나 디코드에 실패하면 nil.
    func yachtLog() -> MatchLog? { game == "yacht" ? try? MatchLog.decoded(from: log) : nil }

    /// 앱이 열 기록. 게스트가 없는 2좌석 대기 방이거나 요트 행이 아니면 아직 열 수 없다. 3–4좌석 판은 손님 칸이 늘 비어 있다.
    func record(localUid: UUID) -> MatchRecord? {
        guard let log = yachtLog(), guestUid != nil || seatCount > 2 else { return nil }
        let participants = seatParticipants(localID: localUid.uuidString, players: seats(localUid: localUid))
        guard participants.contains(where: \.isHuman), log.playerCount == seatCount, participants.count == seatCount else { return nil }
        return MatchRecord(mode: .online(matchID: id.uuidString), participants: participants, log: log)
    }

    /// 6자리 숫자 방 코드.
    static func makeCode(using generator: inout some RandomNumberGenerator) -> String {
        String(format: "%06d", Int.random(in: 0...999_999, using: &generator))
    }

    static func isValidCode(_ code: String) -> Bool {
        code.count == 6 && code.allSatisfy(\.isNumber)
    }
}

/// 어떤 JSON이든 잃지 않고 왕복한다. 서버 jsonb 열을 원문 Data로 두기 위해서다.
enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])
    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
    func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

/// 3–4좌석 판의 좌석 한 칸(`matches.seats`).
struct GroupSeat: Decodable, Equatable, Sendable {
    let seat: Int
    let uid: UUID?
    let name: String
    let avatarStyle: Int?
    /// 컴퓨터면 단계("easy"·"normal"·"hard").
    let bot: String?
    let dropped: Bool
    /// 끝난 뒤의 순위(1부터). 진행 중이면 nil, 빠진 사람은 빠질 때 정해진다.
    let rank: Int?
}
