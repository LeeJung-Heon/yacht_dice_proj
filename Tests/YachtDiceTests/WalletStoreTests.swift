import Foundation
import Testing
import GameCore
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
    var startCalls: [String] = []
    var claimTickets: [UUID] = []
    var failClaims = 0
    func startBotGame(game: String, level: String) async throws -> UUID { startCalls.append("\(game)/\(level)"); return UUID() }
    func claimBotReward(ticket: UUID) async throws -> BotReward {
        claimTickets.append(ticket)
        if failClaims > 0 { failClaims -= 1; throw URLError(.notConnectedToInternet) }
        return BotReward(paid: 15_000, today: 135_000, cap: 500_000, balance: status.balance + 15_000)
    }
    struct Report: Equatable { let match: UUID; let finished: Bool; let winner: Int? }
    var reports: [Report] = []
    var moneySequence: [MatchMoney?] = []
    var moneyCalls = 0
    var failReports = 0
    var failMoney = 0
    func reportMatchResult(match: UUID, finished: Bool, winner: Int?) async throws {
        if failReports > 0 { failReports -= 1; throw URLError(.notConnectedToInternet) }
        reports.append(Report(match: match, finished: finished, winner: winner))
    }
    func matchMoney(match: UUID) async throws -> MatchMoney? {
        moneyCalls += 1
        if failMoney > 0 { failMoney -= 1; throw URLError(.timedOut) }
        return moneySequence.isEmpty ? nil : moneySequence.count == 1 ? moneySequence[0] : moneySequence.removeFirst()
    }
}

@Suite("지갑 저장소") @MainActor
struct WalletStoreTests {
    @Test("고정 지갑의 잔액은 32만 원이고 -fakeWalletBalance로 바꾼다")
    func 고정_지갑_잔액() async throws {
        #expect(try await FixtureWalletBackend(arguments: ["-fakeWallet"]).walletStatus().balance == 320_000)
        let rich = FixtureWalletBackend(arguments: ["-fakeWallet", "-fakeWalletBalance", "1200000"])
        #expect(try await rich.walletStatus().balance == 1_200_000)
        #expect(FixtureWalletBackend.wanted(["-fakeWalletBalance", "1200000"]))
    }

    @Test("지갑 내역은 미션 보상과 아직 모르는 종류의 줄이 섞여도 읽힌다")
    func 모르는_내역_종류() throws {
        let json = #"""
        [{"id":3,"amount":20000,"balance_after":140000,"kind":"mission","game":"omok","opponent":null,"level":null,"created_at":"2026-11-10T01:02:03Z"},
         {"id":2,"amount":-500,"balance_after":120000,"kind":"tax","game":null,"opponent":null,"level":null,"created_at":"2026-11-10T01:02:03Z"},
         {"id":1,"amount":100000,"balance_after":120500,"kind":"attendance","game":null,"opponent":null,"level":null,"created_at":"2026-11-10T01:02:03Z"}]
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entries = try decoder.decode([WalletEntry].self, from: Data(json.utf8))
        #expect(entries.map(\.kind) == [.mission, .other, .attendance])
        #expect(WalletEntryRow.title(for: entries[0]) == "미션 보상")
        #expect(WalletEntryRow.icon(for: entries[0]) == "checkmark.seal.fill" && !WalletEntryRow.icon(for: entries[1]).isEmpty)
        #expect(WalletEntryRow.title(for: entries[1]) == "기타")
        #expect(WalletEntryRow.title(for: entries[2]) == "출석")
    }

    @Test("관리자 지급 줄은 관리자 지급으로 읽힌다")
    func 관리자_지급_내역() throws {
        let json = #"""
        [{"id":7,"amount":1000000,"balance_after":1581000,"kind":"grant","game":null,"opponent":null,"level":null,"created_at":"2026-11-10T06:30:14Z"}]
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entry = try #require(try decoder.decode([WalletEntry].self, from: Data(json.utf8)).first)
        #expect(entry.kind == .grant)
        #expect(WalletEntryRow.title(for: entry) == "관리자 지급")
        #expect(WalletEntryRow.icon(for: entry) == "sparkles")
    }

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


    private static let pending = MatchMoney(state: .pending, stake: 100_000, amount: 0, balanceAfter: nil)
    private static let settled = MatchMoney(state: .settled, stake: 100_000, amount: 100_000, balanceAfter: 420_000)

    @Test func 앱이_끝낸_판은_한_번_보고하고_정산되면_읽기를_멈춘다() async {
        let backend = RecordingWalletBackend(); backend.moneySequence = [Self.pending, Self.settled]
        let store = WalletStore(backend: backend, isAccount: { true }, pollInterval: .milliseconds(1))
        let id = UUID()
        await store.track(match: id, outcome: .win(seat: 0), serverEnded: false)
        #expect(backend.reports == [.init(match: id, finished: true, winner: 0)])
        #expect(backend.moneyCalls == 2)
        #expect(store.money(for: id) == Self.settled)
        #expect(backend.statusCalls == 1, "정산 뒤 잔액을 다시 읽지 않았다")
    }

    @Test func 서버가_끝낸_판은_보고하지_않고_돈만_읽는다() async {
        let backend = RecordingWalletBackend(); backend.moneySequence = [Self.settled]
        let store = WalletStore(backend: backend, isAccount: { true }, pollInterval: .milliseconds(1))
        await store.track(match: UUID(), outcome: .win(seat: 1), serverEnded: true)
        #expect(backend.reports.isEmpty)
        #expect(backend.moneyCalls == 1)
    }

    @Test func 끝나지_않은_판과_무승부는_그대로_보고한다() async {
        let backend = RecordingWalletBackend(); backend.moneySequence = [Self.settled]
        let store = WalletStore(backend: backend, isAccount: { true }, pollInterval: .milliseconds(1))
        let a = UUID(), b = UUID()
        await store.track(match: a, outcome: .unfinished, serverEnded: false)
        await store.track(match: b, outcome: .draw, serverEnded: false)
        #expect(backend.reports == [.init(match: a, finished: false, winner: nil), .init(match: b, finished: true, winner: nil)])
    }

    @Test func 판돈_없는_판은_돈을_보이지_않고_계정이_아니면_보고하지_않는다() async {
        let backend = RecordingWalletBackend()
        let store = WalletStore(backend: backend, isAccount: { true }, pollInterval: .milliseconds(1))
        let id = UUID()
        await store.track(match: id, outcome: .win(seat: 0), serverEnded: false)
        #expect(store.money(for: id) == nil)
        #expect(backend.moneyCalls == 1)
        let signedOut = RecordingWalletBackend()
        await WalletStore(backend: signedOut, isAccount: { false }).track(match: id, outcome: .draw, serverEnded: false)
        #expect(signedOut.reports.isEmpty && signedOut.moneyCalls == 0)
    }


    private func defaults() -> UserDefaults { UserDefaults(suiteName: "wallet-test-\(UUID().uuidString)")! }

    @Test func 로그인하지_않으면_컴퓨터_표를_받지_않는다() async {
        let backend = RecordingWalletBackend()
        let store = WalletStore(backend: backend, isAccount: { false }, defaults: defaults())
        await store.beginComputerGame(game: "omok", level: .normal)
        await store.finishComputerGame(won: true)
        #expect(backend.startCalls.isEmpty && backend.claimTickets.isEmpty)
    }

    @Test func 컴퓨터를_이기면_한_번만_청구하고_보상을_남긴다() async {
        let backend = RecordingWalletBackend()
        let store = WalletStore(backend: backend, isAccount: { true }, defaults: defaults())
        await store.refresh()
        await store.beginComputerGame(game: "omok", level: .hard)
        #expect(backend.startCalls == ["omok/hard"])
        await store.finishComputerGame(won: true)
        await store.finishComputerGame(won: true)
        #expect(backend.claimTickets.count == 1)
        #expect(store.lastReward == BotReward(paid: 15_000, today: 135_000, cap: 500_000, balance: 335_000))
        #expect(store.status?.balance == 335_000 && store.status?.botToday == 135_000)
    }

    @Test func 청구가_실패하면_다음_갱신에_같은_표로_다시_청구하고_성공하면_지운다() async {
        let backend = RecordingWalletBackend(); backend.failClaims = 1
        let store = WalletStore(backend: backend, isAccount: { true }, defaults: defaults())
        await store.beginComputerGame(game: "yacht", level: .normal)
        await store.finishComputerGame(won: true)
        #expect(store.lastReward == nil)
        await store.refresh()
        #expect(backend.claimTickets.count == 2 && backend.claimTickets[0] == backend.claimTickets[1])
        #expect(store.lastReward?.paid == 15_000)
        await store.refresh()
        #expect(backend.claimTickets.count == 2)
    }

    @Test("재청구는 그 판의 표가 남아 있을 때만 한다(앞선 판의 남은 청구를 받지 않는다)")
    func 재청구는_그_판의_표일_때만_한다() async {
        let backend = RecordingWalletBackend(); backend.failClaims = 1
        let store = WalletStore(backend: backend, isAccount: { true }, defaults: defaults())
        await store.beginComputerGame(game: "seotda", level: .normal)
        let first = store.computerTicket
        await store.finishComputerGame(won: true)
        await store.beginComputerGame(game: "seotda", level: .normal)
        let second = store.computerTicket
        #expect(first != nil && second != nil && first != second)
        #expect(await store.retryPendingReward(ticket: second!) == nil)
        #expect(backend.claimTickets == [first!])
        #expect(await store.retryPendingReward(ticket: first!)?.paid == 15_000)
    }

    @Test("앞 판의 남은 청구는 곧바로 연 다음 판의 청구에 덮이지 않고 그 표로 다시 청구한다")
    func 앞_판의_남은_청구는_다음_판에_덮이지_않는다() async {
        let backend = RecordingWalletBackend(); backend.failClaims = 1
        let store = WalletStore(backend: backend, isAccount: { true }, defaults: defaults())
        await store.beginComputerGame(game: "snakes", computers: 1)
        let first = store.computerTicket!
        await store.finishComputerGame(won: true)
        await store.beginComputerGame(game: "snakes", computers: 1)
        let second = store.computerTicket!
        #expect(await store.finishComputerGame(won: true)?.paid == 15_000)
        store.forgetLastReward()
        #expect(await store.retryPendingReward(ticket: first, publish: false)?.paid == 15_000)
        #expect(backend.claimTickets == [first, second, first] && store.lastReward == nil)
        #expect(await store.retryPendingReward(ticket: first) == nil)
    }

    @Test func 지면_청구하지_않고_새_판은_지난_보상을_지운다() async {
        let backend = RecordingWalletBackend()
        let store = WalletStore(backend: backend, isAccount: { true }, defaults: defaults())
        await store.beginComputerGame(game: "omok", level: .easy)
        await store.finishComputerGame(won: true)
        #expect(store.lastReward != nil)
        await store.beginComputerGame(game: "omok", level: .easy)
        #expect(store.lastReward == nil)
        await store.finishComputerGame(won: false)
        #expect(backend.claimTickets.count == 1)
    }


    @Test func 결과_보고가_실패하면_다시_보내고_끝내_못_보내면_다음_갱신에_보낸다() async {
        let store1Defaults = defaults()
        let flaky = RecordingWalletBackend(); flaky.failReports = 2; flaky.moneySequence = [Self.settled]
        let id = UUID()
        await WalletStore(backend: flaky, isAccount: { true }, defaults: store1Defaults, pollInterval: .milliseconds(1))
            .track(match: id, outcome: .win(seat: 1), serverEnded: false)
        #expect(flaky.reports == [.init(match: id, finished: true, winner: 1)])

        let down = RecordingWalletBackend(); down.failReports = 100; down.moneySequence = [Self.settled]
        let shared = defaults(), other = UUID()
        await WalletStore(backend: down, isAccount: { true }, defaults: shared, pollInterval: .milliseconds(1))
            .track(match: other, outcome: .draw, serverEnded: false)
        #expect(down.reports.isEmpty)
        let back = RecordingWalletBackend()
        let relaunched = WalletStore(backend: back, isAccount: { true }, defaults: shared, pollInterval: .milliseconds(1))
        await relaunched.refresh()
        #expect(back.reports == [.init(match: other, finished: true, winner: nil)])
        await relaunched.refresh()
        #expect(back.reports.count == 1, "보낸 보고를 다시 보냈다")
    }

    @Test func 첫_돈_읽기가_실패해도_다시_읽어_판돈_줄을_보인다() async {
        let backend = RecordingWalletBackend(); backend.failMoney = 1; backend.moneySequence = [Self.settled]
        let store = WalletStore(backend: backend, isAccount: { true }, pollInterval: .milliseconds(1))
        let id = UUID()
        await store.track(match: id, outcome: .win(seat: 0), serverEnded: true)
        #expect(store.money(for: id) == Self.settled)
    }

    @Test func 참가_인자는_확인_카드에서_본_판돈을_싣는다() throws {
        let params = try SupabaseService.JoinRoomParameters(code: "123456", name: "손님", game: "omok", player: nil, stake: 100_000)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(params)) as? [String: Any]
        #expect(json?["p_stakes"] as? Bool == true)
        #expect(json?["p_stake"] as? Int == 100_000)
        let free = try SupabaseService.JoinRoomParameters(code: "123456", name: "손님", game: "omok", player: nil, stake: nil)
        let freeJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(free)) as? [String: Any]
        #expect(freeJSON?["p_stake"] is NSNull, "판돈 없는 방도 p_stake를 null로 보내야 함수 모양이 맞는다")
    }
}

@MainActor
@Suite("뱀주사위 지갑")
struct SnakesWalletTests {
    @Test("뱀주사위 표는 컴퓨터 수를 단계 자리에 보낸다")
    func 뱀주사위_표는_컴퓨터_수를_단계_자리에_보낸다() async {
        let backend = RecordingWalletBackend()
        let wallet = WalletStore(backend: backend, isAccount: { true }, defaults: UserDefaults(suiteName: "snakes.wallet.\(UUID().uuidString)")!)
        await wallet.beginComputerGame(game: Snakes.id, computers: 2)
        await wallet.beginComputerGame(game: Seotda.id, level: .hard)
        #expect(backend.startCalls == ["snakes/2", "seotda/hard"])
    }

    @Test("뱀주사위 보상 줄은 컴퓨터 수로 읽고 다른 게임의 줄은 그대로다")
    func 뱀주사위_보상_줄은_컴퓨터_수로_읽는다() {
        func entry(_ game: String, _ level: String) -> WalletEntry {
            WalletEntry(id: 1, amount: 10_000, balanceAfter: 310_000, kind: .bot, game: game, opponent: nil, level: level, createdAt: Date())
        }
        #expect(WalletEntryRow.title(for: entry("snakes", "2")) == "뱀주사위 컴퓨터 2명 승리")
        #expect(WalletEntryRow.title(for: entry("seotda", "hard")) == "섯다 컴퓨터(어려움) 승리")
    }
}
