import Testing
import Foundation
@testable import YachtDice

@Suite("전적 요약")
struct RecordsStoreTests {
    @Test("끝난 행에서 내 결과와 상대 이름을 뽑는다")
    func 요약() throws {
        let me = UUID(), them = UUID()
        func row(_ host: UUID, _ guest: UUID, hostName: String, guestName: String, winner: Int?, game: String, hostPlayer: String? = nil) -> MatchRow {
            MatchRow(id: UUID(), code: "000000", hostUid: host, guestUid: guest, hostName: hostName, guestName: guestName,
                     log: Data("{}".utf8), eventCount: 0, status: "finished", totals: nil, game: game,
                     hostPlayer: hostPlayer, guestPlayer: nil, winnerSeat: winner)
        }
        let rows = [
            row(me, them, hostName: "나", guestName: "상대", winner: 0, game: "omok"),
            row(them, me, hostName: "상대", guestName: "나", winner: 0, game: "yacht"),
            row(them, me, hostName: "상대", guestName: "나", winner: nil, game: "omok"),
            row(UUID(), me, hostName: "GC", guestName: "나", winner: 1, game: "omok", hostPlayer: "G:9"),
        ]
        let recent = RecordsStore.summarize(rows: rows, me: me.uuidString, myUid: me)
        #expect(recent.map(\.result) == ["승", "패", "무", "승"])
        #expect(recent.map(\.opponent) == ["상대", "상대", "상대", "GC"])
        #expect(recent.map(\.game) == ["omok", "yacht", "omok", "omok"])
    }

    @Test("앱을 다시 깔아 uid가 어느 좌석과도 다르지만 내 gamePlayerID가 좌석에 있으면 그 좌석으로 센다")
    func 재설치_요약() {
        let me = "G:9"
        let 새_uid = UUID()
        let row = MatchRow(id: UUID(), code: "000000", hostUid: UUID(), guestUid: UUID(),
                           hostName: "나", guestName: "상대", log: Data("{}".utf8), eventCount: 0,
                           status: "finished", totals: nil, game: "omok",
                           hostPlayer: me, guestPlayer: nil, winnerSeat: 0)
        let recent = RecordsStore.summarize(rows: [row], me: me, myUid: 새_uid)
        #expect(recent.count == 1, "예전 uid의 판도 gamePlayerID로 내 것이어야 한다")
        #expect(recent.first?.result == "승")
        #expect(recent.first?.opponent == "상대")
    }

    @Test("3–4인 판은 내 좌석의 순위로 승패를 정하고 상대를 함께 둔 사람 수로 보인다") @MainActor
    func 여럿_판_요약() throws {
        // samples/finished.json: 순위 [4, 1, 3, 2], 좌석 3은 컴퓨터라 사람 1등은 좌석 1이다.
        var row = try JSONDecoder().decode(MatchRow.self, from: Data(GroupMatchSampleTests.finished.utf8))
        let winner = try #require(row.seatUids[1]), loser = try #require(row.seatUids[2])
        let won = RecordsStore.summarize(rows: [row], me: winner.uuidString.lowercased(), myUid: winner)
        #expect(won.map(\.result) == ["승"], "방장·손님 칸이 아닌 좌석의 판이 빠졌거나 승패가 틀렸다: \(won)")
        #expect(won.map(\.opponent) == ["3명과의 판"])
        #expect(RecordsStore.summarize(rows: [row], me: loser.uuidString, myUid: loser).map(\.result) == ["패"])
        // 방장 좌석 0도 host_uid가 아니라 좌석의 순위로 센다(빠져 4등).
        let host = RecordsStore.summarize(rows: [row], me: row.hostUid.uuidString, myUid: row.hostUid)
        #expect(host.map(\.result) == ["패"] && host.map(\.opponent) == ["3명과의 판"])
        // 사람이 모두 1등으로 같으면(돈을 돌려받는 판) 무승부다.
        row.groupSeats = row.groupSeats.map {
            GroupSeat(seat: $0.seat, uid: $0.uid, name: $0.name, avatarStyle: $0.avatarStyle, bot: $0.bot, dropped: false,
                      rank: $0.bot == nil ? 1 : 4)
        }
        #expect(RecordsStore.summarize(rows: [row], me: winner.uuidString, myUid: winner).map(\.result) == ["무"])
    }

    @Test("플레이어 키는 Game Center id가 uid를 이기고, 없으면 uid를 소문자로 낮춘다")
    func 플레이어_키() {
        let uid = UUID()
        #expect(RecordsStore.playerKey(playerID: "G:9", uid: uid) == "G:9")
        #expect(RecordsStore.playerKey(playerID: nil, uid: uid) == uid.uuidString.lowercased())
        #expect(RecordsStore.playerKey(playerID: nil, uid: nil) == nil)
    }

    @Test("로그인했으면 Game Center id와 지금 uid를 함께 읽고, 아니면 uid만 읽는다")
    func 읽을_키() {
        let uid = UUID()
        #expect(RecordsStore.playerKeys(playerID: "G:9", uid: uid) == ["G:9", uid.uuidString.lowercased()])
        #expect(RecordsStore.playerKeys(playerID: nil, uid: uid) == [uid.uuidString.lowercased()])
        #expect(RecordsStore.playerKeys(playerID: "G:9", uid: nil) == ["G:9"])
        #expect(RecordsStore.playerKeys(playerID: nil, uid: nil).isEmpty)
    }

    @Test("두 식별자로 쪼개진 줄을 게임별로 더하고 게임 순서로 늘어놓는다")
    func 합치기() {
        let rows = [
            RecordRow(player: "uid", game: "omok", wins: 3, losses: 1, draws: 1),
            RecordRow(player: "G:9", game: "omok", wins: 1, losses: 2, draws: 0),
            RecordRow(player: "uid", game: "yacht", wins: 2, losses: 0, draws: 0),
            RecordRow(player: "G:9", game: "alkkagi", wins: 0, losses: 1, draws: 0),
        ]
        let merged = RecordsStore.merge(rows, as: "G:9")
        #expect(merged == [
            RecordRow(player: "G:9", game: "yacht", wins: 2, losses: 0, draws: 0),
            RecordRow(player: "G:9", game: "omok", wins: 4, losses: 3, draws: 1),
            RecordRow(player: "G:9", game: "alkkagi", wins: 0, losses: 1, draws: 0),
        ])
    }

    /// 처음 몇 번은 망이 끊긴 것처럼 실패하는 Game Center.
    final class FlakySubmitter: GameCenterAuthenticating, @unchecked Sendable {
        private let lock = NSLock()
        private var failuresLeft: Int
        private(set) var attempts: [String] = []
        private(set) var succeeded: [Int] = []
        init(failures: Int) { failuresLeft = failures }
        func authenticate() async throws -> (playerID: String, name: String) { ("G:9", "나") }
        func submitScore(_ score: Int, leaderboardID: String) async throws {
            let fail = lock.withLock { () -> Bool in
                attempts.append(leaderboardID)
                if failuresLeft > 0 { failuresLeft -= 1; return true }
                succeeded.append(score)
                return false
            }
            if fail { throw URLError(.notConnectedToInternet) }
        }
    }

    @Test("리더보드 제출이 실패하면 다음에 다시 올리고, 올라간 같은 승수는 다시 올리지 않는다")
    @MainActor
    func 실패_재시도() async {
        let fake = FlakySubmitter(failures: 1)
        let gameCenter = GameCenterService(authenticator: fake)
        await gameCenter.authenticate()
        let store = RecordsStore(service: SupabaseService(), gameCenter: gameCenter)
        let rows = [RecordRow(player: "G:9", game: "omok", wins: 3, losses: 0, draws: 0)]
        await store.submitWins(rows)
        await store.submitWins(rows)
        await store.submitWins(rows)
        #expect(fake.attempts == ["wins.omok", "wins.omok"], "실패한 승수를 다시 올리지 않았거나 올라간 승수를 또 올렸다")
        #expect(fake.succeeded == [3])
        await store.submitWins([RecordRow(player: "G:9", game: "omok", wins: 4, losses: 0, draws: 0)])
        #expect(fake.succeeded == [3, 4])
    }

    @Test("로그인하지 않았으면 리더보드에 올리지 않는다")
    @MainActor
    func 미로그인() async {
        let fake = FlakySubmitter(failures: 0)
        let store = RecordsStore(service: SupabaseService(), gameCenter: GameCenterService(authenticator: fake))
        await store.submitWins([RecordRow(player: "uid", game: "omok", wins: 3, losses: 0, draws: 0)])
        #expect(fake.attempts.isEmpty)
    }
}
