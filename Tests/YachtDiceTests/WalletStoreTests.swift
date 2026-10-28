import Foundation
import Testing
@testable import YachtDice

@MainActor
final class RecordingWalletBackend: WalletBackend {
    var status = WalletStatus(balance: 320_000, held: 0, attendanceToday: false, botToday: 0, botCap: 500_000)
    var statusCalls = 0
    func walletStatus() async throws -> WalletStatus { statusCalls += 1; return status }
    func claimAttendance() async throws -> WalletStatus {
        if !status.attendanceToday {
            status = WalletStatus(balance: status.balance + 100_000, held: status.held, attendanceToday: true,
                                  botToday: status.botToday, botCap: status.botCap)
        }
        return status
    }
    func walletEntries(before: Int?, limit: Int) async throws -> [WalletEntry] { [] }
    func peekRoom(code: String) async throws -> RoomPeek { RoomPeek(game: "yacht", hostName: "주사위#0042", stake: 100_000) }
    func startBotGame(game: String, level: String) async throws -> UUID { UUID() }
    func claimBotReward(ticket: UUID) async throws -> BotReward { BotReward(paid: 0, today: 0, cap: 500_000, balance: status.balance) }
    func reportMatchResult(match: UUID, finished: Bool, winner: Int?) async throws {}
    func matchMoney(match: UUID) async throws -> MatchMoney? { nil }
}

@Suite("지갑 저장소") @MainActor
struct WalletStoreTests {
    @Test func 계정이_아니면_지갑을_읽지_않는다() async {
        let backend = RecordingWalletBackend()
        let store = WalletStore(backend: backend, isAccount: { false })
        await store.refresh()
        #expect(store.status == nil)
        #expect(backend.statusCalls == 0)
    }

    @Test func 출석을_받으면_잔액과_출석_여부가_바뀐다() async {
        let backend = RecordingWalletBackend()
        let store = WalletStore(backend: backend, isAccount: { true })
        await store.refresh()
        #expect(store.status?.balance == 320_000)
        await store.claimAttendance()
        #expect(store.status?.attendanceToday == true)
        #expect(store.status?.balance == 420_000)
    }

    @Test func 서버의_지갑_응답을_읽는다() throws {
        let status = try JSONDecoder().decode(WalletStatus.self, from: Data(#"{"balance":1100000,"held":100000,"attendanceToday":true,"botToday":60000,"botCap":500000,"claimed":true}"#.utf8))
        #expect(status == WalletStatus(balance: 1_100_000, held: 100_000, attendanceToday: true, botToday: 60_000, botCap: 500_000))
        let money = try JSONDecoder().decode(MatchMoney.self, from: Data(#"{"state":"pending","stake":100000,"amount":0,"balanceAfter":null}"#.utf8))
        #expect(money == MatchMoney(state: .pending, stake: 100_000, amount: 0, balanceAfter: nil))
        let peek = try JSONDecoder().decode(RoomPeek.self, from: Data(#"{"game":"omok","hostName":"가나#0001","stake":null}"#.utf8))
        #expect(peek.stake == nil)
    }
}
