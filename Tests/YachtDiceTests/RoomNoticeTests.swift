import Foundation
import Testing
@testable import YachtDice

@Suite("추방 알림") @MainActor
struct RoomNoticeTests {
    static let json = #"{"reason":"funds","game":"matgo","title":"방 제목","stake":1000,"required":100000,"balance":35000}"#
    static let roomJSON = #"""
    {"id":"10000000-0000-4000-8000-000000000001","game":"matgo","title":"방 제목","capacity":2,"stake":1000,"locked":false,
     "status":"waiting","hostUid":"00000000-0000-4000-8000-0000000000a1","currentMatch":null,
     "seats":[{"seat":0,"uid":"00000000-0000-4000-8000-0000000000a1","nickname":"주사위","tag":42,"avatarStyle":3,"botLevel":null,
               "ready":true,"present":true,"wins":13,"games":21}]}
    """#

    private var notice: RoomNotice { get throws { try JSONDecoder().decode(RoomNotice.self, from: Data(Self.json.utf8)) } }
    private var room: RoomState { get throws { try JSONDecoder().decode(RoomState.self, from: Data(Self.roomJSON.utf8)) } }

    /// 방에 앉은 저장소와 그 서버 대역.
    private func seated() async throws -> (RoomStore, RecordingRoomBackend) {
        let backend = RecordingRoomBackend(state: try room)
        let store = RoomStore(backend: backend, pollInterval: .milliseconds(2))
        try await store.join(try room.id, password: nil)
        return (store, backend)
    }

    @Test("서버 알림을 읽고 필요한 돈과 내 돈을 본문에 적는다")
    func 디코딩과_문구() throws {
        let notice = try notice
        #expect(notice == RoomNotice(reason: "funds", game: "matgo", title: "방 제목", stake: 1_000, required: 100_000, balance: 35_000))
        #expect(RoomNotice.alertTitle == "방에서 나왔다")
        #expect(notice.message == "보유금이 이 방의 최대 판돈보다 적다. 필요한 돈 🪙 10만 원, 내 돈 🪙 3만 5천 원")
        let unknown = RoomNotice(reason: "later", game: "yacht", title: "방", stake: 10_000, required: 10_000, balance: 0)
        #expect(!unknown.message.contains("보유금"))
        #expect(try JSONDecoder().decode(RoomNotice?.self, from: Data("null".utf8)) == nil)
    }

    @Test("보고 있던 내 방이 사라지면 알림을 받아 든다")
    func 방이_사라질_때() async throws {
        let (store, backend) = try await seated()
        let expected = try notice
        backend.pendingNotice = expected
        backend.stateError = SupabaseService.ServiceError.roomNotFound
        await store.refreshRoom()
        #expect(store.room == nil)
        #expect(store.notice == expected)
        #expect(backend.noticeCalls == 1)
    }

    @Test("방이 그대로면 알림을 묻지 않고, 다른 오류로 읽지 못해도 묻지 않는다")
    func 방이_그대로일_때() async throws {
        let (store, backend) = try await seated()
        backend.pendingNotice = try notice
        await store.refreshRoom()
        backend.stateError = URLError(.notConnectedToInternet)
        await store.refreshRoom()
        #expect(store.room != nil && store.notice == nil && backend.noticeCalls == 0)
        await store.leave()
    }

    @Test("스스로 나가면 알림을 묻지 않는다")
    func 스스로_나갈_때() async throws {
        let (store, backend) = try await seated()
        backend.pendingNotice = try notice
        store.startPolling()
        await store.leave()
        try await Task.sleep(for: .milliseconds(30))
        #expect(store.room == nil && store.notice == nil && backend.noticeCalls == 0)
    }

    @Test("로비 목록을 새로 읽을 때 알림을 받고, 닫으면 사라진다")
    func 로비를_읽을_때() async throws {
        let backend = RecordingRoomBackend(state: try room)
        let store = RoomStore(backend: backend)
        let expected = try notice
        await store.loadLobby(game: .matgo, balance: 35_000)
        #expect(store.notice == nil && backend.noticeCalls == 1)
        backend.pendingNotice = expected
        await store.loadLobby(game: .matgo, balance: 35_000)
        #expect(store.notice == expected)
        // 다음 읽기에서 서버에 알림이 없어도 아직 닫지 않은 알림을 지우지 않는다.
        await store.loadLobby(game: .matgo, balance: 35_000)
        #expect(store.notice == expected && backend.noticeCalls == 3)
        store.dismissNotice()
        #expect(store.notice == nil)
    }

    @Test("알림을 읽지 못해도 로비 목록은 읽힌다")
    func 알림_읽기_실패() async throws {
        let backend = RecordingRoomBackend(state: try room)
        backend.noticeError = URLError(.timedOut)
        let store = RoomStore(backend: backend)
        await store.loadLobby(game: .matgo, balance: nil)
        #expect(store.lobbyPhase == .loaded && store.notice == nil)
    }

    @Test("로비에서 알림을 받았는데 앉아 있던 방이 남아 있으면 그 방을 다시 읽어 치운다")
    func 로비에서_받으면_남은_방을_치운다() async throws {
        let (store, backend) = try await seated()
        let expected = try notice
        backend.pendingNotice = expected
        backend.stateError = SupabaseService.ServiceError.roomNotFound
        await store.loadLobby(game: .matgo, balance: 35_000)
        #expect(store.room == nil && store.notice == expected)
    }

    @Test("고정 대기실은 -fakeRoomNotice일 때만 알림을 한 번 준다")
    func 고정_장면() async throws {
        let plain = FixtureRoomBackend(arguments: ["-fakeLobby"])
        #expect(try await plain.takeRoomNotice() == nil)
        let fixture = FixtureRoomBackend(arguments: ["-fakeLobby", "-fakeRoomNotice"])
        let first = try #require(try await fixture.takeRoomNotice())
        #expect(first.reason == "funds" && first.required > first.balance)
        #expect(first.required == StakeRules.minimumBalance(for: GameID(rawValue: first.game), stake: first.stake))
        #expect(try await fixture.takeRoomNotice() == nil)
    }

    @Test("대기실에 앉은 고정 장면은 방을 처음 읽은 지 2초 뒤 방이 사라지고 그때부터 알림이 있다")
    func 고정_대기실_장면() async throws {
        let fixture = FixtureRoomBackend(arguments: ["-fakeRoom", "guest", "-fakeRoomNotice"])
        let store = RoomStore(backend: fixture)
        // 대역을 만든 뒤 늦게 읽어도(앱이 늦게 떠도) 대기실이 먼저 보인다.
        try await Task.sleep(for: .milliseconds(300))
        await store.resume(FixtureRoomBackend.roomID)
        #expect(store.room != nil)
        #expect(try await fixture.takeRoomNotice() == nil)
        await store.refreshRoom()
        #expect(store.room != nil && store.notice == nil)
        try await Task.sleep(for: .milliseconds(2_100))
        await store.refreshRoom()
        #expect(store.room == nil)
        #expect(store.notice?.game == "yacht" && store.notice?.required == 100_000 && store.notice?.balance == 35_000)
    }
}
