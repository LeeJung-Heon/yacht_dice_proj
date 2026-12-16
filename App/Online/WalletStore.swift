import Foundation
import Observation
import Supabase
import YachtBot

@MainActor
protocol WalletBackend: AnyObject {
    func walletStatus() async throws -> WalletStatus
    func claimAttendance() async throws -> WalletStatus
    func walletEntries(before: Int?, limit: Int) async throws -> [WalletEntry]
    func peekRoom(code: String) async throws -> RoomPeek
    func startBotGame(game: String, level: String) async throws -> UUID
    func claimBotReward(ticket: UUID) async throws -> BotReward
    func reportMatchResult(match: UUID, finished: Bool, winner: Int?) async throws
    func matchMoney(match: UUID) async throws -> MatchMoney?
}

/// 로그인한 계정의 지갑. 계정이 아니면 `status`가 nil이라 지갑 UI가 보이지 않는다.
@MainActor
@Observable
final class WalletStore {
    private(set) var status: WalletStatus?
    /// 판돈 판의 내 좌석 기준 돈. 결과 카드가 읽는다.
    private(set) var money: [UUID: MatchMoney] = [:]
    /// 마지막으로 받은 컴퓨터 보상. 새 컴퓨터 판을 시작하면 지운다.
    private(set) var lastReward: BotReward?
    @ObservationIgnored private let backend: WalletBackend
    @ObservationIgnored private let isAccount: () -> Bool
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored private let pollInterval: Duration

    init(backend: WalletBackend, isAccount: @escaping () -> Bool, defaults: UserDefaults = .standard,
         pollInterval: Duration = .seconds(2)) {
        self.backend = backend
        self.isAccount = isAccount
        self.defaults = defaults
        self.pollInterval = pollInterval
    }

    func refresh() async {
        guard isAccount() else { status = nil; return }
        if let fresh = try? await backend.walletStatus() { status = fresh }
        await claimPendingReward()
        await sendPendingReports()
    }

    func claimAttendance() async {
        guard isAccount() else { return }
        if let fresh = try? await backend.claimAttendance() { status = fresh }
    }

    func entries(before: Int? = nil, limit: Int = 50) async -> [WalletEntry] {
        guard isAccount() else { return [] }
        return (try? await backend.walletEntries(before: before, limit: limit)) ?? []
    }

    func peekRoom(code: String) async throws -> RoomPeek {
        try await backend.peekRoom(code: code)
    }

    func money(for match: UUID) -> MatchMoney? { money[match] }

    // MARK: - 컴퓨터 보상

    private struct BotTicket: Codable { let game: String; let level: String; let ticket: UUID }
    private static let ticketKey = "wallet.botTicket", claimKey = "wallet.botClaim"

    /// 새 컴퓨터 판을 시작할 때 서버에서 표를 받아 둔다. 이어하기는 부르지 않아 처음 받은 표를 그대로 쓴다.
    /// 보상이 없는 컴퓨터 판(대기실)을 열 때 앞선 판의 보상을 결과에 남기지 않는다.
    func forgetLastReward() { lastReward = nil }

    func beginComputerGame(game: String, level: BotDifficulty) async {
        await beginComputerGame(game: game, levelValue: level.rawValue)
    }

    /// 뱀주사위는 단계가 없어 표의 단계 자리에 컴퓨터 수(1–3)를 적는다(서버가 컴퓨터 수 × 5,000원을 준다).
    func beginComputerGame(game: String, computers: Int) async {
        await beginComputerGame(game: game, levelValue: "\(computers)")
    }

    private func beginComputerGame(game: String, levelValue: String) async {
        lastReward = nil
        defaults.removeObject(forKey: Self.ticketKey)
        guard isAccount(), let ticket = try? await backend.startBotGame(game: game, level: levelValue) else { return }
        store(BotTicket(game: game, level: levelValue, ticket: ticket), at: Self.ticketKey)
    }

    /// 컴퓨터 판이 끝나면 부른다. 이기면 표로 청구하고, 지거나 비기면 표를 버린다. 이번 청구로 받은 보상을 돌려준다.
    /// 이긴 표는 청구를 기다리는 목록에 더하므로, 앞 판의 남은 청구(이른 청구·통신 실패)를 덮지 않는다.
    @discardableResult
    func finishComputerGame(won: Bool) async -> BotReward? {
        guard let ticket: BotTicket = load(Self.ticketKey) else { return nil }
        defaults.removeObject(forKey: Self.ticketKey)
        guard won else { return nil }
        savePending(pending().filter { $0.ticket != ticket.ticket } + [ticket])
        return await claim(ticket.ticket, publish: true)
    }

    /// 지금 컴퓨터 판의 표(청구 전). 판이 끝날 때 어느 표로 청구했는지 기억해 두는 데 쓴다.
    var computerTicket: UUID? { load(Self.ticketKey)?.ticket }

    /// 지금 컴퓨터 판의 표가 그 게임의 것이면 그 표. 미션 청구의 근거로 쓰며, `finishComputerGame`이 표를 지우기 전에 읽어야 한다.
    func computerTicket(game: String) -> UUID? {
        guard let ticket: BotTicket = load(Self.ticketKey), ticket.game == game else { return nil }
        return ticket.ticket
    }

    /// 미션 보상처럼 지갑 밖의 청구가 돌려준 새 잔액(쓸 수 있는 돈)을 반영한다. 지갑을 아직 읽지 못했으면 다음 갱신에 맡긴다.
    func noteBalance(_ balance: Int) {
        guard let current = status else { return }
        status = WalletStatus(balance: balance, held: current.held, attendanceToday: current.attendanceToday,
                              botToday: current.botToday, botCap: current.botCap)
    }

    /// 남은 청구가 `ticket`이면 지금 다시 한다(빨리 이겨 서버가 이른 청구로 거절한 표). 이번 청구로 받은 보상을 돌려준다.
    /// 다른 표(표를 받지 못한 이번 판 대신 남은 앞선 판의 청구)는 건드리지 않는다.
    /// `publish`가 거짓이면(판을 닫은 뒤의 재청구) 받아도 `lastReward`를 바꾸지 않아 다른 판의 결과 카드에 끼지 않는다.
    func retryPendingReward(ticket: UUID, publish: Bool = true) async -> BotReward? {
        guard pending().contains(where: { $0.ticket == ticket }) else { return nil }
        return await claim(ticket, publish: publish)
    }

    /// 남은 청구를 모두 한다(갱신할 때). 마지막으로 받은 보상을 돌려준다.
    @discardableResult
    private func claimPendingReward() async -> BotReward? {
        var last: BotReward?
        for ticket in pending() { if let reward = await claim(ticket.ticket, publish: true) { last = reward } }
        return last
    }

    /// 표 하나를 청구한다. 네트워크로 실패하면 표를 남겨 다음 갱신에 다시 청구하고, 쓸 수 없는 표는 그 표만 버린다.
    private func claim(_ ticket: UUID, publish: Bool) async -> BotReward? {
        guard isAccount() else { return nil }
        do {
            let reward = try await backend.claimBotReward(ticket: ticket)
            savePending(pending().filter { $0.ticket != ticket })
            if publish { lastReward = reward }
            if let current = status {
                status = WalletStatus(balance: reward.balance, held: current.held, attendanceToday: current.attendanceToday,
                                      botToday: reward.today, botCap: reward.cap)
            }
            return reward
        } catch WalletError.invalidTicket {
            savePending(pending().filter { $0.ticket != ticket })
            return nil
        } catch { return nil }
    }

    /// 청구를 기다리는 표들. 예전 앱은 표 한 장만 저장했으므로 그것도 읽는다. 표는 하루 뒤 무효라 최근 8장만 둔다.
    private func pending() -> [BotTicket] {
        guard let data = defaults.data(forKey: Self.claimKey) else { return [] }
        if let list = try? JSONDecoder().decode([BotTicket].self, from: data) { return list }
        return (try? JSONDecoder().decode(BotTicket.self, from: data)).map { [$0] } ?? []
    }

    private func savePending(_ list: [BotTicket]) {
        if list.isEmpty { defaults.removeObject(forKey: Self.claimKey); return }
        defaults.set(try? JSONEncoder().encode(Array(list.suffix(8))), forKey: Self.claimKey)
    }

    private func store(_ ticket: BotTicket, at key: String) {
        defaults.set(try? JSONEncoder().encode(ticket), forKey: key)
    }

    private func load(_ key: String) -> BotTicket? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(BotTicket.self, from: $0) }
    }

    /// 끝난 온라인 판의 결과를 보고하고 정산될 때까지 돈을 읽는다. 서버가 끝낸 판은 보고하지 않는다.
    /// 처음 30초는 짧게, 그 뒤에는 결과 확인 대기(10분)가 지날 때까지 길게 다시 읽는다.
    func track(match: UUID, outcome: LocalOutcome, serverEnded: Bool) async {
        guard isAccount() else { return }
        if !serverEnded {
            let winner: Int? = if case .win(let seat) = outcome { seat } else { nil }
            await report(PendingReport(match: match, finished: outcome != .unfinished, winner: winner, at: Date()))
        }
        for attempt in 0..<81 {
            if attempt > 0 { try? await Task.sleep(for: attempt < 15 ? pollInterval : pollInterval * 5) }
            if Task.isCancelled { return }
            let fresh: MatchMoney?
            do { fresh = try await backend.matchMoney(match: match) } catch { continue }
            // 판돈 없는 판이다.
            guard let fresh else { return }
            money[match] = fresh
            if fresh.state != .pending { await refresh(); return }
        }
    }

    // MARK: - 결과 보고

    /// 보내지 못한 결과 보고. 반박이 늦으면 고친 앱이 쓴 결과대로 10분 뒤 정산되므로 다음 실행에도 보낸다.
    private struct PendingReport: Codable { let match: UUID; let finished: Bool; let winner: Int?; let at: Date }
    private static let reportsKey = "wallet.pendingReports"

    /// 먼저 남겨 두고 몇 번 다시 보낸다. 서버는 같은 좌석의 보고를 덮어쓰므로 여러 번 보내도 된다.
    private func report(_ pending: PendingReport) async {
        var all = pendingReports(); all[pending.match.uuidString] = pending; savePendingReports(all)
        for attempt in 0..<5 {
            if attempt > 0 { try? await Task.sleep(for: pollInterval * (1 << attempt)) }
            if (try? await backend.reportMatchResult(match: pending.match, finished: pending.finished, winner: pending.winner)) != nil {
                var left = pendingReports(); left[pending.match.uuidString] = nil; savePendingReports(left)
                return
            }
        }
    }

    /// 남은 보고를 다시 보낸다. 정산 대기(10분)가 지난 보고는 의미가 없어 버린다.
    private func sendPendingReports() async {
        var all = pendingReports()
        for (key, pending) in all {
            if Date().timeIntervalSince(pending.at) > 15 * 60 { all[key] = nil; continue }
            if (try? await backend.reportMatchResult(match: pending.match, finished: pending.finished, winner: pending.winner)) != nil {
                all[key] = nil
            }
        }
        savePendingReports(all)
    }

    private func pendingReports() -> [String: PendingReport] {
        defaults.data(forKey: Self.reportsKey).flatMap { try? JSONDecoder().decode([String: PendingReport].self, from: $0) } ?? [:]
    }

    private func savePendingReports(_ reports: [String: PendingReport]) {
        defaults.set(try? JSONEncoder().encode(reports), forKey: Self.reportsKey)
    }
}

extension SupabaseService: WalletBackend {
    func walletStatus() async throws -> WalletStatus {
        try await client.rpc("wallet_status").execute().value
    }

    func claimAttendance() async throws -> WalletStatus {
        try await client.rpc("claim_attendance").execute().value
    }

    func walletEntries(before: Int?, limit: Int) async throws -> [WalletEntry] {
        var query = client.from("wallet_entries").select()
        if let before { query = query.lt("id", value: before) }
        return try await query.order("id", ascending: false).limit(limit).execute().value
    }

    func peekRoom(code: String) async throws -> RoomPeek {
        do { return try await client.rpc("peek_room", params: ["p_code": code]).execute().value }
        catch { throw Self.mappedError(error) }
    }

    func startBotGame(game: String, level: String) async throws -> UUID {
        try await client.rpc("start_bot_game", params: ["p_game": game, "p_level": level]).execute().value
    }

    func claimBotReward(ticket: UUID) async throws -> BotReward {
        do { return try await client.rpc("claim_bot_reward", params: ["p_ticket": ticket.uuidString]).execute().value }
        catch let error as PostgrestError where error.message == "invalid ticket" { throw WalletError.invalidTicket }
    }

    func reportMatchResult(match: UUID, finished: Bool, winner: Int?) async throws {
        try await client.rpc("report_match_result", params: ReportParameters(match: match, finished: finished, winner: winner)).execute()
    }

    func matchMoney(match: UUID) async throws -> MatchMoney? {
        try await client.rpc("match_money", params: ["p_match": match.uuidString]).execute().value
    }

    /// 승자가 없을 때도 `p_winner`를 null로 보내야 함수 모양이 맞는다.
    private struct ReportParameters: Encodable, Sendable {
        let match: UUID
        let finished: Bool
        let winner: Int?
        enum CodingKeys: String, CodingKey { case match = "p_match", finished = "p_finished", winner = "p_winner" }
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(match, forKey: .match)
            try container.encode(finished, forKey: .finished)
            try container.encode(winner, forKey: .winner)
        }
    }
}

/// UI 시험의 고정 지갑. `-fakeWallet`은 잔액 32만 원·출석 전, `-fakeWalletClaimed`는 출석 후,
/// `-fakeWalletCap`은 오늘 컴퓨터 보상이 다 찬 지갑, `-fakeMatchMoney <win|loss|pending|refunded|late>`는 판돈 판 결과를 준다
/// (`late`는 첫 조회만 정산 대기이고 그다음부터 `win`이다).
/// `-fakeWalletBalance <원>`은 잔액을 바꾼다(맞고·섯다는 앉는 기준이 한 판 최대 금액이라 32만 원으로는 고를 판돈이 적다).
@MainActor
final class FixtureWalletBackend: WalletBackend {
    private var status: WalletStatus
    private let money: String?
    private var moneyReads = 0
    private var tickets: [UUID: String] = [:]
    /// 이번 실행에서 받은 미션 보상 내역(고정 내역 열한 줄 뒤에 붙는다).
    private var credited: [WalletEntry] = []

    static func wanted(_ arguments: [String]) -> Bool {
        arguments.contains { $0.hasPrefix("-fakeWallet") || $0 == "-fakeMatchMoney" }
    }

    init(arguments: [String]) {
        let balance = arguments.firstIndex(of: "-fakeWalletBalance")
            .flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil } ?? 320_000
        status = WalletStatus(balance: balance, held: 0, attendanceToday: arguments.contains("-fakeWalletClaimed"),
                              botToday: arguments.contains("-fakeWalletCap") ? 500_000 : 120_000, botCap: 500_000)
        money = arguments.firstIndex(of: "-fakeMatchMoney").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    func walletStatus() async throws -> WalletStatus { status }

    func claimAttendance() async throws -> WalletStatus {
        if !status.attendanceToday { status = updated(balance: status.balance + 100_000, attendance: true) }
        return status
    }

    func walletEntries(before: Int?, limit: Int) async throws -> [WalletEntry] {
        let day: TimeInterval = 86_400, now = Date()
        let all = [
            WalletEntry(id: 1, amount: 1_000_000, balanceAfter: 1_000_000, kind: .start, game: nil, opponent: nil, level: nil, createdAt: now - 2 * day),
            WalletEntry(id: 2, amount: -500_000, balanceAfter: 500_000, kind: .loss, game: "omok", opponent: "상대#0007", level: nil, createdAt: now - day),
            WalletEntry(id: 3, amount: -500_000, balanceAfter: 0, kind: .loss, game: "alkkagi", opponent: "상대#0007", level: nil, createdAt: now - day),
            WalletEntry(id: 4, amount: 100_000, balanceAfter: 100_000, kind: .attendance, game: nil, opponent: nil, level: nil, createdAt: now - 3_600),
            WalletEntry(id: 5, amount: 40_000, balanceAfter: 140_000, kind: .bot, game: "omok", opponent: nil, level: "hard", createdAt: now - 3_000),
            WalletEntry(id: 6, amount: 40_000, balanceAfter: 180_000, kind: .bot, game: "omok", opponent: nil, level: "hard", createdAt: now - 2_400),
            WalletEntry(id: 7, amount: 40_000, balanceAfter: 220_000, kind: .bot, game: "omok", opponent: nil, level: "hard", createdAt: now - 1_800),
            WalletEntry(id: 8, amount: 100_000, balanceAfter: 320_000, kind: .win, game: "yacht", opponent: "주사위#0042", level: nil, createdAt: now - 600),
            WalletEntry(id: 9, amount: 30_000, balanceAfter: 350_000, kind: .win, game: "yacht", opponent: "3명과의 판", level: nil, createdAt: now - 400),
            WalletEntry(id: 10, amount: -10_000, balanceAfter: 340_000, kind: .loss, game: "yacht", opponent: "3명과의 판", level: nil, createdAt: now - 300),
            WalletEntry(id: 11, amount: -20_000, balanceAfter: 320_000, kind: .loss, game: "yacht", opponent: "2명과의 판", level: nil, createdAt: now - 200),
        ]
        return Array((all + credited).reversed().filter { before == nil || $0.id < before! }.prefix(limit))
    }

    /// "111111"은 판돈 없는 방, "222222"는 잔액보다 큰 50만 원 방, 나머지는 10만 원 요트 방이다.
    func peekRoom(code: String) async throws -> RoomPeek {
        switch code {
        case "111111": RoomPeek(game: "yacht", hostName: "주사위#0042", stake: nil)
        case "222222": RoomPeek(game: "yacht", hostName: "주사위#0042", stake: 500_000)
        default: RoomPeek(game: "yacht", hostName: "주사위#0042", stake: 100_000)
        }
    }

    func startBotGame(game: String, level: String) async throws -> UUID {
        let ticket = UUID(); tickets[ticket] = level; return ticket
    }

    func claimBotReward(ticket: UUID) async throws -> BotReward {
        // 지난 실행에서 남은 표는 이 고정 지갑이 모르므로 쓸 수 없는 표로 버리게 한다.
        guard let level = tickets.removeValue(forKey: ticket) else { throw WalletError.invalidTicket }
        let reward = ["easy": 5_000, "normal": 15_000, "hard": 40_000][level] ?? 15_000
        let paid = max(0, min(reward, status.botCap - status.botToday))
        status = updated(balance: status.balance + paid, botToday: status.botToday + paid)
        return BotReward(paid: paid, today: status.botToday, cap: status.botCap, balance: status.balance)
    }

    func reportMatchResult(match: UUID, finished: Bool, winner: Int?) async throws {}

    func matchMoney(match: UUID) async throws -> MatchMoney? {
        moneyReads += 1
        return switch money {
        case "late" where moneyReads == 1: MatchMoney(state: .pending, stake: 100_000, amount: 0, balanceAfter: nil)
        case "win", "late": MatchMoney(state: .settled, stake: 100_000, amount: 100_000, balanceAfter: 420_000)
        case "loss": MatchMoney(state: .settled, stake: 100_000, amount: -100_000, balanceAfter: 220_000)
        case "pending": MatchMoney(state: .pending, stake: 100_000, amount: 0, balanceAfter: nil)
        case "refunded": MatchMoney(state: .refunded, stake: 100_000, amount: 0, balanceAfter: 320_000)
        default: nil
        }
    }

    /// 고정 미션 서버가 준 보상을 잔액에 더하고 내역에 "미션 보상" 줄을 남긴 뒤 새 잔액을 돌려준다.
    func credit(_ amount: Int, game: String, level: String) -> Int {
        guard amount > 0 else { return status.balance }
        status = updated(balance: status.balance + amount)
        credited.append(WalletEntry(id: 12 + credited.count, amount: amount, balanceAfter: status.balance, kind: .mission, game: game,
                                    opponent: nil, level: level, createdAt: Date()))
        return status.balance
    }

    private func updated(balance: Int, attendance: Bool? = nil, botToday: Int? = nil) -> WalletStatus {
        WalletStatus(balance: balance, held: status.held, attendanceToday: attendance ?? status.attendanceToday,
                     botToday: botToday ?? status.botToday, botCap: status.botCap)
    }
}
