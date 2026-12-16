import Foundation
import Observation
import Supabase

/// 서버 `missions_today()`의 응답: 오늘(한국 시간) 받은 미션 id와 그 날짜.
struct MissionsToday: Decodable, Equatable, Sendable {
    var done: [String]
    var day: String
}

/// 서버 `claim_mission()`의 응답. 이미 받은 미션이면 `paid`가 0이다.
struct MissionClaim: Decodable, Equatable, Sendable {
    let paid: Int
    let balance: Int
    let done: [String]
}

/// `claim_mission()`이 내는 오류. `tooEarly`만 나중에 다시 부르고 나머지는 청구를 버린다.
enum MissionError: Error, Equatable, Sendable {
    case accountRequired, invalidMission, invalidEvidence, tooEarly

    init?(message: String) {
        switch message {
        case "account required": self = .accountRequired
        case "invalid mission": self = .invalidMission
        case "invalid evidence": self = .invalidEvidence
        case "too early": self = .tooEarly
        default: return nil
        }
    }
}

@MainActor
protocol MissionBackend: AnyObject {
    func missionsToday() async throws -> MissionsToday
    /// 근거는 표나 판 가운데 정확히 하나다.
    func claimMission(_ id: String, ticket: UUID?, match: UUID?) async throws -> MissionClaim
}

/// 오늘의 미션: 목록, 오늘 받은 것, 방금 받은 것, 청구 대기. 게임 세션은 이룬 미션 id를 `achieve`로 알리고,
/// 저장소가 근거(컴퓨터 표나 온라인 판)와 함께 서버에 청구한다. 로그인하지 않았으면 목록만 보이고 받을 수 없다.
@MainActor
@Observable
final class MissionStore {
    /// 미션 24개(게임은 허브 순서, 단계는 쉬움·보통·어려움).
    let missions = Mission.all
    /// 방금 받은 보상(받은 순서). 화면이 "미션 달성 +금액"을 띄우고 `dismissRecent`·`clearRecent`로 치운다.
    private(set) var recent: [MissionAward] = []
    /// 받은 목록의 날짜(`2026-11-10` 꼴, 한국 시간). 아직 읽지 못했으면 nil이다.
    private(set) var day: String?
    /// 마지막으로 서버와 맞춘 받은 목록과, 맞춘 때의 이 기기 날짜(한국 시간).
    private var claimed: Set<String> = []
    private var syncedOn: String?
    /// 청구를 기다리는 미션 수(이른 청구·통신 실패로 남은 것 포함).
    private(set) var pendingCount = 0
    /// 보상을 받아 잔액이 바뀌었다. `AppContainer`가 지갑에 잇는다.
    @ObservationIgnored var onBalance: (@MainActor (Int) -> Void)?

    @ObservationIgnored private let backend: any MissionBackend
    @ObservationIgnored private let isAccount: () -> Bool
    /// 지금 로그인한 계정(uid). 청구 대기를 계정마다 나눈다.
    @ObservationIgnored private let owner: () -> String?
    /// 받은 목록·달성 표시를 맞춘 계정. 바뀌면 비운다.
    @ObservationIgnored private var syncedOwner: String?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let retryWait: (GameID) -> Duration
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var wantsRun = false
    @ObservationIgnored private var includeEarly = false
    /// 이른 청구로 거절돼 최소 시간을 기다리는 청구.
    @ObservationIgnored private var early: Set<Key> = []
    @ObservationIgnored private var earlyTries: [Key: Int] = [:]
    @ObservationIgnored private var timers: [Key: Task<Void, Never>] = [:]
    /// 이번 실행에서 이미 끝을 본(받았거나 버린) 청구. 같은 판이 같은 미션을 또 알려도 다시 청구하지 않는다.
    @ObservationIgnored private var settled: Set<Key> = []

    private struct Key: Hashable { let mission: String; let evidence: MissionEvidence }
    /// 청구를 기다리는 미션 하나. `day`는 이룬 날(한국 시간)이고 하루가 지나면 버린다. `owner`는 이룬 계정이고,
    /// 그 계정으로 로그인해 있을 때만 청구한다.
    private struct Pending: Codable, Equatable {
        let mission: String
        let evidence: MissionEvidence
        let day: String
        var owner: String?
        var key: Key { Key(mission: mission, evidence: evidence) }
    }
    private static let pendingKey = "missions.pending"
    /// 이른 청구를 최소 시간 뒤에 다시 부르는 횟수. 넘으면 다음 새로 읽기에 맡긴다.
    private static let earlyRetries = 3

    /// 서버의 최소 진행 시간(`mission_min_seconds`)보다 1초 길게 기다린다. 근거가 시작한 때는 모르므로 거절된 때부터 잰다.
    nonisolated static func minimumWait(_ game: GameID) -> Duration {
        switch game {
        case .yacht, .matgo, .seotda: .seconds(61)
        case .omok: .seconds(21)
        case .cuppong, .alkkagi, .archery, .snakes: .seconds(31)
        // 사과 게임은 미션이 없어 청구하지 않는다.
        case .apple: .seconds(31)
        }
    }

    init(backend: any MissionBackend, isAccount: @escaping () -> Bool, owner: @escaping () -> String? = { nil },
         defaults: UserDefaults = .standard,
         now: @escaping @MainActor () -> Date = { Date() }, retryWait: @escaping (GameID) -> Duration = MissionStore.minimumWait) {
        self.backend = backend
        self.isAccount = isAccount
        self.owner = owner
        self.defaults = defaults
        self.now = now
        self.retryWait = retryWait
        syncedOwner = owner()
        pendingCount = mine().count
    }

    // MARK: 읽기

    /// 미션을 받을 수 있는가(로그인한 계정인가). 거짓이면 목록만 보인다.
    var isAvailable: Bool { isAccount() }

    /// 오늘 받은 미션 id. 이 기기의 날짜(한국 시간)가 바뀌면 다시 읽기 전에도 비어 보인다.
    var done: Set<String> { syncedOn == today ? claimed : [] }
    var doneCount: Int { done.count }
    var totalCount: Int { missions.count }
    func isDone(_ id: String) -> Bool { done.contains(id) }

    /// 그 게임의 미션 셋(쉬움·보통·어려움 순서).
    func missions(for game: GameID) -> [Mission] { missions.filter { $0.game == game } }

    /// 한국 시간 날짜(`2026-11-10` 꼴). 서버 `kst_today()`와 같은 날을 가리킨다.
    static func day(of date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul") ?? TimeZone(secondsFromGMT: 9 * 3600)!
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private var today: String { Self.day(of: now()) }

    // MARK: 새로 읽기

    /// 오늘 받은 미션을 읽고 남은 청구(이른 청구 포함)를 다시 한다. 로그인하지 않았으면 받은 목록을 비운다.
    func refresh() async {
        noteOwner()
        guard isAccount() else {
            claimed = []; syncedOn = nil; day = nil
            return
        }
        if let fresh = try? await backend.missionsToday() {
            claimed = Set(fresh.done); syncedOn = today; day = fresh.day
        }
        await run(includingEarly: true).value
    }

    // MARK: 이룸

    /// 게임 세션이 이룬 미션을 알린다. 오늘 받은 것, 청구를 기다리는 것, 같은 근거로 이미 끝을 본 것은 거르고,
    /// 나머지를 청구 대기에 남긴 뒤 바로 청구한다.
    func achieve(_ ids: Set<String>, evidence: MissionEvidence) {
        guard isAccount(), !ids.isEmpty else { return }
        noteOwner()
        let day = today, me = owner()
        var list = pending().filter { $0.day == day }
        let received = done
        var added = false
        // 목록 순서대로 넣어 쉬움부터 청구한다.
        for mission in missions where ids.contains(mission.id) {
            let item = Pending(mission: mission.id, evidence: evidence, day: day, owner: me)
            guard !received.contains(mission.id), !settled.contains(item.key),
                  !list.contains(where: { $0.mission == mission.id && $0.owner == me }) else { continue }
            list.append(item)
            added = true
        }
        guard added else { return }
        save(list)
        run(includingEarly: false)
    }

    /// 화면이 달성 표시 하나를 치운다.
    func dismissRecent(_ id: String) { recent.removeAll { $0.id == id } }
    /// 화면이 달성 표시를 모두 치운다. 새 판을 열 때 `AppContainer`도 부른다.
    func clearRecent() { if !recent.isEmpty { recent = [] } }

    /// 지금 도는 청구가 끝날 때까지 기다린다(시험용). 최소 시간을 기다리는 이른 청구는 기다리지 않는다.
    func settle() async {
        while let task = worker { await task.value }
    }

    // MARK: 청구

    /// 청구는 한 줄로 선다. 도는 중에 또 부르면 끝난 뒤 한 번 더 훑는다.
    @discardableResult
    private func run(includingEarly: Bool) -> Task<Void, Never> {
        wantsRun = true
        if includingEarly { includeEarly = true }
        if let worker { return worker }
        let task = Task { [weak self] in
            while let self, self.wantsRun {
                self.wantsRun = false
                let all = self.includeEarly
                self.includeEarly = false
                await self.claimPending(includingEarly: all)
            }
            self?.worker = nil
        }
        worker = task
        return task
    }

    private func claimPending(includingEarly: Bool) async {
        let day = today
        let list = pending()
        // 하루(한국 시간)가 지난 청구는 근거가 그날의 미션이 아니므로 버린다.
        if list.contains(where: { $0.day != day }) { save(list.filter { $0.day == day }) }
        for item in list where item.day == day && item.owner == owner() {
            if early.contains(item.key), !includingEarly { continue }
            await claim(item)
        }
    }

    private func claim(_ item: Pending) async {
        guard isAccount(), item.owner == owner() else { return }
        do {
            let result = try await backend.claimMission(item.mission, ticket: item.evidence.ticket, match: item.evidence.match)
            finish(item)
            claimed = Set(result.done); syncedOn = today; day = today
            guard result.paid > 0 else { return }
            recent.removeAll { $0.id == item.mission }
            recent.append(MissionAward(id: item.mission, reward: result.paid, at: now()))
            onBalance?(result.balance)
        } catch MissionError.tooEarly {
            waitAndRetry(item)
        } catch is MissionError {
            // 쓸 수 없는 근거, 모르는 미션, 계정 아님: 다시 불러도 같으므로 버린다.
            finish(item)
        } catch {
            // 통신 실패: 남겨 두고 다음 새로 읽기에서 다시 청구한다.
        }
    }

    /// 대기에서 빼고 끝을 본 청구로 적는다.
    private func finish(_ item: Pending) {
        save(pending().filter { $0 != item })
        settled.insert(item.key)
        early.remove(item.key)
        timers.removeValue(forKey: item.key)?.cancel()
    }

    /// 서버의 최소 진행 시간이 아직이다. 그 시간 뒤에 다시 부르고, 그 전의 훑기에서는 건너뛴다.
    private func waitAndRetry(_ item: Pending) {
        let key = item.key
        early.insert(key)
        let tries = earlyTries[key, default: 0]
        guard timers[key] == nil, tries < Self.earlyRetries, let game = Mission.find(item.mission)?.game else { return }
        earlyTries[key] = tries + 1
        let wait = retryWait(game)
        timers[key] = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            self.timers[key] = nil
            self.early.remove(key)
            self.run(includingEarly: false)
        }
    }

    /// 로그인한 계정이 바뀌었으면 앞 계정의 받은 목록·달성 표시·이번 실행의 청구 기록을 비운다(대기 목록은 계정마다 남긴다).
    private func noteOwner() {
        let me = owner()
        guard me != syncedOwner else { return }
        syncedOwner = me
        claimed = []; syncedOn = nil; day = nil
        recent = []; settled = []; early = []; earlyTries = [:]
        timers.values.forEach { $0.cancel() }; timers = [:]
        pendingCount = mine().count
    }

    // MARK: 대기 목록

    /// 지금 계정의 청구 대기.
    private func mine() -> [Pending] { pending().filter { $0.owner == owner() } }

    private func pending() -> [Pending] {
        defaults.data(forKey: Self.pendingKey).flatMap { try? JSONDecoder().decode([Pending].self, from: $0) } ?? []
    }

    private func save(_ list: [Pending]) {
        pendingCount = list.filter { $0.owner == owner() }.count
        if list.isEmpty { defaults.removeObject(forKey: Self.pendingKey); return }
        defaults.set(try? JSONEncoder().encode(list), forKey: Self.pendingKey)
    }
}

extension SupabaseService: MissionBackend {
    func missionsToday() async throws -> MissionsToday {
        try await client.rpc("missions_today").execute().value
    }

    func claimMission(_ id: String, ticket: UUID?, match: UUID?) async throws -> MissionClaim {
        do {
            return try await client.rpc("claim_mission", params: ClaimMissionParameters(mission: id, ticket: ticket, match: match))
                .execute().value
        } catch let error as PostgrestError {
            throw MissionError(message: error.message) ?? error
        }
    }

    /// 근거가 아닌 쪽은 키를 빼서 서버 함수의 기본값(null)을 쓴다.
    private struct ClaimMissionParameters: Encodable, Sendable {
        let mission: String
        let ticket: UUID?
        let match: UUID?
        enum CodingKeys: String, CodingKey { case mission = "p_mission", ticket = "p_ticket", match = "p_match" }
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(mission, forKey: .mission)
            try container.encodeIfPresent(ticket, forKey: .ticket)
            try container.encodeIfPresent(match, forKey: .match)
        }
    }
}

/// UI 시험의 고정 미션 서버. `-fake…` 인자가 하나라도 있으면 쓰이고, 근거를 따지지 않고 받지 않은 미션을 보상대로 준다.
/// `-fakeMissions`면 다섯 개(요트 쉬움, 오목 쉬움·보통, 맞고 쉬움, 뱀주사위 쉬움)를 이미 받은 것으로 시작하고,
/// `-fakeMissionAward <id>`의 미션은 받지 않은 것으로 둔다. 고정 지갑이 있으면 받은 돈을 그 지갑에 더한다.
@MainActor
final class FixtureMissionBackend: MissionBackend {
    static let presetDone = ["yacht.easy", "omok.easy", "omok.medium", "matgo.easy", "snakes.easy"]

    private var done: [String]
    private var balance: Int
    private weak var wallet: FixtureWalletBackend?

    static func wanted(_ arguments: [String]) -> Bool { arguments.contains { $0.hasPrefix("-fake") } }
    /// 로그인하지 않은 상태의 고정 장면: 목록은 보이되 받을 수 없다.
    static func signedOut(_ arguments: [String]) -> Bool { arguments.contains("-fakeMissionsSignedOut") }
    /// `-fakeMissionAward <id>`의 미션 id.
    static func award(_ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "-fakeMissionAward"), arguments.indices.contains(index + 1),
              Mission.find(arguments[index + 1]) != nil else { return nil }
        return arguments[index + 1]
    }

    init(arguments: [String], wallet: FixtureWalletBackend? = nil) {
        let award = Self.award(arguments)
        done = arguments.contains("-fakeMissions") ? Self.presetDone.filter { $0 != award } : []
        balance = arguments.firstIndex(of: "-fakeWalletBalance")
            .flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil } ?? 320_000
        self.wallet = wallet
    }

    func missionsToday() async throws -> MissionsToday {
        MissionsToday(done: done, day: MissionStore.day(of: Date()))
    }

    func claimMission(_ id: String, ticket: UUID?, match: UUID?) async throws -> MissionClaim {
        guard let mission = Mission.find(id) else { throw MissionError.invalidMission }
        guard (ticket == nil) != (match == nil) else { throw MissionError.invalidEvidence }
        let paid = done.contains(id) ? 0 : mission.reward
        if paid > 0 { done.append(id) }
        if let wallet { balance = wallet.credit(paid, game: mission.game.rawValue, level: mission.tier.rawValue) } else { balance += paid }
        return MissionClaim(paid: paid, balance: balance, done: done)
    }
}
