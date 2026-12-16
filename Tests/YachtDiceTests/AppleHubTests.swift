import Foundation
import Testing
import GameCore
import YachtBot
@testable import YachtDice

@MainActor
struct AppleHubTests {
    @Test("허브에는 사과 게임이 있고 id는 엔진과 같다")
    func 허브에_있다() {
        #expect(GameID.allCases.last == .apple)
        #expect(GameID.apple.rawValue == AppleGame.id && GameID.apple.title == "사과 게임")
    }

    @Test("온라인·방·토너먼트·판돈 목록에는 사과 게임이 없고 미션 목록에는 있다")
    func 서버와_맞물린_목록에서_빠진다() throws {
        #expect(GameID.online == GameID.allCases.filter { $0 != .apple })
        #expect(RoomCapacity.options(for: .apple).isEmpty)
        for capacity in 2...4 { #expect(!RoomCapacity.isTournament(game: .apple, capacity: capacity)) }
        #expect(Mission.all.count == 27 && Mission.all.suffix(3).map(\.id) == ["apple.easy", "apple.medium", "apple.hard"])
        #expect(StakeRules.options(for: .apple).isEmpty)
        #expect(StakeRules.defaultStake(for: .apple, available: 900_000) == nil)
        // 서버에 보내는 규칙 버전과 첫 로그에도 없다.
        #expect(SupabaseService.rulesVersions[AppleGame.id] == nil)
        #expect(throws: SupabaseService.ServiceError.self) { try SupabaseService.initialLog(for: AppleGame.id) }
    }

    @Test("사과 게임은 로비·대기실·코드 메뉴로 가지 않고 기기 안 판만 열며 컴퓨터 대전만 지갑 표를 받는다")
    func 기기_안에서만_연다() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "apple-hub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: MatchStore(directory: directory),
                                     arguments: ["-noGameCenter", "-noPush", "-fakeWallet", "-openCodeMenu", AppleGame.id])
        defer { container.returnToHub() }
        container.wallet.defaults.removeObject(forKey: "wallet.botTicket")
        guard case .hub = container.status else { Issue.record("코드 메뉴가 열렸다: \(container.status)"); return }

        container.showMenu(.apple)
        container.showLobby(.apple)
        container.showRoom(.apple)
        guard case .menu(.apple) = container.status else { Issue.record("메뉴에 머물지 않았다: \(container.status)"); return }

        container.startApple(computers: [.easy, .hard])
        guard case .playingApple(let first) = container.status else { Issue.record("사과 판이 아니다: \(container.status)"); return }
        #expect(first.levels == [nil, .easy, .hard] && first.phase == .playing && container.currentGame == .apple)
        let deadline = ContinuousClock.now + .seconds(3)
        while container.wallet.computerTicket(game: AppleGame.id) == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        let firstTicket = try #require(container.wallet.computerTicket(game: AppleGame.id))

        container.appleAgain()
        guard case .playingApple(let second) = container.status else { Issue.record("다시 하기가 판을 열지 않았다"); return }
        #expect(second !== first && second.levels == first.levels && second.phase == .playing)
        // 다시 하기는 새 판이라 표도 새로 받는다.
        while container.wallet.computerTicket(game: AppleGame.id).map({ $0 == firstTicket }) != false, ContinuousClock.now < deadline + .seconds(3) {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(container.wallet.computerTicket(game: AppleGame.id).map { $0 != firstTicket } == true)
        // 앞 판은 닫혀 더 두지 못한다.
        let move = try #require(AppleGame.validMoves(in: first.boards[0]).first)
        #expect(!first.play(move))

        container.returnToMenu()
        guard case .menu(.apple) = container.status else { Issue.record("사과 메뉴로 돌아가지 않았다: \(container.status)"); return }
        let next = try #require(AppleGame.validMoves(in: second.boards[0]).first)
        #expect(!second.play(next))

        // 혼자 하기는 표를 받지도 지우지도 않는다(나간 컴퓨터 판의 표가 그대로 남는다).
        let left = container.wallet.computerTicket
        container.startApple(computers: [])
        guard case .playingApple(let solo) = container.status else { Issue.record("혼자 하기가 판을 열지 않았다"); return }
        #expect(solo.levels == [nil] && solo.names == ["나"])
        try await Task.sleep(for: .milliseconds(50))
        #expect(left != nil && container.wallet.computerTicket == left)
    }
}
