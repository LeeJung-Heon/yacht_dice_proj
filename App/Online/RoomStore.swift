import Foundation
import Observation
import Supabase

@MainActor
protocol RoomBackend: AnyObject {
    func lobby(game: String, openSeat: Bool, noPassword: Bool, maxStake: Int?) async throws -> [LobbyRoom]
    /// `snakesMap`은 뱀주사위 방의 맵(`gym`…·`random`)이고 다른 게임은 nil이다.
    func createRoom(game: String, title: String, stake: Int, capacity: Int, password: String?, snakesMap: String?, archeryVenue: String?) async throws -> UUID
    func joinRoom(_ id: UUID, password: String?) async throws -> RoomState
    func leaveRoom(_ id: UUID) async throws
    func roomState(_ id: UUID) async throws -> RoomState
    func setReady(_ id: UUID, ready: Bool) async throws -> RoomState
    func setStake(_ id: UUID, stake: Int) async throws -> RoomState
    func heartbeat(_ id: UUID) async throws
    func addBot(_ id: UUID, level: String) async throws -> RoomState
    func removeBot(_ id: UUID, seat: Int) async throws -> RoomState
    func start(_ id: UUID, log: JSONValue) async throws -> RoomStartResponse
    func finishBot(_ id: UUID) async throws
    func search(_ query: String, game: String) async throws -> [AccountHit]
    func invite(_ id: UUID, to: UUID) async throws
    func myInvites() async throws -> [RoomInvite]
    func respond(_ invite: UUID, accept: Bool) async throws -> RoomState?
    func myRoom() async throws -> RoomState?
    /// 서버가 나를 대기실에서 뺀 까닭 가운데 가장 새 것(`take_room_notice`). 받으면 서버가 내 알림을 모두 지운다. 없으면 nil.
    func takeRoomNotice() async throws -> RoomNotice?
}

/// 로비 목록, 앉아 있는 대기실, 받은 초대. 대기실이 보이는 동안 상태를 짧게 다시 읽고, 앉아 있는 동안은 화면과 상관없이
/// (판이나 결과 화면에 있어도) 앱이 앞에 있으면 접속 소식을 보내 쓸기가 자리를 지우지 않게 한다.
@MainActor
@Observable
final class RoomStore {
    enum LobbyPhase: Equatable { case idle, loading, loaded, failed }
    private(set) var lobby: [LobbyRoom] = []
    private(set) var lobbyPhase: LobbyPhase = .idle
    private(set) var lobbyIsFilteredEmpty = false
    @ObservationIgnored private var lobbyGame: GameID?
    @ObservationIgnored private var lobbyRequest = UUID()
    private(set) var room: RoomState? {
        didSet { if (oldValue == nil) != (room == nil) { updateKeepAlive() } }
    }
    /// 앱이 앞에 있는가. 루트 화면이 scenePhase로 고친다.
    @ObservationIgnored var foreground = true { didSet { updateKeepAlive() } }
    private(set) var invites: [RoomInvite] = []
    /// 서버가 나를 대기실에서 뺀 까닭. 보고 있던 내 방이 사라졌을 때와 로비 목록을 읽을 때 받아 두고, 화면이 알림으로 보인 뒤
    /// `dismissNotice()`로 지운다.
    private(set) var notice: RoomNotice?
    var filters = LobbyFilters()
    @ObservationIgnored private let backend: RoomBackend
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private let heartbeatEvery: Int
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private let keepAliveInterval: Duration
    @ObservationIgnored private var keepAliveTask: Task<Void, Never>?

    init(backend: RoomBackend, pollInterval: Duration = .seconds(2), heartbeatEvery: Int = 7, keepAliveInterval: Duration = .seconds(15)) {
        self.backend = backend
        self.pollInterval = pollInterval
        self.heartbeatEvery = heartbeatEvery
        self.keepAliveInterval = keepAliveInterval
    }

    private func updateKeepAlive() {
        guard room != nil, foreground else { keepAliveTask?.cancel(); keepAliveTask = nil; return }
        guard keepAliveTask == nil else { return }
        keepAliveTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let id = self.room?.id else { return }
                try? await self.backend.heartbeat(id)
                try? await Task.sleep(for: self.keepAliveInterval)
            }
        }
    }

    func loadLobby(game: GameID, balance: Int?) async {
        let request = UUID(), selected = filters
        lobbyRequest = request
        if lobbyGame != game { lobby = []; lobbyIsFilteredEmpty = false; lobbyGame = game; lobbyPhase = .idle }
        if lobbyPhase == .idle { lobbyPhase = .loading }
        do {
            let list = try await backend.lobby(game: game.rawValue, openSeat: selected.openSeat, noPassword: selected.noPassword,
                                               maxStake: selected.affordable ? balance : nil)
            var filteredEmpty = false
            if list.isEmpty, selected.openSeat || selected.noPassword || selected.affordable {
                // 기본 빈자리 필터만 켜져 있어도, 실제 빈 로비인지 먼저 구분한다.
                let all = try await backend.lobby(game: game.rawValue, openSeat: false, noPassword: false, maxStake: nil)
                filteredEmpty = !all.isEmpty
            }
            guard lobbyRequest == request, !Task.isCancelled else { return }
            lobby = list; lobbyIsFilteredEmpty = filteredEmpty; lobbyPhase = .loaded
            // 앱을 닫은 사이나 로비를 보는 사이에 대기실에서 빠졌으면 까닭을 받고, 앉아 있다고 알던 방은 다시 읽어 치운다.
            if await takeNotice(), room != nil { await refreshRoom() }
        } catch {
            guard lobbyRequest == request, !Task.isCancelled else { return }
            // 읽던 목록을 지우지 않고 오류를 남겨 재시도할 수 있게 한다.
            lobbyPhase = .failed
        }
    }

    func create(game: GameID, title: String, stake: Int, capacity: Int = 2, password: String?, snakesMap: SnakesMapChoice? = nil, archeryVenue: String? = nil) async throws {
        // 서버는 코드 포인트로 센다. 겹친 이모지처럼 한 글자로 보여도 길 수 있어 같은 방식으로 미리 막는다.
        guard (1...20).contains(title.trimmingCharacters(in: .whitespaces).unicodeScalars.count) else {
            throw SupabaseService.ServiceError.invalidTitle
        }
        let id = try await backend.createRoom(game: game.rawValue, title: title, stake: stake, capacity: capacity, password: password,
                                              snakesMap: snakesMap?.wire, archeryVenue: archeryVenue)
        room = try await backend.roomState(id)
    }

    func join(_ id: UUID, password: String?) async throws { room = try await backend.joinRoom(id, password: password) }

    /// 앱을 다시 열었을 때 서버에 앉아 있는 방을 묻는다. 있으면 그 방으로 돌아갈 수 있다.
    func loadMine() async { if let mine = try? await backend.myRoom() { room = mine } }

    /// 앱을 다시 연 뒤처럼 이미 앉아 있는 방을 읽어 온다.
    func resume(_ id: UUID) async { if let state = try? await backend.roomState(id) { room = state } }

    func leave() async {
        stopPolling()
        if let id = room?.id { try? await backend.leaveRoom(id) }
        room = nil
    }

    func refreshRoom() async {
        guard let id = room?.id else { return }
        do {
            let state = try await backend.roomState(id)
            // 읽는 사이 나갔거나 다른 방으로 옮겼으면 늦게 닿은 상태로 덮지 않는다.
            if room?.id == id { room = state }
        } catch {
            // 읽는 사이 스스로 나갔으면(`leave`) 방은 이미 비었고 알림도 묻지 않는다.
            guard SupabaseService.ServiceError.roomNotFound.matches(error), room?.id == id else { return }
            room = nil
            stopPolling()
            // 방이 닫혔거나 서버가 나를 뺐다. 뺀 것이면 까닭이 남아 있다.
            await takeNotice()
        }
    }

    /// 서버에 남은 추방 알림을 받는다. 없거나 읽지 못하면 아직 닫지 않은 알림을 그대로 둔다. 새로 받았으면 참이다.
    @discardableResult
    private func takeNotice() async -> Bool {
        guard let fresh = try? await backend.takeRoomNotice() else { return false }
        notice = fresh
        return true
    }

    /// 알림을 보았다.
    func dismissNotice() { notice = nil }

    func setReady(_ ready: Bool) async throws { if let id = room?.id { room = try await backend.setReady(id, ready: ready) } }
    func setStake(_ stake: Int) async throws { if let id = room?.id { room = try await backend.setStake(id, stake: stake) } }
    func addBot(level: String) async throws { if let id = room?.id { room = try await backend.addBot(id, level: level) } }
    func removeBot(seat: Int) async throws { if let id = room?.id { room = try await backend.removeBot(id, seat: seat) } }

    func start(log: JSONValue) async throws -> RoomStartResponse? {
        guard let id = room?.id else { return nil }
        let result = try await backend.start(id, log: log)
        await refreshRoom()
        return result
    }

    func finishBot() async {
        if let id = room?.id { try? await backend.finishBot(id) }
        await refreshRoom()
    }

    /// 대기실 화면이 보일 때 부른다. 첫 번째와 `heartbeatEvery`번째마다 접속 소식을 보낸다.
    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self, let id = self.room?.id else { return }
                if tick % self.heartbeatEvery == 0 { try? await self.backend.heartbeat(id) }
                await self.refreshRoom()
                tick += 1
                try? await Task.sleep(for: self.pollInterval)
            }
        }
    }

    func stopPolling() { pollTask?.cancel(); pollTask = nil }

    func search(_ query: String, game: GameID) async -> [AccountHit] {
        (try? await backend.search(query, game: game.rawValue)) ?? []
    }

    func invite(_ uid: UUID) async throws { if let id = room?.id { try await backend.invite(id, to: uid) } }

    func loadInvites() async { if let list = try? await backend.myInvites() { invites = list } }

    /// 수락하면 그 대기실에 앉는다.
    func respond(_ invite: RoomInvite, accept: Bool) async throws {
        let state = try await backend.respond(invite.id, accept: accept)
        invites.removeAll { $0.id == invite.id }
        if let state { room = state }
    }
}

extension SupabaseService.ServiceError {
    /// 서버 오류가 이 경우인가. 매핑된 오류와 같은지 본다.
    func matches(_ error: any Error) -> Bool { (error as? SupabaseService.ServiceError) == self }
}

extension SupabaseService: RoomBackend {
    private func call<T: Decodable>(_ fn: String, _ params: [String: AnyJSON]) async throws -> T {
        do { return try await client.rpc(fn, params: params).execute().value }
        catch { throw Self.mappedError(error) }
    }

    private func perform(_ fn: String, _ params: [String: AnyJSON]) async throws {
        do { try await client.rpc(fn, params: params).execute() }
        catch { throw Self.mappedError(error) }
    }

    func lobby(game: String, openSeat: Bool, noPassword: Bool, maxStake: Int?) async throws -> [LobbyRoom] {
        try await call("lobby_rooms", ["p_game": .string(game), "p_open_seat": .bool(openSeat), "p_no_password": .bool(noPassword),
                                       "p_max_stake": maxStake.map { .integer($0) } ?? .null])
    }
    /// 앉는 RPC마다 싣는 게임별 규칙 버전. 서버가 좌석에 그 방 게임의 것을 적는다.
    private var rulesVersionsParameter: AnyJSON { .object(Self.rulesVersions.mapValues { .integer($0) }) }

    func createRoom(game: String, title: String, stake: Int, capacity: Int, password: String?, snakesMap: String?, archeryVenue: String? = nil) async throws -> UUID {
        try await call("create_room", Self.createRoomParameters(game: game, title: title, stake: stake, capacity: capacity,
                                                                password: password, snakesMap: snakesMap, archeryVenue: archeryVenue))
    }

    /// `create_room` 인자. 맵은 값이 있을 때만 싣는다(예전 서버와 다른 게임의 호출 모양을 그대로 둔다).
    static func createRoomParameters(game: String, title: String, stake: Int, capacity: Int, password: String?,
                                     snakesMap: String?, archeryVenue: String? = nil) -> [String: AnyJSON] {
        var params: [String: AnyJSON] = ["p_game": .string(game), "p_title": .string(title), "p_stake": .integer(stake),
                                         "p_capacity": .integer(capacity), "p_password": password.map { .string($0) } ?? .null,
                                         "p_rules_versions": .object(rulesVersions.mapValues { .integer($0) })]
        if let snakesMap { params["p_snakes_map"] = .string(snakesMap) }
        if game == "archery", let archeryVenue { params["p_archery_venue"] = .string(archeryVenue) }
        return params
    }
    func joinRoom(_ id: UUID, password: String?) async throws -> RoomState {
        // 토너먼트를 아는 앱이라고 알린다. 모르는 예전 앱은 4인 활쏘기·오목·알까기 방에서 업데이트 안내를 받는다.
        try await call("join_room", ["p_room": .string(id.uuidString), "p_password": password.map { .string($0) } ?? .null,
                                     "p_tournaments": .bool(true), "p_rules_versions": rulesVersionsParameter])
    }
    func leaveRoom(_ id: UUID) async throws { try await perform("leave_room", ["p_room": .string(id.uuidString)]) }
    func roomState(_ id: UUID) async throws -> RoomState { try await call("room_state", ["p_room": .string(id.uuidString)]) }
    func setReady(_ id: UUID, ready: Bool) async throws -> RoomState {
        try await call("set_ready", ["p_room": .string(id.uuidString), "p_ready": .bool(ready)])
    }
    func setStake(_ id: UUID, stake: Int) async throws -> RoomState {
        try await call("set_room_stake", ["p_room": .string(id.uuidString), "p_stake": .integer(stake)])
    }
    func heartbeat(_ id: UUID) async throws { try await perform("room_heartbeat", ["p_room": .string(id.uuidString)]) }
    func addBot(_ id: UUID, level: String) async throws -> RoomState {
        try await call("add_room_bot", ["p_room": .string(id.uuidString), "p_level": .string(level)])
    }
    func removeBot(_ id: UUID, seat: Int) async throws -> RoomState {
        try await call("remove_room_bot", ["p_room": .string(id.uuidString), "p_seat": .integer(seat)])
    }
    func start(_ id: UUID, log: JSONValue) async throws -> RoomStartResponse {
        let data = try JSONEncoder().encode(log)
        let any = try JSONDecoder().decode(AnyJSON.self, from: data)
        return try await call("start_room", ["p_room": .string(id.uuidString), "p_log": any])
    }
    func finishBot(_ id: UUID) async throws { try await perform("finish_room_bot", ["p_room": .string(id.uuidString)]) }
    func search(_ query: String, game: String) async throws -> [AccountHit] {
        try await call("search_accounts", ["p_query": .string(query), "p_game": .string(game)])
    }
    func invite(_ id: UUID, to: UUID) async throws {
        try await perform("invite_to_room", ["p_room": .string(id.uuidString), "p_to": .string(to.uuidString)])
    }
    /// 인자 없는 호출(예전 앱)에는 맞고 초대가 없다. 이 앱은 맞고를 알므로 함께 받는다.
    /// 이 앱이 아는 게임의 초대를 모두 받는다고 알린다(예전 앱은 뱀주사위·섯다·맞고 초대를 받지 않는다).
    static let myInvitesParameters: [String: AnyJSON] = ["p_matgo": .bool(true), "p_seotda": .bool(true), "p_snakes": .bool(true),
                                                         "p_apple": .bool(true)]
    func myInvites() async throws -> [RoomInvite] { try await call("my_invites", Self.myInvitesParameters) }
    func respond(_ invite: UUID, accept: Bool) async throws -> RoomState? {
        try await call("respond_invite", ["p_invite": .string(invite.uuidString), "p_accept": .bool(accept), "p_tournaments": .bool(true),
                                          "p_rules_versions": rulesVersionsParameter])
    }
    func myRoom() async throws -> RoomState? { try await call("my_room", [:]) }
    func takeRoomNotice() async throws -> RoomNotice? { try await call("take_room_notice", [:]) }
}
