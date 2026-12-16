import Foundation
import Testing
import Supabase
import GameCore
@testable import YachtDice

@MainActor
final class RecordingRoomBackend: RoomBackend {
    var lobbyArgs: [(Bool, Bool, Int?)] = []
    var lobbyResult: [LobbyRoom] = []
    var lobbyError: Error?
    var lobbyHandler: ((Bool, Bool, Int?) async throws -> [LobbyRoom])?
    var stateCalls = 0, heartbeats = 0
    var current: RoomState
    var startResult: RoomStartResponse = .bot(level: "normal")
    var mine: RoomState?
    init(state: RoomState) { current = state }
    func lobby(game: String, openSeat: Bool, noPassword: Bool, maxStake: Int?) async throws -> [LobbyRoom] {
        lobbyArgs.append((openSeat, noPassword, maxStake))
        if let lobbyHandler { return try await lobbyHandler(openSeat, noPassword, maxStake) }
        if let lobbyError { throw lobbyError }
        return lobbyResult
    }
    var createdMaps: [String?] = []
    func createRoom(game: String, title: String, stake: Int, capacity: Int, password: String?, snakesMap: String?, archeryVenue: String? = nil) async throws -> UUID {
        createdMaps.append(snakesMap); return current.id
    }
    func joinRoom(_ id: UUID, password: String?) async throws -> RoomState { current }
    func leaveRoom(_ id: UUID) async throws {}
    /// 있으면 방 상태 읽기가 이 오류로 실패한다(내 자리가 사라졌다).
    var stateError: (any Error)?
    func roomState(_ id: UUID) async throws -> RoomState {
        stateCalls += 1
        if let stateError { throw stateError }
        return current
    }
    /// 서버에 남은 추방 알림. 받으면 서버처럼 지운다.
    var pendingNotice: RoomNotice?
    var noticeCalls = 0
    var noticeError: (any Error)?
    func takeRoomNotice() async throws -> RoomNotice? {
        noticeCalls += 1
        if let noticeError { throw noticeError }
        defer { pendingNotice = nil }
        return pendingNotice
    }
    func setReady(_ id: UUID, ready: Bool) async throws -> RoomState { current }
    func setStake(_ id: UUID, stake: Int) async throws -> RoomState { current }
    func heartbeat(_ id: UUID) async throws { heartbeats += 1 }
    func addBot(_ id: UUID, level: String) async throws -> RoomState { current }
    func removeBot(_ id: UUID, seat: Int) async throws -> RoomState { current }
    /// 시작할 때 보낸 첫 로그.
    var startedLogs: [JSONValue] = []
    /// 있으면 실제 서버처럼 보낸 첫 로그를 이 행에 그대로 담아 돌려준다.
    var echoRow: MatchRow?
    /// 있으면 시작이 이 오류로 거절된다.
    var startError: (any Error)?
    func start(_ id: UUID, log: JSONValue) async throws -> RoomStartResponse {
        startedLogs.append(log)
        if let startError { throw startError }
        if var row = echoRow { row.log = try JSONEncoder().encode(log); return .match(row) }
        return startResult
    }
    func finishBot(_ id: UUID) async throws {}
    func search(_ query: String, game: String) async throws -> [AccountHit] { [] }
    func invite(_ id: UUID, to: UUID) async throws {}
    func myInvites() async throws -> [RoomInvite] { [] }
    func respond(_ invite: UUID, accept: Bool) async throws -> RoomState? { accept ? current : nil }
    func myRoom() async throws -> RoomState? { mine }
}

@Suite("대기실 저장소") @MainActor
struct RoomStoreTests {
    static let host = UUID(uuidString: "00000000-0000-4000-8000-0000000000a1")!
    static let json = #"""
    {"id":"10000000-0000-4000-8000-000000000001","game":"yacht","title":"친구끼리","capacity":2,"stake":100000,"locked":true,
     "status":"waiting","hostUid":"00000000-0000-4000-8000-0000000000a1","currentMatch":null,
     "seats":[{"seat":0,"uid":"00000000-0000-4000-8000-0000000000a1","nickname":"주사위","tag":42,"avatarStyle":3,"botLevel":null,
               "ready":true,"present":true,"wins":13,"games":21},
              {"seat":1,"uid":null,"nickname":null,"tag":null,"avatarStyle":null,"botLevel":"hard","ready":true,"present":true,"wins":0,"games":0}]}
    """#

    private func state() throws -> RoomState { try JSONDecoder().decode(RoomState.self, from: Data(Self.json.utf8)) }

    @Test func 활쏘기_방의_사로와_구형_응답을_해독한다() throws {
        #expect(try state().archeryVenue == nil)
        let json = Self.json.replacingOccurrences(of: #""game":"yacht""#, with: #""game":"archery","archeryVenue":"snow""#)
        #expect(try JSONDecoder().decode(RoomState.self, from: Data(json.utf8)).archeryVenue == "snow")
        let lobby = #"{"id":"10000000-0000-4000-8000-000000000001","title":"사로","capacity":2,"seated":1,"stake":10000,"locked":false,"status":"waiting""#
        #expect(try JSONDecoder().decode(LobbyRoom.self, from: Data((lobby + "}").utf8)).archeryVenue == nil)
        #expect(try JSONDecoder().decode(LobbyRoom.self, from: Data((lobby + #","archeryVenue":"coast"}"#).utf8)).archeryVenue == "coast")
        let params = SupabaseService.createRoomParameters(game: "archery", title: "사로", stake: 10000, capacity: 2,
                                                        password: nil, snakesMap: nil, archeryVenue: "snow")
        #expect(params["p_archery_venue"] == .string("snow"))
    }

    @Test func 컴퓨터_응답은_메뉴_선택보다_우선한다() async throws {
        let previous = UserDefaults.standard.object(forKey: "archery.venue")
        defer { UserDefaults.standard.set(previous, forKey: "archery.venue") }
        UserDefaults.standard.set("forest", forKey: "archery.venue")
        for venue in ["snow", "random", "null"] {
            let json = Self.json.replacingOccurrences(of: #""game":"yacht""#, with: #""game":"archery""#)
            let backend = RecordingRoomBackend(state: try JSONDecoder().decode(RoomState.self, from: Data(json.utf8)))
            let value = venue == "null" ? "null" : "\"\(venue)\""
            backend.startResult = try JSONDecoder().decode(RoomStartResponse.self,
                from: Data("{\"kind\":\"bot\",\"level\":\"normal\",\"archeryVenue\":\(value)}".utf8))
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-noPush", "-noGameCenter"], roomBackend: backend)
            defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
            await container.rooms.resume(backend.current.id)
            try await container.startRoom()
            guard case .playingArchery(let match) = container.status else { Issue.record("컴퓨터 판을 열지 못했다"); continue }
            #expect(match.archeryVenue == (venue == "null" ? "random" : venue))
        }
    }

    @Test func 뱀주사위_기기_판_응답은_컴퓨터_수와_맵을_준다() throws {
        let one = try JSONDecoder().decode(RoomStartResponse.self, from: Data(#"{"kind":"bot","level":"normal","map":"ice"}"#.utf8))
        #expect(one == .snakesBots(computers: 1, map: .ice))
        let three = try JSONDecoder().decode(RoomStartResponse.self,
                                             from: Data(#"{"kind":"bot","level":"normal","bots":["normal","normal","normal"],"map":"moon"}"#.utf8))
        #expect(three == .snakesBots(computers: 3, map: .moon))
        #expect(try JSONDecoder().decode(RoomStartResponse.self, from: Data(#"{"kind":"bot","level":"hard"}"#.utf8)) == .bot(level: "hard"))
    }

    @Test func 초대는_사과_게임까지_받는다() {
        #expect(SupabaseService.myInvitesParameters
            == ["p_matgo": .bool(true), "p_seotda": .bool(true), "p_snakes": .bool(true), "p_apple": .bool(true)])
    }

    @Test("푸시 토큰은 이 앱이 아는 게임 목록을 함께 올린다(그 게임을 모르는 앱에는 초대 푸시를 보내지 않는다)")
    func 푸시_토큰은_아는_게임을_함께_올린다() throws {
        let parameters = SupabaseService.deviceTokenParameters(token: "tok")
        #expect(parameters.p_token == "tok" && parameters.p_platform == "ios")
        #expect(parameters.p_games == SupabaseService.rulesVersions.keys.sorted() && parameters.p_games.contains(Snakes.id))
    }

    @Test func 규칙_버전에_뱀주사위가_있다() throws {
        #expect(SupabaseService.rulesVersions[Snakes.id] == Snakes.rulesVersion && Snakes.rulesVersion == 1)
        #expect(try SupabaseService.initialLog(for: Snakes.id) == JSONDecoder().decode(JSONValue.self, from: Data(#"{"rulesVersion":1}"#.utf8)))
    }

    @Test func 고정_대기실은_컴퓨터를_앉히거나_로비_방에_들어가도_뱀주사위_맵을_지킨다() async throws {
        let fixture = FixtureRoomBackend(arguments: ["-fakeRooms", "-fakeLobby"])
        let id = try await fixture.createRoom(game: "snakes", title: "뱀", stake: 10_000, capacity: 4, password: nil, snakesMap: "random")
        #expect(try await fixture.addBot(id, level: "normal").snakesMap == "random")
        #expect(try await fixture.setStake(id, stake: 50_000).snakesMap == "random")
        let rooms = try await fixture.lobby(game: "snakes", openSeat: false, noPassword: false, maxStake: nil)
        #expect(!rooms.isEmpty && rooms.allSatisfy { $0.snakesMap != nil })
        if let open = rooms.first(where: { !$0.isFull && !$0.locked }) {
            #expect(try await fixture.joinRoom(open.id, password: nil).snakesMap == open.snakesMap)
        }
    }

    @Test("고정 로비의 방 판돈은 게임마다 고를 수 있는 판돈 안에 있다(섯다에 50만 원 방이 없다)")
    func 고정_로비의_판돈은_게임의_판돈_안이다() async throws {
        let fixture = FixtureRoomBackend(arguments: ["-fakeRooms", "-fakeLobby"])
        for game in GameID.allCases {
            let rooms = try await fixture.lobby(game: game.rawValue, openSeat: false, noPassword: false, maxStake: nil)
            #expect(!rooms.isEmpty && rooms.allSatisfy { StakeRules.options(for: game).contains($0.stake) }, "\(game)")
        }
    }

    @Test func 방_상태와_로비·초대의_맵을_읽는다() throws {
        #expect(try state().snakesMap == nil)
        let snakes = Self.json.replacingOccurrences(of: #""game":"yacht""#, with: #""game":"snakes","snakesMap":"ice""#)
        #expect(try JSONDecoder().decode(RoomState.self, from: Data(snakes.utf8)).snakesMap == "ice")
        let lobby = #"{"id":"10000000-0000-4000-8000-000000000001","title":"뱀","capacity":4,"seated":2,"stake":10000,"locked":false,"status":"waiting""#
        #expect(try JSONDecoder().decode(LobbyRoom.self, from: Data((lobby + "}").utf8)).snakesMap == nil)
        #expect(try JSONDecoder().decode(LobbyRoom.self, from: Data((lobby + #","snakesMap":"random"}"#).utf8)).snakesMap == "random")
        let invite = #"{"id":"10000000-0000-4000-8000-000000000002","roomId":"10000000-0000-4000-8000-000000000001","fromName":"하늘","title":"뱀","game":"snakes","seated":1,"capacity":2,"stake":10000"#
        #expect(try JSONDecoder().decode(RoomInvite.self, from: Data((invite + "}").utf8)).snakesMap == nil)
        #expect(try JSONDecoder().decode(RoomInvite.self, from: Data((invite + #","snakesMap":"pool"}"#).utf8)).snakesMap == "pool")
    }

    @Test func 뱀주사위_컴퓨터_자리는_단계_없이_컴퓨터다() throws {
        let bot = try #require(try state().seats.first { $0.isBot })
        #expect(bot.displayName(for: .snakes) == "컴퓨터")
        #expect(bot.displayName(for: .yacht) == bot.displayName && bot.displayName == "컴퓨터 (어려움)")
        let human = try #require(try state().seats.first { !$0.isBot })
        #expect(human.displayName(for: .snakes) == human.displayName)
    }

    @Test func 뱀주사위_방을_만들면_맵을_보낸다() async throws {
        let snakes = SupabaseService.createRoomParameters(game: "snakes", title: "뱀", stake: 10_000, capacity: 4, password: nil, snakesMap: "ice")
        #expect(snakes["p_snakes_map"] == .string("ice"))
        let yacht = SupabaseService.createRoomParameters(game: "yacht", title: "요트", stake: 10_000, capacity: 2, password: nil, snakesMap: nil)
        #expect(yacht["p_snakes_map"] == nil && yacht["p_game"] == .string("yacht"))
        let backend = RecordingRoomBackend(state: try state())
        let store = RoomStore(backend: backend)
        try await store.create(game: .snakes, title: "뱀", stake: 10_000, capacity: 4, password: nil, snakesMap: .random)
        try await store.create(game: .yacht, title: "요트", stake: 10_000, password: nil)
        #expect(backend.createdMaps == ["random", nil])
    }

    @Test func 서버의_방_상태를_읽는다() throws {
        let s = try state()
        #expect(s.title == "친구끼리" && s.capacity == 2 && s.stake == 100_000 && s.locked && s.hostUid == Self.host)
        #expect(s.seats.count == 2 && s.seats[0].displayName == "주사위#0042" && s.seats[1].botLevel == "hard")
        #expect(s.seats[1].displayName == "컴퓨터 (어려움)")
    }

    @Test func 승률은_판_수와_함께_쓰고_첫_판이면_첫_판이다() throws {
        let s = try state()
        #expect(s.seats[0].winRateText == "승률 62% · 21판")
        #expect(s.seats[1].winRateText == "첫 판")
    }

    @Test func 방_상자의_색은_꽉_참_잠김_열림_순으로_정한다() {
        let id = UUID()
        #expect(LobbyRoom(id: id, title: "a", capacity: 2, seated: 2, stake: 10_000, locked: false, status: "waiting").tone == .full)
        #expect(LobbyRoom(id: id, title: "a", capacity: 2, seated: 1, stake: 10_000, locked: true, status: "playing").tone == .full)
        #expect(LobbyRoom(id: id, title: "a", capacity: 2, seated: 1, stake: 10_000, locked: true, status: "waiting").tone == .locked)
        #expect(LobbyRoom(id: id, title: "a", capacity: 2, seated: 1, stake: 10_000, locked: false, status: "waiting").tone == .open)
    }

    @Test func 필터가_목록_요청으로_간다() async throws {
        let backend = RecordingRoomBackend(state: try state())
        backend.lobbyResult = [sampleRoom()]
        let store = RoomStore(backend: backend)
        store.filters = LobbyFilters(openSeat: false, noPassword: true, affordable: true)
        await store.loadLobby(game: .yacht, balance: 320_000)
        #expect(backend.lobbyArgs.count == 1)
        #expect(backend.lobbyArgs[0].0 == false && backend.lobbyArgs[0].1 == true && backend.lobbyArgs[0].2 == 320_000)
    }

    @Test func 대기실이_보이는_동안_상태를_읽고_가끔_접속_소식을_보낸다() async throws {
        let backend = RecordingRoomBackend(state: try state())
        let store = RoomStore(backend: backend, pollInterval: .milliseconds(2), heartbeatEvery: 3)
        try await store.join(try state().id, password: nil)
        store.startPolling()
        try await Task.sleep(for: .milliseconds(80))
        store.stopPolling()
        let reads = backend.stateCalls, beats = backend.heartbeats
        #expect(reads >= 3 && beats >= 1 && beats < reads)
        try await Task.sleep(for: .milliseconds(30))
        #expect(backend.stateCalls == reads, "멈춘 뒤에도 읽는다")
    }

    @Test func 시작_응답은_판_또는_컴퓨터다() throws {
        let bot = try JSONDecoder().decode(RoomStartResponse.self, from: Data(#"{"kind":"bot","level":"hard"}"#.utf8))
        #expect(bot == .bot(level: "hard"))
    }

    /// 로컬 하네스에서 뽑은 실제 `start_room` 응답(오목, 판돈 1만 원).
    static let startJSON = #"""
    {"kind": "match", "match": {"id": "9381f0e8-0257-4384-9ace-c0e29e8f3ff6", "log": {"moves": [], "rulesVersion": 3}, "code": "783832", "game": "omok", "clock": {"end": null, "seen": [null, null], "phase": "opening", "actors": [0, 1], "leftMs": null, "misses": [0, 0], "limitMs": 8000, "present": [false, false], "started": false, "deadline": null, "awaySince": ["2026-10-28T08:13:46.673695+00:00", "2026-10-28T08:13:46.673695+00:00"], "awayUsedMs": [0, 0], "turnMissed": false}, "stake": 10000, "status": "playing", "throws": [], "totals": null, "opening": {"round": 1, "thrown": [false, false]}, "room_id": "59e1599a-2f87-47d1-a60f-a4e38e1d02aa", "host_uid": "723c68d7-76de-4e85-ba4b-3b78a4af288f", "guest_uid": "10c9f0b3-7d2a-4131-8481-ae768f2e3758", "host_name": "짝방장#0902", "turn_seat": null, "created_at": "2026-10-28T17:13:46.673695+09:00", "end_reason": null, "guest_name": "짝손님#6734", "updated_at": "2026-10-28T17:13:46.673695+09:00", "event_count": 0, "host_player": null, "winner_seat": null, "guest_player": null}}
    """#

    @Test func 시작_응답의_판은_서버_행_모양을_읽고_방_꼬리표를_가진다() throws {
        let response = try JSONDecoder().decode(RoomStartResponse.self, from: Data(Self.startJSON.utf8))
        guard case .match(let row) = response else { Issue.record("판이 아니다: \(response)"); return }
        #expect(row.status == "playing" && row.guestUid != nil && row.game == "omok")
        #expect(row.roomId != nil, "방 꼬리표를 읽지 않는다")
        #expect(row.clock != nil && row.opening != nil)
    }

    @Test func 앉아_있는_동안은_대기실_화면과_상관없이_접속_소식을_보내고_뒤로_가거나_나가면_멈춘다() async throws {
        let backend = RecordingRoomBackend(state: try state())
        let store = RoomStore(backend: backend, pollInterval: .seconds(60), heartbeatEvery: 7, keepAliveInterval: .milliseconds(5))
        try await store.join(try state().id, password: nil)
        try await Task.sleep(for: .milliseconds(60))
        #expect(backend.heartbeats >= 3, "대기실 화면 없이 접속 소식을 보내지 않는다: \(backend.heartbeats)")
        store.foreground = false
        try await Task.sleep(for: .milliseconds(15))
        let paused = backend.heartbeats
        try await Task.sleep(for: .milliseconds(40))
        #expect(backend.heartbeats == paused, "앱이 뒤에 있는데도 보낸다")
        store.foreground = true
        try await Task.sleep(for: .milliseconds(40))
        #expect(backend.heartbeats > paused)
        await store.leave()
        try await Task.sleep(for: .milliseconds(15))
        let left = backend.heartbeats
        try await Task.sleep(for: .milliseconds(40))
        #expect(backend.heartbeats == left, "나간 뒤에도 보낸다")
    }

    @Test func 앱을_다시_열면_앉아_있던_방을_서버에서_찾는다() async throws {
        let backend = RecordingRoomBackend(state: try state())
        let store = RoomStore(backend: backend)
        await store.loadMine()
        #expect(store.room == nil)
        backend.mine = try state()
        await store.loadMine()
        #expect(store.room?.id == (try state()).id)
        await store.leave()
    }

    @Test func 방_만들기의_서버_오류는_한국어로_보인다() {
        for (message, expected) in [("invalid title", "방 제목은 1–20자다"), ("invalid password", "비밀번호는 숫자 4–8자리다"),
                                    ("log seats mismatch", "판을 열지 못했다. 앱을 업데이트해 주세요"),
                                    ("room is playing", "이미 시작한 방이다"), ("invalid capacity", "이 방 설정은 쓸 수 없다. 앱을 업데이트해 주세요")] {
            let mapped = SupabaseService.mappedError(PostgrestError(message: message))
            #expect(mapped.localizedDescription == expected, "\(message) → \(mapped.localizedDescription)")
        }
    }

    @Test func 서버가_세는_방식으로_제목이_길면_보내기_전에_막는다() async throws {
        let backend = RecordingRoomBackend(state: try state())
        let store = RoomStore(backend: backend)
        // 겹친 이모지 하나는 글자 하나로 보이지만 서버는 코드 포인트 일곱으로 센다.
        let family = "👨‍👩‍👧‍👦"
        await #expect(throws: SupabaseService.ServiceError.invalidTitle) {
            try await store.create(game: .yacht, title: String(repeating: family, count: 3), stake: 10000, password: nil)
        }
    }

    @Test func 사람_하나와_컴퓨터_여럿의_방은_컴퓨터_단계_목록으로_시작한다() throws {
        let many = try JSONDecoder().decode(RoomStartResponse.self,
                                            from: Data(#"{"kind":"bot","level":"normal","bots":["normal","hard","easy"]}"#.utf8))
        #expect(many == .bots(levels: ["normal", "hard", "easy"]))
        let one = try JSONDecoder().decode(RoomStartResponse.self, from: Data(#"{"kind":"bot","level":"hard"}"#.utf8))
        #expect(one == .bot(level: "hard"))
    }

    private func sampleRoom() -> LobbyRoom {
        LobbyRoom(id: UUID(), title: "한 판", capacity: 2, seated: 1, stake: 10_000, locked: false, status: "waiting")
    }

    @Test func 빈_목록은_실제_빈_로비와_필터_때문인_경우를_구분한다() async throws {
        let backend = RecordingRoomBackend(state: try state())
        let room = sampleRoom()
        backend.lobbyHandler = { open, _, _ in open ? [] : [room] }
        let store = RoomStore(backend: backend)
        await store.loadLobby(game: .yacht, balance: 320_000)
        #expect(store.lobby.isEmpty && store.lobbyIsFilteredEmpty && store.lobbyPhase == .loaded)
        store.filters = LobbyFilters(openSeat: false, noPassword: false, affordable: false)
        await store.loadLobby(game: .yacht, balance: 320_000)
        #expect(store.lobby.map(\.id) == [room.id] && !store.lobbyIsFilteredEmpty)
        backend.lobbyHandler = nil
        store.filters = LobbyFilters()
        await store.loadLobby(game: .yacht, balance: 320_000)
        #expect(store.lobby.isEmpty && !store.lobbyIsFilteredEmpty && store.lobbyPhase == .loaded)
    }

    @Test func 목록_실패를_남기고_다시_읽으면_회복한다() async throws {
        let backend = RecordingRoomBackend(state: try state())
        backend.lobbyResult = [sampleRoom()]
        let store = RoomStore(backend: backend)
        await store.loadLobby(game: .yacht, balance: nil)
        let ids = store.lobby.map(\.id)
        backend.lobbyError = URLError(.notConnectedToInternet)
        await store.loadLobby(game: .yacht, balance: nil)
        #expect(store.lobbyPhase == .failed && store.lobby.map(\.id) == ids)
        backend.lobbyError = nil
        await store.loadLobby(game: .yacht, balance: nil)
        #expect(store.lobbyPhase == .loaded && store.lobby.map(\.id) == ids)
    }

    @Test func 먼저_시작한_요청이_늦게_와도_새_목록을_덮지_않는다() async throws {
        let backend = RecordingRoomBackend(state: try state())
        let first = sampleRoom(), second = sampleRoom()
        var continuation: CheckedContinuation<[LobbyRoom], Never>?
        backend.lobbyHandler = { _, _, _ in await withCheckedContinuation { continuation = $0 } }
        let store = RoomStore(backend: backend)
        let older = Task { await store.loadLobby(game: .yacht, balance: nil) }
        while continuation == nil { await Task.yield() }
        #expect(store.lobbyPhase == .loading)
        backend.lobbyHandler = nil; backend.lobbyResult = [second]
        await store.loadLobby(game: .yacht, balance: nil)
        continuation?.resume(returning: [first])
        await older.value
        #expect(store.lobby.map(\.id) == [second.id] && store.lobbyPhase == .loaded)
    }

}
