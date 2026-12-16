import Foundation
import Testing
import GameCore
import YachtBot
@testable import YachtDice

/// 테스트가 움직이는 시계.
@MainActor
private final class AppleTestClock {
    var date = Date(timeIntervalSince1970: 1_000_000)
}

/// 앱 컨테이너가 사과 컴퓨터 대전의 표를 받고, 끝난 판이 이룬 미션과 컴퓨터 보상을 청구하는 흐름.
/// 고정 지갑은 단계마다 5천·1만 5천·4만 원을 주고, 미션은 기록하는 서버로 청구한다.
@MainActor
@Suite("사과 게임 컴퓨터 보상과 미션", .serialized)
struct AppleRewardTests {
    private static let ticketKey = "wallet.botTicket"
    private let clock = AppleTestClock()

    private func makeContainer() throws -> (AppContainer, URL, RecordingMissionBackend) {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "apple-reward-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let missions = RecordingMissionBackend()
        let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-noGameCenter", "-noPush", "-fakeWallet"],
                                     missionBackend: missions,
                                     missionDefaults: UserDefaults(suiteName: "apple.reward.\(UUID().uuidString)")!)
        // 앞선 테스트가 남긴 표를 지워 이번 판의 표만 본다.
        container.wallet.defaults.removeObject(forKey: Self.ticketKey)
        return (container, directory, missions)
    }

    /// 6×5 판에서 사과를 딱 `apples`개 지우는 수가 있는 씨앗과 그 수.
    private func seed(clearing apples: Int) throws -> (UInt64, AppleGame.Rect) {
        for seed in UInt64(0)..<500 {
            let board = AppleGame.initial(seed: seed, columns: 6, rows: 5)
            if let move = AppleGame.validMoves(in: board).first(where: { AppleGame.apples(in: $0, of: board).count == apples }) {
                return (seed, move)
            }
        }
        throw CancellationError()
    }

    /// 6×5 판. 컴퓨터의 수 사이 간격을 정한다(길면 컴퓨터가 두지 않는다).
    private func match(_ computers: [BotDifficulty], seed: UInt64 = 7, columns: Int = 6, rows: Int = 5,
                       delay: Duration = .seconds(3600)) -> AppleLocalMatch {
        let clock = clock
        return AppleLocalMatch(computers: computers, seed: seed, columns: columns, rows: rows, seconds: 120,
                               now: { clock.date }, computerDelay: { _ in delay })
    }

    private func until(_ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// 시계를 제한 시간 뒤로 옮기고 수를 하나 보내 판을 시간 끝으로 끝낸다.
    private func timeUp(_ match: AppleLocalMatch) {
        clock.date = clock.date.addingTimeInterval(match.seconds + 1)
        let corner = AppleGame.Cell(column: 0, row: 0)
        #expect(!match.play(AppleGame.Rect(corner, corner)))
        #expect(match.phase == .finished(.timeUp))
    }

    /// 가로 2 × 세로 1 판의 두 사과 합이 10인 씨앗(둘 수 있는 수가 딱 하나다).
    private func oneMoveSeed() -> UInt64 {
        var seed: UInt64 = 0
        while AppleGame.initial(seed: seed, columns: 2, rows: 1).cells.reduce(0, +) != AppleGame.target { seed += 1 }
        return seed
    }

    private func ticket(_ container: AppContainer) -> UUID? { container.wallet.computerTicket(game: AppleGame.id) }

    @Test("컴퓨터 대전은 보상 표가 한 장이라 다른 게임의 이어 할 판을 지우고, 표가 없는 혼자 하기는 남긴다")
    func 컴퓨터_대전은_이어_할_판을_지운다() throws {
        let (container, directory, _) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let store = MatchStore(directory: directory)
        try store.save(MatchRecord(game: Omok.id, mode: .versusBot(.easy), participants: [.human(name: "나"), .bot(.easy)],
                                   moveLog: Data(#"{"rulesVersion":2,"moves":[]}"#.utf8)))
        container.showMenu(.apple)
        #expect(container.savedRecord != nil)
        container.launchApple(match([]))
        #expect(container.savedRecord != nil && store.load() != nil)
        container.returnToMenu()
        container.launchApple(match([.easy]))
        #expect(container.savedRecord == nil && store.load() == nil)
    }

    @Test("단독 1등으로 이긴 판은 그 판의 표로 단계 보상을 청구하고 결과가 읽을 보상을 남긴다")
    func 이긴_판() async throws {
        let (container, directory, missions) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let m = match([.hard, .hard])
        container.launchApple(m)
        await until { ticket(container) != nil }
        let used = try #require(ticket(container))
        #expect(m.play(try #require(AppleGame.validMoves(in: m.boards[0]).first)))
        timeUp(m)
        #expect(m.wonAlone)
        await until { container.wallet.lastReward != nil }
        // 컴퓨터 둘이어도 금액은 단계(어려움)만 본다.
        #expect(container.wallet.lastReward?.paid == 40_000)
        #expect(ticket(container) == nil)
        // 어려움 상대에게 단독 1등이라 어려움 미션을 그 판의 표로 청구한다(사과 수와 점수는 판정 함수 그대로다).
        await container.missions.settle()
        let want = MissionJudge.apple(bestClear: m.bestClear, scores: m.scores, seat: 0, rivals: [.hardComputer, .hardComputer])
        #expect(want.contains("apple.hard") && !want.contains("apple.medium"))
        #expect(Set(missions.calls.map(\.mission)) == want && missions.calls.allSatisfy { $0.ticket == used && $0.match == nil })
    }

    @Test("보통 컴퓨터를 이긴 판은 보상을 받지만 어려움 미션은 없다")
    func 보통_상대에게_이긴_판() async throws {
        let (container, directory, missions) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let (seed, move) = try seed(clearing: 3)
        let m = match([.normal], seed: seed)
        container.launchApple(m)
        await until { ticket(container) != nil }
        #expect(m.play(move) && m.bestClear == 3)
        timeUp(m)
        await until { container.wallet.lastReward != nil }
        #expect(m.wonAlone && container.wallet.lastReward?.paid == 15_000)
        await container.missions.settle()
        #expect(missions.calls.isEmpty)
    }

    @Test("한 번에 사과 4개를 지우면 져도 쉬움 미션을 청구하고 3개는 아니다")
    func 한_번에_네_개() async throws {
        let (container, directory, missions) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let (seed, move) = try seed(clearing: 4)
        // 컴퓨터가 먼저 많이 지워 나는 진다.
        let m = match([.easy], seed: seed, delay: .milliseconds(1))
        container.launchApple(m)
        await until { ticket(container) != nil }
        let used = try #require(ticket(container))
        #expect(m.play(move) && m.bestClear == 4)
        await until { m.scores[1] > 4 }
        timeUp(m)
        #expect(!m.wonAlone)
        await container.missions.settle()
        await until { !missions.calls.isEmpty }
        #expect(missions.calls == [.init(mission: "apple.easy", ticket: used, match: nil)])
        #expect(container.missions.recent.map(\.id) == ["apple.easy"])
        await until { ticket(container) == nil }
        #expect(container.wallet.lastReward == nil)
    }

    @Test("진 판은 청구하지 않고 표를 버린다")
    func 진_판() async throws {
        let (container, directory, missions) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let m = match([.easy], delay: .milliseconds(1))
        container.launchApple(m)
        await until { ticket(container) != nil && m.scores[1] > 0 }
        #expect(m.scores[1] > 0 && m.scores[0] == 0)
        timeUp(m)
        #expect(!m.wonAlone)
        await until { ticket(container) == nil }
        #expect(ticket(container) == nil && container.wallet.lastReward == nil)
        await container.missions.settle()
        #expect(missions.calls.isEmpty)
    }

    @Test("0점 동점과 같은 점수의 공동 1등은 이긴 것이 아니라 청구하지 않는다")
    func 동점() async throws {
        let (container, directory, missions) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let zero = match([.hard])
        container.launchApple(zero)
        await until { ticket(container) != nil }
        timeUp(zero)
        #expect(!zero.wonAlone && zero.scores == [0, 0])
        await until { ticket(container) == nil }
        #expect(ticket(container) == nil && container.wallet.lastReward == nil)

        // 수가 하나뿐인 판을 나와 컴퓨터가 모두 지워 2:2로 끝난다(더 지울 수 없음).
        container.wallet.defaults.removeObject(forKey: Self.ticketKey)
        let tie = match([.hard, .hard], seed: oneMoveSeed(), columns: 2, rows: 1, delay: .milliseconds(1))
        container.launchApple(tie)
        await until { ticket(container) != nil }
        let move = try #require(AppleGame.validMoves(in: tie.boards[0]).first)
        #expect(tie.play(move))
        await until { tie.phase == .finished(.noMoves) }
        #expect(tie.scores == [2, 2, 2] && !tie.wonAlone)
        await until { ticket(container) == nil }
        #expect(ticket(container) == nil && container.wallet.lastReward == nil)
        // 어려움 상대와 공동 1등이라 어려움 미션도 없다.
        await container.missions.settle()
        #expect(missions.calls.isEmpty)
    }

    @Test("도중에 나간 판은 끝나지 않아 청구하지 않는다")
    func 나간_판() async throws {
        let (container, directory, missions) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let (seed, move) = try seed(clearing: 4)
        let m = match([.hard], seed: seed)
        container.launchApple(m)
        await until { ticket(container) != nil }
        let left = try #require(ticket(container))
        #expect(m.play(move) && m.bestClear == 4)
        container.returnToMenu()
        // 닫은 판은 시간이 지나도 끝나지 않는다.
        clock.date = clock.date.addingTimeInterval(m.seconds + 1)
        #expect(!m.play(AppleGame.Rect(AppleGame.Cell(column: 0, row: 0), AppleGame.Cell(column: 0, row: 0))))
        #expect(m.phase == .playing && !m.wonAlone)
        try await Task.sleep(for: .milliseconds(50))
        // 청구하지 않은 표는 다음 컴퓨터 판이 덮는다. 끝나지 않은 판은 한 번에 4개를 지웠어도 미션이 없다.
        #expect(container.wallet.lastReward == nil && ticket(container) == left)
        #expect(MissionReport.apple(m).isEmpty)
        await container.missions.settle()
        #expect(missions.calls.isEmpty)
    }

    @Test("혼자 하기는 표를 받지 않고 끝나도 청구하지 않는다")
    func 혼자_하기() async throws {
        let (container, directory, missions) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let (seed, move) = try seed(clearing: 4)
        let m = match([], seed: seed)
        container.launchApple(m)
        #expect(m.play(move) && m.bestClear == 4)
        timeUp(m)
        try await Task.sleep(for: .milliseconds(50))
        #expect(ticket(container) == nil && container.wallet.computerTicket == nil && container.wallet.lastReward == nil)
        // 표가 없어 미션도 없다(판정도 상대가 없는 판은 아무것도 주지 않는다).
        #expect(MissionReport.apple(m).isEmpty)
        await container.missions.settle()
        #expect(missions.calls.isEmpty)
    }

    @Test("지갑 내역은 사과 게임의 컴퓨터 보상 줄과 미션 줄을 게임 이름과 단계로 읽는다")
    func 지갑_내역() {
        func entry(_ kind: WalletEntry.Kind, _ level: String) -> WalletEntry {
            WalletEntry(id: 1, amount: 40_000, balanceAfter: 360_000, kind: kind, game: AppleGame.id, opponent: nil, level: level,
                        createdAt: Date())
        }
        #expect(WalletEntryRow.title(for: entry(.bot, "hard")) == "사과 게임 컴퓨터(어려움) 승리")
        #expect(WalletEntryRow.title(for: entry(.bot, "easy")) == "사과 게임 컴퓨터(쉬움) 승리")
        #expect(WalletEntryRow.icon(for: entry(.bot, "hard")) == "cpu" && WalletEntryRow.subtitle(for: entry(.bot, "hard")) == nil)
        #expect(WalletEntryRow.title(for: entry(.mission, "medium")) == "미션 보상")
        #expect(WalletEntryRow.subtitle(for: entry(.mission, "medium")) == "사과 게임 · 보통")
    }

    @Test("다시 하기는 새 판이라 표를 새로 받는다")
    func 다시_하기() async throws {
        let (container, directory, _) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let m = match([.normal])
        container.launchApple(m)
        await until { ticket(container) != nil }
        let first = try #require(ticket(container))
        timeUp(m)
        await until { ticket(container) == nil }
        container.appleAgain()
        guard case .playingApple(let again) = container.status else { Issue.record("다시 하기가 판을 열지 않았다"); return }
        #expect(again !== m && again.levels == [nil, .normal])
        await until { ticket(container) != nil }
        #expect(ticket(container) != nil && ticket(container) != first)
    }
}
