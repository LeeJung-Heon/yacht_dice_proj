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

    @Test("온라인·방·판돈 목록에 사과 게임이 있고 토너먼트와 컴퓨터 좌석은 없다")
    func 서버와_맞물린_목록에_들어간다() throws {
        #expect(RoomCapacity.options(for: .apple) == [2, 3, 4])
        for capacity in 2...4 { #expect(!RoomCapacity.isTournament(game: .apple, capacity: capacity)) }
        #expect(Mission.all.count == 27 && Mission.all.suffix(3).map(\.id) == ["apple.easy", "apple.medium", "apple.hard"])
        #expect(StakeRules.options(for: .apple) == StakeRules.stakes)
        #expect(StakeRules.defaultStake(for: .apple, available: 900_000) == 100_000)
        // 서버에 보내는 규칙 버전과 첫 로그는 규칙 버전만 싣는다(판은 서버가 만든다).
        #expect(SupabaseService.rulesVersions[AppleGame.id] == AppleGame.rulesVersion)
        #expect(try SupabaseService.initialLog(for: AppleGame.id)
            == JSONDecoder().decode(JSONValue.self, from: Data(#"{"rulesVersion":\#(AppleGame.rulesVersion)}"#.utf8)))
    }

    @Test("사과 게임은 메뉴에서 로비·대기실로 가고 기기 안 판은 그대로 열며 컴퓨터 대전만 지갑 표를 받는다")
    func 로비와_기기_안_판을_연다() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "apple-hub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: MatchStore(directory: directory),
                                     arguments: ["-noGameCenter", "-noPush", "-fakeWallet", "-openCodeMenu", AppleGame.id])
        defer { container.returnToHub() }
        container.wallet.defaults.removeObject(forKey: "wallet.botTicket")
        guard case .codeMenu(.apple) = container.status else { Issue.record("코드 메뉴가 열리지 않았다: \(container.status)"); return }

        container.showLobby(.apple)
        guard case .lobby(.apple) = container.status else { Issue.record("로비가 열리지 않았다: \(container.status)"); return }
        container.showRoom(.apple)
        guard case .room(.apple) = container.status else { Issue.record("대기실이 열리지 않았다: \(container.status)"); return }
        container.showMenu(.apple)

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

    private func until(_ seconds: Double = 4, _ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func makeContainer(_ arguments: [String]) throws -> (AppContainer, URL) {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "apple-hub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (AppContainer(store: MatchStore(directory: directory), arguments: ["-noGameCenter", "-noPush"] + arguments), directory)
    }

    @Test("사과 매치 행은 내 좌석의 온라인 판으로 열고, 관전이나 내 좌석이 없으면 열지 않는다")
    func 매치_행으로_온라인_판을_연다() throws {
        // 기다리는 곳 없이 열고 닫아 판의 첫 조회(실제 서버)가 돌기 전에 멈춘다.
        let (container, directory) = try makeContainer([])
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let me = UUID(), other = UUID()
        var row = MatchRow(id: UUID(), code: "000000", hostUid: other, guestUid: me, hostName: "하늘", guestName: "나",
                           log: Data(#"{"rulesVersion":1}"#.utf8), eventCount: 0, status: "playing", totals: nil,
                           turnSeat: 0, game: AppleGame.id)
        row.stake = 50_000
        #expect(!container.openSupabaseMatch(row, localUid: UUID(), transport: InMemoryTurnTransport.pair().0))
        #expect(!container.openSupabaseMatch(row, localUid: me, transport: InMemoryTurnTransport.pair().0, spectating: true))
        #expect(container.openSupabaseMatch(row, localUid: me, transport: InMemoryTurnTransport.pair().0))
        guard case .playingAppleOnline(let match) = container.status else { Issue.record("온라인 사과 판이 아니다: \(container.status)"); return }
        #expect(match.matchID == row.id && match.mySeat == 1 && match.names == ["하늘", "나"] && match.stake == 50_000)
        #expect(container.currentGame == .apple)
        // 같은 매치를 다시 열면 지금 판을 그대로 둔다.
        #expect(container.openSupabaseMatch(row, localUid: me, transport: InMemoryTurnTransport.pair().0))
        guard case .playingAppleOnline(let same) = container.status else { Issue.record("판이 바뀌었다"); return }
        #expect(same === match)
    }

    @Test("정산이 늦게 와도 결과의 돈이 정산된 값으로 바뀐다")
    func 늦은_정산이_결과에_들어간다() async throws {
        let (container, directory) = try makeContainer(["-fakeMatchMoney", "late"])
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let board = AppleGame.State(columns: 10, rows: 1, cells: [3, 7, 1, 9, 4, 6, 2, 8, 5, 5])!
        let server = InMemoryAppleServer(board: board, seats: 2, startsAt: Date().addingTimeInterval(-1), seconds: 90)
        let transport = InMemoryTurnTransport.pair().0
        await server.attach(transport, seat: 0)
        let match = AppleOnlineMatch(matchID: UUID(), mySeat: 0, names: ["나", "하늘"], stake: 100_000, transport: transport,
                                     backend: await server.backend(seat: 0), clockTiming: .init(heartbeat: .seconds(60)),
                                     pollInterval: .seconds(30), retryDelay: .milliseconds(10))
        container.launchAppleOnline(match)
        guard case .playingAppleOnline = container.status else { Issue.record("온라인 사과 판이 아니다: \(container.status)"); return }
        match.setOnScreen(true)
        await until { match.stage == .playing }
        #expect(match.play(.init(.init(column: 0, row: 0), .init(column: 1, row: 0))))
        await until { match.pending.isEmpty }
        await server.move(startsAt: Date().addingTimeInterval(-100), endsAt: Date().addingTimeInterval(-2))
        await server.tick()
        await until { match.result != nil }
        // 첫 조회는 정산 대기라 결과는 아직 확인 중이고 돈을 적지 않는다.
        await until { container.wallet.money(for: match.matchID) != nil }
        #expect(container.wallet.money(for: match.matchID)?.state == .pending)
        #expect(match.money == nil && match.result?.presentation.settled == false)
        #expect(match.result?.presentation.rows.allSatisfy { $0.money == nil } == true)
        // 다음 조회(2초 뒤)에 정산되면 결과의 돈이 바뀐다.
        await until(8) { match.money != nil }
        #expect(match.money?.state == .settled && match.result?.presentation.settled == true)
        #expect(match.result?.presentation.rows.map(\.money) == [100_000, -100_000])
    }

    @Test("끝난 온라인 판에서 이룬 미션은 그 판을 근거로 청구하고, 무효인 판은 청구하지 않는다")
    func 온라인_판의_미션을_청구한다() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "apple-hub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let missions = RecordingMissionBackend()
        let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-noGameCenter", "-noPush"],
                                     missionBackend: missions, missionDefaults: UserDefaults(suiteName: "apple.hub.\(UUID().uuidString)")!)
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        func open(_ server: InMemoryAppleServer) async -> AppleOnlineMatch {
            let transport = InMemoryTurnTransport.pair().0
            await server.attach(transport, seat: 0)
            let match = AppleOnlineMatch(matchID: UUID(), mySeat: 0, names: ["나", "하늘"], stake: 10_000, transport: transport,
                                         backend: await server.backend(seat: 0), clockTiming: .init(heartbeat: .seconds(60)),
                                         pollInterval: .seconds(30), retryDelay: .milliseconds(10))
            container.launchAppleOnline(match)
            match.setOnScreen(true)
            return match
        }
        // 1+2+3+4를 한 번에 지우고 단독 1등으로 끝낸다.
        let board = AppleGame.State(columns: 6, rows: 1, cells: [1, 2, 3, 4, 5, 5])!
        let server = InMemoryAppleServer(board: board, startsAt: Date().addingTimeInterval(-1))
        let match = await open(server)
        await until { match.stage == .playing }
        #expect(match.play(.init(.init(column: 0, row: 0), .init(column: 3, row: 0))))
        await until { match.pending.isEmpty }
        await server.move(startsAt: Date().addingTimeInterval(-100), endsAt: Date().addingTimeInterval(-2))
        await server.tick()
        await until { missions.calls.count == 2 }
        #expect(missions.calls == [.init(mission: "apple.easy", ticket: nil, match: match.matchID),
                                   .init(mission: "apple.hard", ticket: nil, match: match.matchID)])

        // 시작 전에 나가 무효가 된 판은 청구하지 않는다.
        let early = InMemoryAppleServer(board: board, startsAt: Date().addingTimeInterval(30))
        let void = await open(early)
        await until { void.stage == .countdown }
        await void.leave()
        await until { void.result != nil }
        try await Task.sleep(for: .milliseconds(100))
        #expect(void.result?.reason == .void && missions.calls.count == 2)
    }

    @Test("가짜 온라인 판의 내 돈은 서버 정산과 같다: 단독·공동 1등, 짐, 모두 동점 환불, 무효, 먼저 나감")
    func 가짜_판의_돈() {
        let board = AppleGame.State(columns: 2, rows: 1, cells: [1, 9])!
        func snapshot(_ scores: [Int], ranks: [Int]?, left: [Bool]? = nil, status: AppleSnapshot.Status = .finished,
                      ending: AppleSnapshot.Ending? = .time) -> AppleSnapshot {
            AppleSnapshot(seat: 0, revision: 1, status: status, board: board, scores: scores, done: scores.map { _ in false },
                          left: left ?? scores.map { _ in false }, startsAt: Date(), endsAt: Date().addingTimeInterval(90),
                          ending: ending, ranks: ranks)
        }
        func amount(_ s: AppleSnapshot, seat: Int) -> Int { AppContainer.fixtureMoney(s, seat: seat, stake: 10_000).amount }
        let alone = snapshot([9, 5, 3], ranks: [1, 2, 3])
        #expect(amount(alone, seat: 0) == 20_000 && amount(alone, seat: 1) == -10_000)
        // 4만 원을 셋이 나누면 좌석 0이 1원 더 받는다.
        let three = snapshot([6, 6, 6, 1], ranks: [1, 1, 1, 4])
        #expect((0..<4).map { amount(three, seat: $0) } == [3_334, 3_333, 3_333, -10_000])
        let tie = AppContainer.fixtureMoney(snapshot([4, 4], ranks: [1, 1]), seat: 0, stake: 10_000)
        #expect(tie.state == .refunded && tie.amount == 0)
        let void = AppContainer.fixtureMoney(snapshot([0, 0], ranks: nil, left: [true, false], status: .abandoned, ending: .void), seat: 1,
                                             stake: 10_000)
        #expect(void.state == .refunded && void.amount == 0)
        // 3인 판에서 먼저 나가 순위가 없는 동안에도 내 판돈은 잃는다.
        #expect(amount(snapshot([4, 2, 1], ranks: nil, left: [true, false, false], status: .playing, ending: nil), seat: 0) == -10_000)
    }
}
