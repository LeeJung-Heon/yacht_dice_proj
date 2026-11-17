import Foundation
import YachtCore

/// UI 시험의 고정 로비·대기실·초대. `-fakeLobby`는 시안의 방 여섯을, `-fakeRoom host|guest|host4|tournament`는 대기실을(2인 방장이면
/// 상대가 1.5초 뒤 준비 완료가 된다), `-fakeInvite`는 받은 초대 하나를(`-fakeInvite big`이면 판돈 50만 원) 준다. 사람끼리의 시작은 판을 열 수 없어
/// 컴퓨터 판처럼 돌려준다. `-fakeRoomNotice`를 함께 주면 추방 알림이 하나 남아 있다: `-fakeLobby -fakeRoomNotice`는 로비를 열 때,
/// `-fakeRoom guest -fakeRoomNotice`는 대기실에 앉은 지 2초 뒤 서버가 나를 뺀 것처럼 방이 사라지며 알림이 뜬다.
@MainActor
final class FixtureRoomBackend: RoomBackend {
    static let me = UUID(uuidString: "00000000-0000-4000-8000-00000000f1f1")!
    static let other = UUID(uuidString: "00000000-0000-4000-8000-0000000b10c1")!
    static let roomID = UUID(uuidString: "10000000-0000-4000-8000-0000000000f1")!
    private var state: RoomState?
    private let lobbyRooms: [LobbyRoom]
    private var lobbyGame = "yacht"
    private var invites: [RoomInvite]
    private let hostScenario: Bool
    private var otherReadyAt: Date?
    /// 토너먼트 방을 시작하면 줄 고정 토너먼트의 흐름(`-fakeTournamentFlow`).
    private let tournamentFlow: FixtureTournamentBackend.Flow
    private let lobbyScenario: String?
    private let slowRoom: Bool
    private var delayedRoom = false
    private var lobbyReads = 0
    /// 서버에 남은 추방 알림(`-fakeRoomNotice`). 한 번 받으면 사라진다.
    private var notice: RoomNotice?
    /// 대기실에 앉은 채 시작한 장면이면 방을 처음 읽은 뒤 이만큼 지나 서버가 나를 뺀 것처럼 방이 사라진다. 대역을 만든 때가 아니라
    /// 첫 읽기부터 재야 앱이 늦게 떠도 대기실이 먼저 보인다.
    private var evictDelay: TimeInterval?
    private var evictAt: Date?

    private static func argument(after flag: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    static func wanted(_ arguments: [String]) -> Bool {
        arguments.contains { ["-fakeLobby", "-fakeRoom", "-fakeInvite"].contains($0) }
    }

    init(arguments: [String]) {
        lobbyScenario = Self.argument(after: "-fakeLobbyScenario", in: arguments)
        slowRoom = arguments.contains("-fakeRoomLoading")
        let scenario = arguments.firstIndex(of: "-fakeRoom").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        hostScenario = scenario != "guest"
        tournamentFlow = FixtureTournamentBackend.flow(in: arguments)
        lobbyRooms = arguments.contains("-fakeLobby") ? [
            ("한 판만 하실 분", 1, 50_000, false, "waiting", 2), ("친구끼리", 1, 100_000, true, "waiting", 2),
            ("초보 환영", 1, 10_000, false, "waiting", 3), ("고수만", 1, 500_000, false, "waiting", 2),
            ("퇴근 후 한 판", 3, 50_000, true, "waiting", 4), ("꽉 찬 방", 2, 100_000, false, "waiting", 2),
        ].enumerated().map { index, item in
            LobbyRoom(id: UUID(uuidString: String(format: "20000000-0000-4000-8000-%012d", index + 1))!, title: item.0, capacity: item.5,
                      seated: item.1, stake: item.2, locked: item.3, status: item.4)
        } : []
        let inviteScenario = Self.argument(after: "-fakeInvite", in: arguments)
        let matgoInvite = inviteScenario == "matgo" || inviteScenario == "matgo-big"
        invites = arguments.contains("-fakeInvite") ? [
            RoomInvite(id: UUID(uuidString: "30000000-0000-4000-8000-000000000001")!, roomId: Self.roomID, fromName: "주사위#0042",
                       title: "친구끼리 한 판", game: matgoInvite ? "matgo" : "yacht", seated: 1, capacity: 2,
                       stake: matgoInvite ? (inviteScenario == "matgo-big" ? 50_000 : 1_000) : (inviteScenario == "big" ? 500_000 : 100_000)),
        ] : []
        if scenario == "solo4" {
            // 나 하나와 컴퓨터 셋의 요트 4인 방.
            let bots = ["normal", "hard", "easy"].enumerated().map { index, level in
                RoomSeat(seat: index + 1, uid: nil, nickname: nil, tag: nil, avatarStyle: nil, botLevel: level, ready: true, present: true,
                         wins: 0, games: 0)
            }
            state = RoomState(id: Self.roomID, game: "yacht", title: "컴퓨터와 한 판", capacity: 4, stake: 100_000, locked: false,
                              status: "waiting", hostUid: Self.me, currentMatch: nil, seats: [Self.seat(0, me: true, ready: true)] + bots)
        } else if scenario == "host4" || scenario == "tournament" {
            let tournament = scenario == "tournament"
            let friend = RoomSeat(seat: 2, uid: UUID(uuidString: "00000000-0000-4000-8000-0000000b10c2")!,
                                  nickname: "친구", tag: 18, avatarStyle: 2, botLevel: nil, ready: true, present: true, wins: 8, games: 16)
            let bot = RoomSeat(seat: tournament ? 2 : 3, uid: nil, nickname: nil, tag: nil, avatarStyle: nil,
                               botLevel: "normal", ready: true, present: true, wins: 0, games: 0)
            state = RoomState(id: Self.roomID, game: tournament ? "archery" : "yacht",
                              title: tournament ? "활쏘기 한 판" : "친구끼리 한 판", capacity: 4, stake: 100_000, locked: true,
                              status: "waiting", hostUid: Self.me, currentMatch: nil,
                              seats: [Self.seat(0, me: true, ready: true), Self.seat(1, me: false, ready: true)]
                                + (tournament ? [bot] : [friend, bot]))
            if tournament, Self.argument(after: "-fakeTournamentHumans", in: arguments) == "4", let s = state {
                let fourth = RoomSeat(seat: 3, uid: UUID(uuidString: "00000000-0000-4000-8000-0000000b10c3")!,
                                      nickname: "동료", tag: 19, avatarStyle: 3, botLevel: nil, ready: true, present: true, wins: 3, games: 10)
                state = RoomState(id: s.id, game: s.game, title: s.title, capacity: s.capacity, stake: s.stake,
                                  locked: s.locked, status: s.status, hostUid: s.hostUid, currentMatch: nil,
                                  seats: Array(s.seats.prefix(2)) + [friend, fourth])
            }
        } else if scenario != nil {
            state = Self.makeState(hostIsMe: hostScenario, otherReady: false, stake: 100_000)
            if hostScenario { otherReadyAt = Date().addingTimeInterval(1.5) }
        }
        if arguments.contains("-fakeRoomNotice") {
            // 앉아 있던 방이 있으면 그 방에서, 없으면 점당 1,000원 맞고 방에서 빠졌다. 내 돈은 고정 지갑의 잔액(32만 원)보다 적게 둔다.
            let game = state?.game ?? "matgo", stake = state?.stake ?? 1_000
            notice = RoomNotice(reason: "funds", game: game, title: state?.title ?? "친구끼리 한 판", stake: stake,
                                required: StakeRules.minimumBalance(for: GameID(rawValue: game), stake: stake), balance: 35_000)
            if state != nil { evictDelay = 2 }
        }
    }

    private static func seat(_ seat: Int, me: Bool, ready: Bool) -> RoomSeat {
        RoomSeat(seat: seat, uid: me ? Self.me : Self.other, nickname: me ? "나" : (seat == 0 ? "주사위" : "상대"), tag: me ? 1 : (seat == 0 ? 42 : 7),
                 avatarStyle: seat, botLevel: nil, ready: ready, present: true, wins: me ? 5 : 13, games: me ? 9 : 21)
    }

    private static func makeState(hostIsMe: Bool, otherReady: Bool, stake: Int, seats: [RoomSeat]? = nil, status: String = "waiting", game: String = "yacht") -> RoomState {
        RoomState(id: roomID, game: game, title: "친구끼리 한 판", capacity: 2, stake: stake, locked: true, status: status,
                  hostUid: hostIsMe ? me : other, currentMatch: nil,
                  seats: seats ?? [seat(0, me: hostIsMe, ready: true), seat(1, me: !hostIsMe, ready: otherReady)])
    }

    private func current() throws -> RoomState {
        if let at = evictAt, Date() >= at { evictAt = nil; state = nil }
        guard var s = state else { throw SupabaseService.ServiceError.roomNotFound }
        if let at = otherReadyAt, Date() >= at {
            otherReadyAt = nil
            s = RoomState(id: s.id, game: s.game, title: s.title, capacity: s.capacity, stake: s.stake, locked: s.locked, status: s.status,
                          hostUid: s.hostUid, currentMatch: s.currentMatch,
                          seats: s.seats.map { $0.uid == Self.other ? Self.updated($0, ready: true) : $0 }, currentTournament: s.currentTournament,
                          snakesMap: s.snakesMap, archeryVenue: s.archeryVenue)
            state = s
        }
        return s
    }

    private static func updated(_ seat: RoomSeat, ready: Bool) -> RoomSeat {
        RoomSeat(seat: seat.seat, uid: seat.uid, nickname: seat.nickname, tag: seat.tag, avatarStyle: seat.avatarStyle, botLevel: seat.botLevel,
                 ready: ready, present: seat.present, wins: seat.wins, games: seat.games)
    }

    private func replace(seats: [RoomSeat]? = nil, stake: Int? = nil, status: String? = nil, tournament: UUID?? = nil) throws -> RoomState {
        let s = try current()
        state = RoomState(id: s.id, game: s.game, title: s.title, capacity: s.capacity, stake: stake ?? s.stake, locked: s.locked,
                          status: status ?? s.status, hostUid: s.hostUid, currentMatch: nil, seats: seats ?? s.seats,
                          currentTournament: tournament ?? s.currentTournament, snakesMap: s.snakesMap, archeryVenue: s.archeryVenue)
        return state!
    }

    func lobby(game: String, openSeat: Bool, noPassword: Bool, maxStake: Int?) async throws -> [LobbyRoom] {
        lobbyReads += 1
        if lobbyScenario == "loading", lobbyReads == 1 { try await Task.sleep(for: .seconds(10)) }
        if lobbyScenario == "error-once", lobbyReads == 1 { throw URLError(.notConnectedToInternet) }
        lobbyGame = game
        let candidates = lobbyScenario == "empty" ? [] : lobbyScenario == "filtered" ? lobbyRooms.filter(\.locked) : lobbyRooms
        return candidates.map { configured($0, game: game) }
            // 서버처럼 "갈 수 있는 판돈"은 그 방에 앉는 데 필요한 돈(`stake_minimum`)이 내 돈 안인 방이다.
            .filter { room in
                (!openSeat || !room.isFull) && (!noPassword || !room.locked)
                    && (maxStake.map { StakeRules.minimumBalance(for: GameID(rawValue: game), stake: room.stake) <= $0 } ?? true)
            }
    }

    /// 각 게임의 로비에 허용된 인원만 놓는다. 다섯째 4인 방은 활쏘기·오목·알까기에서 토너먼트다.
    private func configured(_ room: LobbyRoom, game: String) -> LobbyRoom {
        let supported = RoomCapacity.options(for: GameID(rawValue: game) ?? .yacht).contains(room.capacity)
        // 뱀주사위 로비의 고정 방은 방마다 맵(다섯과 무작위)을 돌려 가며 단다.
        let maps = ["gym", "ice", "pool", "workshop", "moon", "random"]
        let index = lobbyRooms.firstIndex { $0.id == room.id } ?? 0
        // 판돈은 그 게임이 고를 수 있는 값으로 둔다(맞고는 점당이라 1/10, 섯다에 없는 50만 원 방은 그 아래 가장 큰 판돈).
        let options = StakeRules.options(for: GameID(rawValue: game) ?? .yacht)
        let raw = game == "matgo" ? room.stake / 10 : room.stake
        let stake = options.contains(raw) ? raw : options.last { $0 <= raw } ?? options[0]
        return LobbyRoom(id: room.id, title: room.title, capacity: supported ? room.capacity : 2,
                         seated: supported ? room.seated : 1, stake: stake,
                         locked: room.locked, status: room.status, snakesMap: game == "snakes" ? maps[index % maps.count] : nil,
                         archeryVenue: game == "archery" ? ["dusk", "forest", "snow", "coast", "random"][index % 5] : nil)
    }

    func createRoom(game: String, title: String, stake: Int, capacity: Int, password: String?, snakesMap: String?, archeryVenue: String? = nil) async throws -> UUID {
        state = RoomState(id: Self.roomID, game: game, title: title, capacity: capacity, stake: stake, locked: password != nil,
                          status: "waiting", hostUid: Self.me, currentMatch: nil, seats: [Self.seat(0, me: true, ready: true)],
                          snakesMap: snakesMap, archeryVenue: archeryVenue)
        return Self.roomID
    }

    func joinRoom(_ id: UUID, password: String?) async throws -> RoomState {
        let room = lobbyRooms.first { $0.id == id }.map { configured($0, game: lobbyGame) }
        if room?.isFull == true { throw SupabaseService.ServiceError.roomFull }
        if room?.locked == true, password != "1234" { throw SupabaseService.ServiceError.wrongPassword }
        if let room {
            var seats = [Self.seat(0, me: false, ready: true), Self.seat(1, me: true, ready: false)]
            for index in 2...3 where index <= room.seated {
                seats.append(RoomSeat(seat: index, uid: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", index))!,
                                      nickname: "친구", tag: index, avatarStyle: index, botLevel: nil,
                                      ready: false, present: true, wins: 4, games: 10))
            }
            state = RoomState(id: room.id, game: lobbyGame, title: room.title, capacity: room.capacity, stake: room.stake,
                              locked: room.locked, status: room.status, hostUid: Self.other, currentMatch: nil, seats: seats,
                              snakesMap: room.snakesMap, archeryVenue: room.archeryVenue)
        } else {
            state = Self.makeState(hostIsMe: false, otherReady: false, stake: 100_000)
        }
        return state!
    }

    func leaveRoom(_ id: UUID) async throws { state = nil }
    func roomState(_ id: UUID) async throws -> RoomState {
        if slowRoom, !delayedRoom {
            delayedRoom = true
            try await Task.sleep(for: .seconds(15))
        }
        let state = try current()
        if let delay = evictDelay { evictDelay = nil; evictAt = Date().addingTimeInterval(delay) }
        return state
    }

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
        guard let index = (0..<s.capacity).first(where: { index in !s.seats.contains { $0.seat == index } }) else {
            throw SupabaseService.ServiceError.roomFull
        }
        let bot = RoomSeat(seat: index, uid: nil, nickname: nil, tag: nil, avatarStyle: nil, botLevel: level, ready: true, present: true,
                           wins: 0, games: 0)
        return try replace(seats: s.seats + [bot])
    }

    func removeBot(_ id: UUID, seat: Int) async throws -> RoomState {
        try replace(seats: try current().seats.filter { !($0.isBot && $0.seat == seat) })
    }

    func start(_ id: UUID, log: JSONValue) async throws -> RoomStartResponse {
        let s = try current()
        guard s.canStart else { throw SupabaseService.ServiceError.notReady }
        // 4인 활쏘기·오목·알까기 방은 고정 토너먼트(사람 둘·상금 20만, 대진 [2,3,0,1])를 연다.
        if let game = GameID(rawValue: s.game), RoomCapacity.isTournament(game: game, capacity: s.capacity) {
            _ = try replace(status: "playing", tournament: FixtureTournamentBackend.tournamentID)
            return .tournament(FixtureTournamentBackend.state(tournamentFlow, game: s.game))
        }
        _ = try replace(status: "playing")
        if s.capacity > 2, s.seats.filter({ !$0.isBot }).count == 1 {
            return .bots(levels: s.seats.filter(\.isBot).sorted { $0.seat < $1.seat }.compactMap(\.botLevel))
        }
        if s.capacity > 2 {
            // 사람 여럿의 3–4인 방은 가위바위보부터 시작하는 N좌석 판 행을 준다. 실제 서버처럼 앱이 보낸 첫 로그를 그대로 담고,
            // 앱은 고정 모드에서 이 행을 고정 판으로 연다.
            let seats = s.seats.sorted { $0.seat < $1.seat }
            var row = MatchRow(id: UUID(), code: "000000", hostUid: Self.me, guestUid: nil, hostName: "나#0001", guestName: nil,
                               log: try JSONEncoder().encode(log), eventCount: 0,
                               status: "playing", totals: nil, roomId: s.id)
            row.seatCount = s.capacity
            row.seatUids = seats.map(\.uid)
            row.groupSeats = seats.map { GroupSeat(seat: $0.seat, uid: $0.uid, name: $0.displayName, avatarStyle: $0.avatarStyle,
                                                  bot: $0.botLevel, dropped: false, rank: nil) }
            return .match(row)
        }
        return .bot(level: s.seats.first(where: \.isBot)?.botLevel ?? "normal", archeryVenue: s.archeryVenue)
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

    func takeRoomNotice() async throws -> RoomNotice? {
        // 앉아 있는 장면에서는 방에서 빠진 뒤에야 알림이 생긴다.
        guard evictAt == nil, evictDelay == nil else { return nil }
        defer { notice = nil }
        return notice
    }

    func respond(_ invite: UUID, accept: Bool) async throws -> RoomState? {
        let matgo = invites.first { $0.id == invite && $0.game == "matgo" }
        invites.removeAll { $0.id == invite }
        guard accept else { return nil }
        state = Self.makeState(hostIsMe: false, otherReady: false, stake: matgo?.stake ?? 100_000, game: matgo?.game ?? "yacht")
        return state
    }
}
