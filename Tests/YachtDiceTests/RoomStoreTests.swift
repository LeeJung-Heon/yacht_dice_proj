import Foundation
import Testing
@testable import YachtDice

@MainActor
final class RecordingRoomBackend: RoomBackend {
    var lobbyArgs: [(Bool, Bool, Int?)] = []
    var stateCalls = 0, heartbeats = 0
    var current: RoomState
    var startResult: RoomStartResponse = .bot(level: "normal")
    init(state: RoomState) { current = state }
    func lobby(game: String, openSeat: Bool, noPassword: Bool, maxStake: Int?) async throws -> [LobbyRoom] {
        lobbyArgs.append((openSeat, noPassword, maxStake)); return []
    }
    func createRoom(game: String, title: String, stake: Int, capacity: Int, password: String?) async throws -> UUID { current.id }
    func joinRoom(_ id: UUID, password: String?) async throws -> RoomState { current }
    func leaveRoom(_ id: UUID) async throws {}
    func roomState(_ id: UUID) async throws -> RoomState { stateCalls += 1; return current }
    func setReady(_ id: UUID, ready: Bool) async throws -> RoomState { current }
    func setStake(_ id: UUID, stake: Int) async throws -> RoomState { current }
    func heartbeat(_ id: UUID) async throws { heartbeats += 1 }
    func addBot(_ id: UUID, level: String) async throws -> RoomState { current }
    func removeBot(_ id: UUID, seat: Int) async throws -> RoomState { current }
    func start(_ id: UUID, log: JSONValue) async throws -> RoomStartResponse { startResult }
    func finishBot(_ id: UUID) async throws {}
    func search(_ query: String, game: String) async throws -> [AccountHit] { [] }
    func invite(_ id: UUID, to: UUID) async throws {}
    func myInvites() async throws -> [RoomInvite] { [] }
    func respond(_ invite: UUID, accept: Bool) async throws -> RoomState? { accept ? current : nil }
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
}
