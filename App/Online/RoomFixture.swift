import Foundation

/// UI 시험의 고정 로비·대기실·초대. `-fakeLobby`는 시안의 방 여섯을, `-fakeRoom host|guest`는 대기실을(방장이면
/// 상대가 1.5초 뒤 준비 완료가 된다), `-fakeInvite`는 받은 초대 하나를(`-fakeInvite big`이면 판돈 50만 원) 준다. 사람끼리의 시작은 판을 열 수 없어
/// 컴퓨터 판처럼 돌려준다.
@MainActor
final class FixtureRoomBackend: RoomBackend {
    static let me = UUID(uuidString: "00000000-0000-4000-8000-00000000f1f1")!
    static let other = UUID(uuidString: "00000000-0000-4000-8000-0000000b10c1")!
    static let roomID = UUID(uuidString: "10000000-0000-4000-8000-0000000000f1")!
    private var state: RoomState?
    private let lobbyRooms: [LobbyRoom]
    private var invites: [RoomInvite]
    private let hostScenario: Bool
    private var otherReadyAt: Date?

    private static func argument(after flag: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    static func wanted(_ arguments: [String]) -> Bool {
        arguments.contains { ["-fakeLobby", "-fakeRoom", "-fakeInvite"].contains($0) }
    }

    init(arguments: [String]) {
        let scenario = arguments.firstIndex(of: "-fakeRoom").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        hostScenario = scenario != "guest"
        lobbyRooms = arguments.contains("-fakeLobby") ? [
            ("한 판만 하실 분", 1, 50_000, false, "waiting"), ("친구끼리", 1, 100_000, true, "waiting"),
            ("초보 환영", 1, 10_000, false, "waiting"), ("고수만", 1, 500_000, false, "waiting"),
            ("퇴근 후 한 판", 1, 50_000, true, "waiting"), ("꽉 찬 방", 2, 100_000, false, "waiting"),
        ].enumerated().map { index, item in
            LobbyRoom(id: UUID(uuidString: String(format: "20000000-0000-4000-8000-%012d", index + 1))!, title: item.0, capacity: 2,
                      seated: item.1, stake: item.2, locked: item.3, status: item.4)
        } : []
        invites = arguments.contains("-fakeInvite") ? [
            RoomInvite(id: UUID(uuidString: "30000000-0000-4000-8000-000000000001")!, roomId: Self.roomID, fromName: "주사위#0042",
                       title: "친구끼리 한 판", game: "yacht", seated: 1, capacity: 2, stake: Self.argument(after: "-fakeInvite", in: arguments) == "big" ? 500_000 : 100_000),
        ] : []
        if scenario != nil {
            state = Self.makeState(hostIsMe: hostScenario, otherReady: false, stake: 100_000)
            if hostScenario { otherReadyAt = Date().addingTimeInterval(1.5) }
        }
    }

    private static func seat(_ seat: Int, me: Bool, ready: Bool) -> RoomSeat {
        RoomSeat(seat: seat, uid: me ? Self.me : Self.other, nickname: me ? "나" : (seat == 0 ? "주사위" : "상대"), tag: me ? 1 : (seat == 0 ? 42 : 7),
                 avatarStyle: seat, botLevel: nil, ready: ready, present: true, wins: me ? 5 : 13, games: me ? 9 : 21)
    }

    private static func makeState(hostIsMe: Bool, otherReady: Bool, stake: Int, seats: [RoomSeat]? = nil, status: String = "waiting") -> RoomState {
        RoomState(id: roomID, game: "yacht", title: "친구끼리 한 판", capacity: 2, stake: stake, locked: true, status: status,
                  hostUid: hostIsMe ? me : other, currentMatch: nil,
                  seats: seats ?? [seat(0, me: hostIsMe, ready: true), seat(1, me: !hostIsMe, ready: otherReady)])
    }

    private func current() throws -> RoomState {
        guard var s = state else { throw SupabaseService.ServiceError.roomNotFound }
        if let at = otherReadyAt, Date() >= at {
            otherReadyAt = nil
            s = RoomState(id: s.id, game: s.game, title: s.title, capacity: s.capacity, stake: s.stake, locked: s.locked, status: s.status,
                          hostUid: s.hostUid, currentMatch: s.currentMatch,
                          seats: s.seats.map { $0.uid == Self.other ? Self.updated($0, ready: true) : $0 })
            state = s
        }
        return s
    }

    private static func updated(_ seat: RoomSeat, ready: Bool) -> RoomSeat {
        RoomSeat(seat: seat.seat, uid: seat.uid, nickname: seat.nickname, tag: seat.tag, avatarStyle: seat.avatarStyle, botLevel: seat.botLevel,
                 ready: ready, present: seat.present, wins: seat.wins, games: seat.games)
    }

    private func replace(seats: [RoomSeat]? = nil, stake: Int? = nil, status: String? = nil) throws -> RoomState {
        let s = try current()
        state = RoomState(id: s.id, game: s.game, title: s.title, capacity: s.capacity, stake: stake ?? s.stake, locked: s.locked,
                          status: status ?? s.status, hostUid: s.hostUid, currentMatch: nil, seats: seats ?? s.seats)
        return state!
    }

    func lobby(game: String, openSeat: Bool, noPassword: Bool, maxStake: Int?) async throws -> [LobbyRoom] {
        lobbyRooms.filter { room in (!openSeat || !room.isFull) && (!noPassword || !room.locked) && (maxStake.map { room.stake <= $0 } ?? true) }
    }

    func createRoom(game: String, title: String, stake: Int, capacity: Int, password: String?) async throws -> UUID {
        state = RoomState(id: Self.roomID, game: game, title: title, capacity: capacity, stake: stake, locked: password != nil,
                          status: "waiting", hostUid: Self.me, currentMatch: nil, seats: [Self.seat(0, me: true, ready: true)])
        return Self.roomID
    }

    func joinRoom(_ id: UUID, password: String?) async throws -> RoomState {
        let room = lobbyRooms.first { $0.id == id }
        if room?.isFull == true { throw SupabaseService.ServiceError.roomFull }
        if room?.locked == true, password != "1234" { throw SupabaseService.ServiceError.wrongPassword }
        state = Self.makeState(hostIsMe: false, otherReady: false, stake: room?.stake ?? 100_000)
        return state!
    }

    func leaveRoom(_ id: UUID) async throws { state = nil }
    func roomState(_ id: UUID) async throws -> RoomState { try current() }

    func setReady(_ id: UUID, ready: Bool) async throws -> RoomState {
        try replace(seats: try current().seats.map { $0.uid == Self.me ? Self.updated($0, ready: ready) : $0 })
    }

    func setStake(_ id: UUID, stake: Int) async throws -> RoomState {
        otherReadyAt = nil
        return try replace(seats: try current().seats.map { $0.uid == nil || $0.uid == state?.hostUid ? $0 : Self.updated($0, ready: false) }, stake: stake)
    }

    func heartbeat(_ id: UUID) async throws {}

    func addBot(_ id: UUID, level: String) async throws -> RoomState {
        let s = try current()
        guard s.seats.count < s.capacity else { throw SupabaseService.ServiceError.roomFull }
        let bot = RoomSeat(seat: s.seats.count, uid: nil, nickname: nil, tag: nil, avatarStyle: nil, botLevel: level, ready: true, present: true,
                           wins: 0, games: 0)
        return try replace(seats: s.seats + [bot])
    }

    func removeBot(_ id: UUID, seat: Int) async throws -> RoomState {
        try replace(seats: try current().seats.filter { !($0.isBot && $0.seat == seat) })
    }

    func start(_ id: UUID, log: JSONValue) async throws -> RoomStartResponse {
        let s = try current()
        guard s.canStart else { throw SupabaseService.ServiceError.notReady }
        _ = try replace(status: "playing")
        return .bot(level: s.seats.first(where: \.isBot)?.botLevel ?? "normal")
    }

    func finishBot(_ id: UUID) async throws {
        _ = try replace(seats: try current().seats.map { $0.uid == nil || $0.uid == state?.hostUid ? $0 : Self.updated($0, ready: false) },
                        status: "waiting")
    }

    func search(_ query: String, game: String) async throws -> [AccountHit] {
        [AccountHit(uid: UUID(uuidString: "00000000-0000-4000-8000-000000000042")!, nickname: "주사위", tag: 42, avatarStyle: 1, wins: 13, games: 21),
         AccountHit(uid: UUID(uuidString: "00000000-0000-4000-8000-000000003187")!, nickname: "주사위", tag: 3187, avatarStyle: 2, wins: 4, games: 10),
         AccountHit(uid: UUID(uuidString: "00000000-0000-4000-8000-000000000911")!, nickname: "주사위왕", tag: 911, avatarStyle: 4, wins: 30, games: 42)]
            .filter { !query.isEmpty && $0.nickname.hasPrefix(query) }
    }

    func invite(_ id: UUID, to: UUID) async throws {}
    func myInvites() async throws -> [RoomInvite] { invites }

    func myRoom() async throws -> RoomState? { state }

    func respond(_ invite: UUID, accept: Bool) async throws -> RoomState? {
        invites.removeAll { $0.id == invite }
        guard accept else { return nil }
        state = Self.makeState(hostIsMe: false, otherReady: false, stake: 100_000)
        return state
    }
}
