import Foundation
import Testing
import GameCore
import YachtBot
@testable import YachtDice

/// 시험용 미션 서버. 미션마다 정한 응답(오류 포함)을 차례로 돌려주고, 정하지 않았으면 받지 않은 미션을 보상대로 준다.
@MainActor
final class RecordingMissionBackend: MissionBackend {
    struct Call: Equatable { let mission: String; let ticket: UUID?; let match: UUID? }
    var today = MissionsToday(done: [], day: "2026-11-10")
    var todayCalls = 0
    var failToday = false
    var calls: [Call] = []
    /// 미션 id → 앞에서부터 쓰는 응답. 다 쓰면 기본 응답이다.
    var scripted: [String: [Result<MissionClaim, any Error>]] = [:]
    var balance = 1_000_000

    func missionsToday() async throws -> MissionsToday {
        todayCalls += 1
        if failToday { throw URLError(.notConnectedToInternet) }
        return today
    }

    func claimMission(_ id: String, ticket: UUID?, match: UUID?) async throws -> MissionClaim {
        calls.append(Call(mission: id, ticket: ticket, match: match))
        if var queue = scripted[id], !queue.isEmpty {
            let next = queue.removeFirst()
            scripted[id] = queue
            return try next.get()
        }
        guard let mission = Mission.find(id) else { throw MissionError.invalidMission }
        if today.done.contains(id) { return MissionClaim(paid: 0, balance: balance, done: today.done) }
        today.done.append(id)
        balance += mission.reward
        return MissionClaim(paid: mission.reward, balance: balance, done: today.done)
    }
}

@Suite("미션 저장소") @MainActor
struct MissionStoreTests {
    private let ticket = UUID()
    private let match = UUID()

    /// 2026-11-10 12:00 KST.
    private static let noon = Date(timeIntervalSince1970: 1_794_279_600)

    private func defaults() -> UserDefaults { UserDefaults(suiteName: "missions.test.\(UUID().uuidString)")! }

    private func store(_ backend: RecordingMissionBackend, defaults: UserDefaults? = nil, account: Bool = true,
                       now: @escaping @MainActor () -> Date = { MissionStoreTests.noon },
                       wait: Duration = .milliseconds(20)) -> MissionStore {
        MissionStore(backend: backend, isAccount: { account }, defaults: defaults ?? self.defaults(), now: now,
                     retryWait: { _ in wait })
    }

    @Test("시험의 기준 시각은 한국 시간 2026-11-10이다")
    func 기준_시각() {
        #expect(MissionStore.day(of: Self.noon) == "2026-11-10")
        #expect(MissionStore.day(of: Self.noon.addingTimeInterval(11 * 3600 + 59 * 60)) == "2026-11-10")
        #expect(MissionStore.day(of: Self.noon.addingTimeInterval(12 * 3600)) == "2026-11-11")
    }

    @Test("목록은 게임 아홉에 세 단계씩 스물일곱이고 이름은 설계 표 그대로다")
    func 목록() {
        let store = store(RecordingMissionBackend())
        #expect(store.missions.count == 27 && store.totalCount == 27 && store.doneCount == 0)
        #expect(Set(store.missions.map(\.id)).count == 27)
        #expect(store.missions.map(\.id).prefix(4) == ["yacht.easy", "yacht.medium", "yacht.hard", "omok.easy"])
        #expect(store.missions(for: .omok).map(\.title) == ["오목 이기기", "보통 컴퓨터 꺾기", "어려움 컴퓨터 꺾기"])
        #expect(store.missions(for: .snakes).map(\.tier) == [.easy, .medium, .hard])
        #expect(store.missions(for: .matgo).map(\.reward) == [5_000, 20_000, 50_000])
        #expect(Mission.find("seotda.hard")?.title == "큰 판 따기" && Mission.find("yacht.hard")?.title == "200점 넘기기")
        #expect(Mission.find("cuppong.easy")?.allowsLoss == true && Mission.find("cuppong.hard")?.allowsLoss == false)
        #expect(store.missions.map(\.reward).reduce(0, +) == 675_000)
        // 사과 게임은 허브 순서대로 맨 뒤에 있고, 쉬움·보통은 져도 되고 어려움은 이겨야 한다.
        let apple = store.missions(for: .apple)
        #expect(apple.map(\.id) == ["apple.easy", "apple.medium", "apple.hard"] && store.missions.suffix(3) == apple[...])
        #expect(apple.map(\.title) == ["한 번에 사과 4개", "60점 넘기기", "어려움 컴퓨터 꺾기"])
        #expect(apple.map(\.detail) == ["대전에서 한 번에 사과 4개 이상을 지운다", "대전에서 내 점수가 60점 이상이다", "어려움 상대에게 이긴다"])
        #expect(apple.map(\.reward) == [5_000, 20_000, 50_000] && apple.map(\.allowsLoss) == [true, true, false])
        #expect(MissionStore.minimumWait(.apple) == .seconds(31))
    }

    @Test("로그인한 계정이면 오늘 받은 미션을 읽는다")
    func 새로_읽기() async {
        let backend = RecordingMissionBackend()
        backend.today = MissionsToday(done: ["omok.easy", "yacht.easy"], day: "2026-11-10")
        let store = store(backend)
        #expect(store.isAvailable)
        await store.refresh()
        #expect(store.done == ["omok.easy", "yacht.easy"] && store.doneCount == 2 && store.day == "2026-11-10")
        #expect(store.isDone("omok.easy") && !store.isDone("omok.medium"))
    }

    @Test("로그인하지 않았으면 목록은 보이되 받을 수 없고 서버를 부르지 않는다")
    func 로그인_전() async {
        let backend = RecordingMissionBackend()
        let store = store(backend, account: false)
        await store.refresh()
        store.achieve(["omok.easy"], evidence: .ticket(ticket))
        await store.settle()
        #expect(!store.isAvailable && store.missions.count == 27 && store.done.isEmpty && store.recent.isEmpty)
        #expect(backend.todayCalls == 0 && backend.calls.isEmpty)
    }

    @Test("이룬 미션을 바로 청구해 받으면 오늘 목록과 방금 받은 것에 넣고 잔액을 알린다")
    func 받음() async {
        let backend = RecordingMissionBackend()
        let store = store(backend)
        var balances: [Int] = []
        store.onBalance = { balances.append($0) }
        store.achieve(["omok.easy", "omok.medium"], evidence: .ticket(ticket))
        await store.settle()
        #expect(backend.calls == [.init(mission: "omok.easy", ticket: ticket, match: nil),
                                  .init(mission: "omok.medium", ticket: ticket, match: nil)])
        #expect(store.done == ["omok.easy", "omok.medium"])
        #expect(store.recent.map(\.id) == ["omok.easy", "omok.medium"] && store.recent.map(\.reward) == [5_000, 20_000])
        #expect(store.recent.allSatisfy { $0.at == Self.noon })
        #expect(balances == [1_005_000, 1_025_000])
        #expect(store.pendingCount == 0)
    }

    @Test("온라인 판의 미션은 판을 근거로 청구한다")
    func 판_근거() async {
        let backend = RecordingMissionBackend()
        let store = store(backend)
        store.achieve(["matgo.easy"], evidence: .match(match))
        await store.settle()
        #expect(backend.calls == [.init(mission: "matgo.easy", ticket: nil, match: match)])
    }

    @Test("이미 받은 미션이라 0원이 오면 오늘 목록만 맞춘다")
    func 이미_받음() async {
        let backend = RecordingMissionBackend()
        backend.today.done = ["omok.easy"]
        let store = store(backend)
        var balances: [Int] = []
        store.onBalance = { balances.append($0) }
        // 아직 새로 읽지 않아 저장소는 받은 줄 모른다.
        store.achieve(["omok.easy"], evidence: .ticket(ticket))
        await store.settle()
        #expect(backend.calls.count == 1 && store.done == ["omok.easy"] && store.recent.isEmpty && balances.isEmpty)
        #expect(store.pendingCount == 0)
    }

    @Test("오늘 받은 미션과 청구를 기다리는 미션은 다시 청구하지 않는다")
    func 거르기() async {
        let backend = RecordingMissionBackend()
        backend.today.done = ["omok.easy"]
        let store = store(backend)
        await store.refresh()
        store.achieve(["omok.easy"], evidence: .ticket(ticket))
        // 같은 판에서 같은 미션을 잇달아 이뤄도(섯다는 손마다) 한 번만 청구한다.
        store.achieve(["seotda.easy"], evidence: .match(match))
        store.achieve(["seotda.easy"], evidence: .match(match))
        await store.settle()
        store.achieve(["seotda.easy"], evidence: .match(match))
        await store.settle()
        #expect(backend.calls == [.init(mission: "seotda.easy", ticket: nil, match: match)])
        #expect(store.recent.map(\.id) == ["seotda.easy"])
    }

    @Test("모르는 미션 id는 청구하지 않는다")
    func 모르는_미션() async {
        let backend = RecordingMissionBackend()
        let store = store(backend)
        store.achieve(["chess.easy", ""], evidence: .ticket(ticket))
        await store.settle()
        #expect(backend.calls.isEmpty && store.pendingCount == 0)
    }

    @Test("이른 청구는 남겨 두었다가 최소 시간 뒤에 다시 부른다")
    func 이른_청구() async {
        let backend = RecordingMissionBackend()
        backend.scripted["seotda.easy"] = [.failure(MissionError.tooEarly)]
        let store = store(backend, wait: .milliseconds(30))
        store.achieve(["seotda.easy"], evidence: .match(match))
        await store.settle()
        #expect(backend.calls.count == 1 && store.pendingCount == 1 && store.done.isEmpty && store.recent.isEmpty)
        for _ in 0..<200 where store.recent.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(backend.calls.count == 2 && store.pendingCount == 0)
        #expect(store.done == ["seotda.easy"] && store.recent.map(\.reward) == [5_000])
    }

    @Test("이른 청구는 다음 새로 읽기에서도 다시 부른다")
    func 이른_청구_새로_읽기() async {
        let backend = RecordingMissionBackend()
        backend.scripted["yacht.easy"] = [.failure(MissionError.tooEarly)]
        let store = store(backend, wait: .seconds(600))
        store.achieve(["yacht.easy"], evidence: .ticket(ticket))
        await store.settle()
        #expect(store.pendingCount == 1)
        // 기다리는 동안 같은 미션을 또 이뤄도 다시 넣지 않는다.
        store.achieve(["yacht.easy"], evidence: .ticket(ticket))
        await store.settle()
        #expect(backend.calls.count == 1)
        await store.refresh()
        #expect(backend.calls.count == 2 && store.pendingCount == 0 && store.done == ["yacht.easy"])
        #expect(store.recent.map(\.id) == ["yacht.easy"])
    }

    @Test("쓸 수 없는 근거·모르는 미션·계정 아님은 버리고 다시 부르지 않는다", arguments: [MissionError.invalidEvidence, .invalidMission, .accountRequired])
    func 버림(error: MissionError) async {
        let backend = RecordingMissionBackend()
        backend.scripted["omok.hard"] = [.failure(error)]
        let store = store(backend)
        store.achieve(["omok.hard"], evidence: .ticket(ticket))
        await store.settle()
        #expect(backend.calls.count == 1 && store.pendingCount == 0 && store.done.isEmpty && store.recent.isEmpty)
        await store.refresh()
        #expect(backend.calls.count == 1)
        // 같은 근거로 또 이뤄도 다시 청구하지 않고, 다른 판에서 이루면 청구한다.
        store.achieve(["omok.hard"], evidence: .ticket(ticket))
        await store.settle()
        #expect(backend.calls.count == 1)
        store.achieve(["omok.hard"], evidence: .match(match))
        await store.settle()
        #expect(backend.calls.count == 2 && store.done == ["omok.hard"])
    }

    @Test("통신 실패는 남겨 두고 다음 새로 읽기에서 다시 청구한다")
    func 통신_실패() async {
        let backend = RecordingMissionBackend()
        backend.scripted["archery.easy"] = [.failure(URLError(.notConnectedToInternet))]
        let store = store(backend)
        store.achieve(["archery.easy"], evidence: .ticket(ticket))
        await store.settle()
        #expect(backend.calls.count == 1 && store.pendingCount == 1 && store.recent.isEmpty)
        await store.refresh()
        #expect(backend.calls.count == 2 && store.pendingCount == 0 && store.recent.map(\.id) == ["archery.easy"])
    }

    @Test("남은 청구는 이룬 계정으로만 청구하고 계정이 바뀌면 받은 목록과 달성 표시를 비운다")
    func 계정별_청구() async {
        let backend = RecordingMissionBackend()
        backend.scripted["archery.easy"] = [.failure(URLError(.notConnectedToInternet))]
        var owner = "A"
        let store = MissionStore(backend: backend, isAccount: { true }, owner: { owner }, defaults: defaults(),
                                 now: { Self.noon }, retryWait: { _ in .milliseconds(20) })
        store.achieve(["omok.easy"], evidence: .ticket(ticket))
        store.achieve(["archery.easy"], evidence: .ticket(ticket))
        await store.settle()
        #expect(store.pendingCount == 1 && store.recent.map(\.id) == ["omok.easy"])
        // B로 바뀌면 A의 청구를 B로 부르지 않고, A가 받은 것도 B의 것으로 보이지 않는다.
        owner = "B"
        backend.today = MissionsToday(done: [], day: "2026-11-10")
        await store.refresh()
        #expect(backend.calls.filter { $0.mission == "archery.easy" }.count == 1)
        #expect(store.recent.isEmpty && store.done.isEmpty && store.pendingCount == 0)
        // A로 돌아오면 남은 청구를 이어 한다.
        owner = "A"
        await store.refresh()
        #expect(backend.calls.filter { $0.mission == "archery.easy" }.count == 2 && store.pendingCount == 0)
    }

    @Test("남은 청구는 기기에 저장해 앱을 다시 열어도 청구한다")
    func 저장() async {
        let defaults = defaults()
        let backend = RecordingMissionBackend()
        backend.scripted["snakes.easy"] = [.failure(URLError(.timedOut))]
        let first = store(backend, defaults: defaults)
        first.achieve(["snakes.easy"], evidence: .ticket(ticket))
        await first.settle()
        #expect(first.pendingCount == 1)
        let second = store(backend, defaults: defaults)
        #expect(second.pendingCount == 1)
        await second.refresh()
        #expect(backend.calls.last == .init(mission: "snakes.easy", ticket: ticket, match: nil))
        #expect(second.pendingCount == 0 && second.done == ["snakes.easy"] && second.recent.map(\.id) == ["snakes.easy"])
    }

    @Test("하루(한국 시간)가 지난 청구는 버린다")
    func 하루_지남() async {
        let defaults = defaults()
        let backend = RecordingMissionBackend()
        backend.scripted["snakes.easy"] = [.failure(URLError(.timedOut))]
        var clock = Self.noon
        let store = store(backend, defaults: defaults, now: { clock })
        store.achieve(["snakes.easy"], evidence: .ticket(ticket))
        await store.settle()
        #expect(store.pendingCount == 1)
        clock = Self.noon.addingTimeInterval(86_400)
        backend.today = MissionsToday(done: [], day: "2026-11-11")
        await store.refresh()
        #expect(backend.calls.count == 1 && store.pendingCount == 0 && store.done.isEmpty)
    }

    @Test("날짜가 바뀌면 오늘 받은 목록이 비워지고 같은 미션을 다시 받는다")
    func 날짜_바뀜() async {
        let backend = RecordingMissionBackend()
        var clock = Self.noon
        let store = store(backend, now: { clock })
        store.achieve(["omok.easy"], evidence: .ticket(ticket))
        await store.settle()
        #expect(store.done == ["omok.easy"])
        // 자정이 지났다. 서버도 새 날이다.
        clock = Self.noon.addingTimeInterval(86_400)
        backend.today = MissionsToday(done: [], day: "2026-11-11")
        #expect(store.done.isEmpty && store.doneCount == 0)
        let next = UUID()
        store.achieve(["omok.easy"], evidence: .ticket(next))
        await store.settle()
        #expect(backend.calls.last == .init(mission: "omok.easy", ticket: next, match: nil))
        #expect(store.done == ["omok.easy"] && store.day == "2026-11-11")
        await store.refresh()
        #expect(store.done == ["omok.easy"] && store.day == "2026-11-11")
    }

    @Test("새로 읽기가 실패하면 받은 목록을 그대로 둔다")
    func 읽기_실패() async {
        let backend = RecordingMissionBackend()
        backend.today.done = ["omok.easy"]
        let store = store(backend)
        await store.refresh()
        backend.failToday = true
        await store.refresh()
        #expect(store.done == ["omok.easy"])
    }

    @Test("화면이 방금 받은 것을 하나씩 또는 모두 치운다")
    func 치우기() async {
        let backend = RecordingMissionBackend()
        let store = store(backend)
        store.achieve(["omok.easy", "omok.medium", "omok.hard"], evidence: .match(match))
        await store.settle()
        #expect(store.recent.count == 3)
        store.dismissRecent("omok.medium")
        #expect(store.recent.map(\.id) == ["omok.easy", "omok.hard"])
        store.clearRecent()
        #expect(store.recent.isEmpty && store.done.count == 3)
    }

    @Test("로그아웃하면 받은 목록을 비운다")
    func 로그아웃() async {
        let backend = RecordingMissionBackend()
        backend.today.done = ["omok.easy"]
        var account = true
        let store = MissionStore(backend: backend, isAccount: { account }, defaults: defaults(), now: { Self.noon })
        await store.refresh()
        #expect(store.done == ["omok.easy"])
        account = false
        await store.refresh()
        #expect(store.done.isEmpty && !store.isAvailable)
    }

    @Test("서버 응답 모양을 읽는다")
    func 응답() throws {
        let claim = try JSONDecoder().decode(MissionClaim.self, from: Data(#"{"paid": 5000, "balance": 1005000, "done": ["omok.easy"]}"#.utf8))
        #expect(claim == MissionClaim(paid: 5_000, balance: 1_005_000, done: ["omok.easy"]))
        let today = try JSONDecoder().decode(MissionsToday.self, from: Data(#"{"done": ["yacht.easy"], "day": "2026-11-10"}"#.utf8))
        #expect(today == MissionsToday(done: ["yacht.easy"], day: "2026-11-10"))
        #expect(MissionError(message: "too early") == .tooEarly && MissionError(message: "invalid evidence") == .invalidEvidence)
        #expect(MissionError(message: "invalid mission") == .invalidMission && MissionError(message: "account required") == .accountRequired)
        #expect(MissionError(message: "insufficient funds") == nil)
    }

    @Test("고정 미션 서버는 -fakeMissions면 다섯 개를 이미 받았고 나머지는 보상대로 준다")
    func 고정_서버() async throws {
        #expect(FixtureMissionBackend.wanted(["-fakeMissions"]) && FixtureMissionBackend.wanted(["-fakeOmokNearWin"]))
        #expect(!FixtureMissionBackend.wanted(["-noGameCenter", "-resetMatch"]))
        let backend = FixtureMissionBackend(arguments: ["-fakeMissions"])
        #expect(try await backend.missionsToday().done == ["yacht.easy", "omok.easy", "omok.medium", "matgo.easy", "snakes.easy"])
        #expect(try await backend.claimMission("omok.easy", ticket: UUID(), match: nil).paid == 0)
        let paid = try await backend.claimMission("omok.hard", ticket: UUID(), match: nil)
        #expect(paid.paid == 50_000 && paid.done.contains("omok.hard") && paid.balance == 370_000)
        #expect(try await backend.claimMission("omok.hard", ticket: nil, match: UUID()).paid == 0)
        // 다른 고정 장면에서는 받은 것 없이 시작한다.
        #expect(try await FixtureMissionBackend(arguments: ["-fakeMatgoOnline"]).missionsToday().done.isEmpty)
        // 달성 장면의 미션은 받지 않은 것으로 둔다.
        let award = FixtureMissionBackend(arguments: ["-fakeMissions", "-fakeMissionAward", "omok.easy"])
        #expect(try await !award.missionsToday().done.contains("omok.easy"))
        #expect(FixtureMissionBackend.signedOut(["-fakeMissionsSignedOut"]) && !FixtureMissionBackend.signedOut(["-fakeMissions"]))
    }

    @Test("고정 지갑이 있으면 고정 미션 보상을 그 잔액에 더하고 내역에 미션 줄을 남긴다")
    func 고정_지갑과_미션() async throws {
        let wallet = FixtureWalletBackend(arguments: ["-fakeWallet"])
        let backend = FixtureMissionBackend(arguments: ["-fakeWallet", "-fakeMissions"], wallet: wallet)
        let claim = try await backend.claimMission("seotda.medium", ticket: nil, match: UUID())
        #expect(claim.paid == 20_000 && claim.balance == 340_000)
        #expect(try await wallet.walletStatus().balance == 340_000)
        let newest = try #require(try await wallet.walletEntries(before: nil, limit: 50).first)
        #expect(newest.kind == .mission && newest.amount == 20_000 && newest.balanceAfter == 340_000)
        #expect(newest.game == "seotda" && newest.level == "medium" && newest.id == 12)
        // 이미 받은 미션은 잔액도 내역도 그대로다.
        #expect(try await backend.claimMission("seotda.medium", ticket: nil, match: UUID()).balance == 340_000)
        #expect(try await wallet.walletEntries(before: nil, limit: 50).count == 12)
        // 근거가 둘이거나 없으면 서버처럼 거절한다.
        await #expect(throws: MissionError.invalidEvidence) { try await backend.claimMission("omok.hard", ticket: nil, match: nil) }
    }

    @Test("받은 미션 보상의 새 잔액을 지갑에 반영한다")
    func 지갑_잔액() async {
        let walletBackend = RecordingWalletBackend()
        let wallet = WalletStore(backend: walletBackend, isAccount: { true }, defaults: defaults())
        wallet.noteBalance(999)
        #expect(wallet.status == nil, "아직 읽지 못한 지갑은 다음 갱신에 맡긴다")
        await wallet.refresh()
        wallet.noteBalance(325_000)
        #expect(wallet.status?.balance == 325_000 && wallet.status?.botCap == 500_000)
        await wallet.beginComputerGame(game: "omok", level: .hard)
        #expect(wallet.computerTicket(game: "omok") == wallet.computerTicket && wallet.computerTicket != nil)
        #expect(wallet.computerTicket(game: "yacht") == nil)
    }
}
