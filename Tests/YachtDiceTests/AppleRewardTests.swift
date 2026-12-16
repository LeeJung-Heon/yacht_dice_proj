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

/// 앱 컨테이너가 사과 컴퓨터 대전의 표를 받고, 끝난 판을 지갑에 알리는 흐름. 고정 지갑은 단계마다 5천·1만 5천·4만 원을 준다.
@MainActor
@Suite("사과 게임 컴퓨터 보상", .serialized)
struct AppleRewardTests {
    private static let ticketKey = "wallet.botTicket"
    private let clock = AppleTestClock()

    private func makeContainer() throws -> (AppContainer, URL) {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "apple-reward-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-noGameCenter", "-noPush", "-fakeWallet"],
                                     missionBackend: RecordingMissionBackend(),
                                     missionDefaults: UserDefaults(suiteName: "apple.reward.\(UUID().uuidString)")!)
        // 앞선 테스트가 남긴 표를 지워 이번 판의 표만 본다.
        container.wallet.defaults.removeObject(forKey: Self.ticketKey)
        return (container, directory)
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

    @Test("단독 1등으로 이긴 판은 그 판의 표로 단계 보상을 청구하고 결과가 읽을 보상을 남긴다")
    func 이긴_판() async throws {
        let (container, directory) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let m = match([.hard, .hard])
        container.launchApple(m)
        await until { ticket(container) != nil }
        #expect(ticket(container) != nil)
        #expect(m.play(try #require(AppleGame.validMoves(in: m.boards[0]).first)))
        timeUp(m)
        #expect(m.wonAlone)
        await until { container.wallet.lastReward != nil }
        // 컴퓨터 둘이어도 금액은 단계(어려움)만 본다.
        #expect(container.wallet.lastReward?.paid == 40_000)
        #expect(ticket(container) == nil)
    }

    @Test("진 판은 청구하지 않고 표를 버린다")
    func 진_판() async throws {
        let (container, directory) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let m = match([.easy], delay: .milliseconds(1))
        container.launchApple(m)
        await until { ticket(container) != nil && m.scores[1] > 0 }
        #expect(m.scores[1] > 0 && m.scores[0] == 0)
        timeUp(m)
        #expect(!m.wonAlone)
        await until { ticket(container) == nil }
        #expect(ticket(container) == nil && container.wallet.lastReward == nil)
    }

    @Test("0점 동점과 같은 점수의 공동 1등은 이긴 것이 아니라 청구하지 않는다")
    func 동점() async throws {
        let (container, directory) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let zero = match([.normal])
        container.launchApple(zero)
        await until { ticket(container) != nil }
        timeUp(zero)
        #expect(!zero.wonAlone && zero.scores == [0, 0])
        await until { ticket(container) == nil }
        #expect(ticket(container) == nil && container.wallet.lastReward == nil)

        // 수가 하나뿐인 판을 나와 컴퓨터가 모두 지워 2:2로 끝난다(더 지울 수 없음).
        container.wallet.defaults.removeObject(forKey: Self.ticketKey)
        let tie = match([.normal, .easy], seed: oneMoveSeed(), columns: 2, rows: 1, delay: .milliseconds(1))
        container.launchApple(tie)
        await until { ticket(container) != nil }
        let move = try #require(AppleGame.validMoves(in: tie.boards[0]).first)
        #expect(tie.play(move))
        await until { tie.phase == .finished(.noMoves) }
        #expect(tie.scores == [2, 2, 2] && !tie.wonAlone)
        await until { ticket(container) == nil }
        #expect(ticket(container) == nil && container.wallet.lastReward == nil)
    }

    @Test("도중에 나간 판은 끝나지 않아 청구하지 않는다")
    func 나간_판() async throws {
        let (container, directory) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let m = match([.hard])
        container.launchApple(m)
        await until { ticket(container) != nil }
        let left = try #require(ticket(container))
        #expect(m.play(try #require(AppleGame.validMoves(in: m.boards[0]).first)))
        container.returnToMenu()
        // 닫은 판은 시간이 지나도 끝나지 않는다.
        clock.date = clock.date.addingTimeInterval(m.seconds + 1)
        #expect(!m.play(AppleGame.Rect(AppleGame.Cell(column: 0, row: 0), AppleGame.Cell(column: 0, row: 0))))
        #expect(m.phase == .playing && !m.wonAlone)
        try await Task.sleep(for: .milliseconds(50))
        // 청구하지 않은 표는 다음 컴퓨터 판이 덮는다.
        #expect(container.wallet.lastReward == nil && ticket(container) == left)
    }

    @Test("혼자 하기는 표를 받지 않고 끝나도 청구하지 않는다")
    func 혼자_하기() async throws {
        let (container, directory) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let m = match([])
        container.launchApple(m)
        #expect(m.onFinish == nil)
        #expect(m.play(try #require(AppleGame.validMoves(in: m.boards[0]).first)))
        timeUp(m)
        try await Task.sleep(for: .milliseconds(50))
        #expect(ticket(container) == nil && container.wallet.computerTicket == nil && container.wallet.lastReward == nil)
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
        let (container, directory) = try makeContainer()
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
