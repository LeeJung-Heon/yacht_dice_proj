import Foundation
import Testing
import GameCore
import YachtCore
import YachtBot
@testable import YachtDice

@Suite("요트 미션")
struct YachtMissionTests {
    /// 좌석마다 정한 칸에 정한 점수를 기록한 판. `applying`은 점수를 따지지 않으므로 원하는 점수판을 그대로 만든다.
    private func scored(_ cards: [[(ScoreCategory, Int)]]) -> GameState {
        var state = GameState(playerCount: cards.count)
        let turns = cards.map(\.count).max() ?? 0
        for turn in 0..<turns {
            for seat in cards.indices {
                state = state.applying(.rolled([1, 2, 3, 4, 5]))
                if cards[seat].indices.contains(turn) { state = state.applying(.committed(cards[seat][turn].0, cards[seat][turn].1)) }
                state = state.applying(.turnAdvanced)
            }
        }
        return state
    }

    @Test("스트레이트 15점이나 30점을 기록하면 쉬움이다")
    func 스트레이트() {
        #expect(MissionJudge.yacht(scored([[(.smallStraight, 15)]]), seat: 0) == ["yacht.easy"])
        #expect(MissionJudge.yacht(scored([[(.largeStraight, 30)]]), seat: 0) == ["yacht.easy"])
        #expect(MissionJudge.yacht(scored([[(.smallStraight, 0), (.largeStraight, 0)]]), seat: 0).isEmpty)
    }

    @Test("요트 칸에 50점을 기록하면 보통이다")
    func 요트() {
        #expect(MissionJudge.yacht(scored([[(.yacht, 50)]]), seat: 0) == ["yacht.medium"])
        #expect(MissionJudge.yacht(scored([[(.yacht, 0)]]), seat: 0).isEmpty)
    }

    @Test("총점 200점부터 어려움이다")
    func 이백_점() {
        #expect(MissionJudge.yacht(scored([[(.choice, 199)]]), seat: 0).isEmpty)
        #expect(MissionJudge.yacht(scored([[(.choice, 200)]]), seat: 0) == ["yacht.hard"])
        // 상단 보너스 35점도 총점이다.
        #expect(MissionJudge.yacht(scored([[(.sixes, 63), (.choice, 102)]]), seat: 0) == ["yacht.hard"])
        #expect(MissionJudge.yacht(scored([[(.yacht, 50), (.largeStraight, 30), (.choice, 120)]]), seat: 0)
                == ["yacht.easy", "yacht.medium", "yacht.hard"])
    }

    @Test("남의 점수판은 내 것이 아니고, 내가 빠진 판은 아무것도 없다")
    func 남과_빠짐() {
        let state = scored([[(.yacht, 50)], [(.smallStraight, 15)], [(.choice, 10)]])
        #expect(MissionJudge.yacht(state, seat: 0) == ["yacht.medium"])
        #expect(MissionJudge.yacht(state, seat: 1) == ["yacht.easy"])
        #expect(MissionJudge.yacht(state.dropping(0), seat: 0).isEmpty)
        #expect(MissionJudge.yacht(state.dropping(0), seat: 1) == ["yacht.easy"])
        #expect(MissionJudge.yacht(state, seat: 7).isEmpty)
    }
}

@Suite("미션을 세는 판") @MainActor
struct MissionReportTests {
    /// 좌석 0이 (0…4, 0)에 다섯을 이어 이긴 오목 기록.
    private var omokWon: MoveLog<Omok> {
        var log = MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1))
        for x in 0..<5 {
            _ = log.append(.init(x: x, y: 0))
            if x < 4 { _ = log.append(.init(x: x, y: 18)) }
        }
        return log
    }

    /// 좌석 0이 컵 둘을 잇달아 넣고 빗나간, 끝나지 않은 컵퐁 기록.
    private var cupPongStreak: MoveLog<CupPong> {
        var log = MoveLog<CupPong>(opening: .init(firstSeat: 0, seed: 1))
        for shot in [CupPong.Shot(dx: -207, power: 500), .init(dx: -69, power: 500), .init(dx: 1000, power: 500)] { _ = log.append(shot) }
        return log
    }

    private let bot: [Participant] = [.human(name: "나"), .bot(.hard)]
    private let online: [Participant] = [.human(name: "나"), .remote(playerID: "b", name: "상대")]

    @Test("상대 단계는 참가자에서 읽는다: 컴퓨터는 그 단계, 다른 기기의 사람은 사람이다")
    func 상대() {
        #expect(MissionReport.rivals(bot, mySeat: 0) == [.hardComputer])
        #expect(MissionReport.rivals([.bot(.easy), .human(name: "나")], mySeat: 1) == [.easyComputer])
        #expect(MissionReport.rivals(online, mySeat: 0) == [.person])
        #expect(MissionReport.rivals([.human(name: "나"), .remote(playerID: "b", name: "B"), .bot(.normal)], mySeat: 0)
                == [.person, .normalComputer])
    }

    @Test("컴퓨터 대전과 온라인 대전의 끝난 판에서 미션을 판정한다")
    func 세는_판() {
        #expect(MissionReport.board(mode: .versusBot(.hard), participants: bot, log: omokWon, serverEnd: nil, spectating: false)
                == ["omok.easy", "omok.medium", "omok.hard"])
        #expect(MissionReport.board(mode: .versusBot(.easy), participants: [.human(name: "나"), .bot(.easy)], log: omokWon,
                                    serverEnd: nil, spectating: false) == ["omok.easy"])
        #expect(MissionReport.board(mode: .online(matchID: "m"), participants: online, log: omokWon, serverEnd: nil, spectating: false)
                == ["omok.easy", "omok.medium", "omok.hard"])
        // 온라인의 컴퓨터 좌석(토너먼트)은 그 단계의 컴퓨터로 본다.
        #expect(MissionReport.board(mode: .online(matchID: "m"), participants: [.human(name: "나"), .bot(.normal)], log: omokWon,
                                    serverEnd: nil, spectating: false) == ["omok.easy", "omok.medium"])
    }

    @Test("같은 기기 대전과 관전은 세지 않는다")
    func 세지_않는_판() {
        let local: [Participant] = [.human(name: "갑"), .human(name: "을")]
        #expect(MissionReport.board(mode: .passAndPlay(names: ["갑", "을"]), participants: local, log: omokWon, serverEnd: nil,
                                    spectating: false).isEmpty)
        let watching: [Participant] = [.remote(playerID: "a", name: "A"), .remote(playerID: "b", name: "B")]
        #expect(MissionReport.board(mode: .online(matchID: "m"), participants: watching, log: omokWon, serverEnd: nil,
                                    spectating: true).isEmpty)
        // 내 좌석이 없는 판도 세지 않는다.
        #expect(MissionReport.board(mode: .online(matchID: "m"), participants: watching, log: omokWon, serverEnd: nil,
                                    spectating: false).isEmpty)
    }

    @Test("서버가 끝낸 판은 이김으로 세지 않고, 내가 진 쪽이면 져도 되는 미션도 주지 않는다")
    func 서버가_끝낸_판() {
        var unfinished = MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1))
        _ = unfinished.append(.init(x: 0, y: 0))
        let iWon = ServerEnd(reason: .timeout, winnerSeat: 0), iLost = ServerEnd(reason: .away, winnerSeat: 1)
        #expect(MissionReport.board(mode: .online(matchID: "m"), participants: online, log: unfinished, serverEnd: iWon,
                                    spectating: false).isEmpty)
        // 상대가 나가 끝난 판: 그때까지 이룬 연속 명중은 받는다.
        #expect(MissionReport.board(mode: .online(matchID: "m"), participants: online, log: cupPongStreak, serverEnd: iWon,
                                    spectating: false) == ["cuppong.easy"])
        // 내가 나가거나 시간을 넘겨 진 판은 받지 못한다.
        #expect(MissionReport.board(mode: .online(matchID: "m"), participants: online, log: cupPongStreak, serverEnd: iLost,
                                    spectating: false).isEmpty)
        #expect(MissionReport.board(mode: .online(matchID: "m"), participants: online, log: cupPongStreak,
                                    serverEnd: ServerEnd(reason: .void, winnerSeat: nil), spectating: false).isEmpty)
    }

    @Test("끝난 온라인 판 세션에서 바로 판정한다")
    func 판_세션() async {
        let match = OnlineMatch(game: Omok.self, mode: .versusBot(.normal), participants: [.human(name: "나"), .bot(.normal)],
                                log: omokWon, transport: nil)
        #expect(MissionReport.finished(match) == ["omok.easy", "omok.medium"])
    }

    @Test("요트는 컴퓨터 대전과 온라인 대전만 세고, 혼자 연습과 같은 기기 대전은 세지 않는다")
    func 요트() {
        var state = GameState(playerCount: 2)
        state = state.applying(.rolled([1, 2, 3, 4, 5])).applying(.committed(.largeStraight, 30)).applying(.turnAdvanced)
        #expect(MissionReport.yacht(mode: .versusBot(.easy), participants: bot, state: state, serverEnd: nil) == ["yacht.easy"])
        #expect(MissionReport.yacht(mode: .online(matchID: "m"), participants: online, state: state, serverEnd: nil) == ["yacht.easy"])
        #expect(MissionReport.yacht(mode: .passAndPlay(names: ["갑", "을"]), participants: [.human(name: "갑"), .human(name: "을")],
                                    state: state, serverEnd: nil).isEmpty)
        var solo = GameState(playerCount: 1)
        solo = solo.applying(.rolled([1, 2, 3, 4, 5])).applying(.committed(.largeStraight, 30))
        #expect(MissionReport.yacht(mode: .solo, participants: [.human(name: "나")], state: solo, serverEnd: nil).isEmpty)
        // 서버가 끝낸 판에서 내가 진 쪽이면 받지 못하고, 상대가 나가 끝났으면 받는다.
        #expect(MissionReport.yacht(mode: .online(matchID: "m"), participants: online, state: state,
                                    serverEnd: ServerEnd(reason: .away, winnerSeat: 1)).isEmpty)
        #expect(MissionReport.yacht(mode: .online(matchID: "m"), participants: online, state: state,
                                    serverEnd: ServerEnd(reason: .away, winnerSeat: 0)) == ["yacht.easy"])
        // 3–4좌석 판에서 내가 빠졌으면 받지 못한다.
        var group = GameState(playerCount: 3)
        group = group.applying(.rolled([1, 2, 3, 4, 5])).applying(.committed(.largeStraight, 30)).applying(.turnAdvanced)
        let seats: [Participant] = [.human(name: "나"), .remote(playerID: "b", name: "B"), .remote(playerID: "c", name: "C")]
        #expect(MissionReport.yacht(mode: .online(matchID: "m"), participants: seats, state: group, serverEnd: nil) == ["yacht.easy"])
        #expect(MissionReport.yacht(mode: .online(matchID: "m"), participants: seats, state: group.dropping(0), serverEnd: nil).isEmpty)
    }
}

@Suite("앱 컨테이너의 미션 연결", .serialized) @MainActor
struct MissionContainerTests {
    private func makeStore() throws -> (MatchStore, URL) {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "yacht-missions-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (MatchStore(directory: directory), directory)
    }

    private func until(_ timeout: Duration = .seconds(3), _ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// 미션 청구 대기를 시험마다 따로 둔다.
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "missions.container.\(UUID().uuidString)")! }

    /// 어려움 컴퓨터에게 이긴 오목 판 세션.
    private func wonBotMatch() -> OnlineMatch<Omok> {
        var log = MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1))
        for x in 0..<5 {
            _ = log.append(.init(x: x, y: 0))
            if x < 4 { _ = log.append(.init(x: x, y: 18)) }
        }
        return OnlineMatch(game: Omok.self, mode: .versusBot(.hard), participants: [.human(name: "나"), .bot(.hard)], log: log, transport: nil)
    }

    @Test("메뉴에서 연 컴퓨터 판을 이기면 그 판의 표를 근거로 미션을 청구하고 방금 받은 것이 생긴다")
    func 컴퓨터_판() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backend = RecordingMissionBackend()
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeOmokNearWin", "-fakeWallet"],
                                     missionBackend: backend, missionDefaults: defaults())
        defer { container.returnToHub() }
        guard case .playingOmok(let match) = container.status else { Issue.record("오목 판이 아니다: \(container.status)"); return }
        await until { container.wallet.computerTicket(game: "omok") != nil }
        let ticket = try #require(container.wallet.computerTicket(game: "omok"))
        let played = await match.play(.init(x: 4, y: 0))
        #expect(played && match.outcome == .win(seat: 0))
        await until { container.missions.recent.count == 2 }
        #expect(backend.calls == [.init(mission: "omok.easy", ticket: ticket, match: nil),
                                  .init(mission: "omok.medium", ticket: ticket, match: nil)])
        #expect(container.missions.recent.map(\.id) == ["omok.easy", "omok.medium"])
        #expect(container.missions.done == ["omok.easy", "omok.medium"])
        // 표는 미션에 쓴 뒤 컴퓨터 보상 청구로 지워진다.
        await until { container.wallet.computerTicket == nil }
        #expect(container.wallet.computerTicket == nil)
    }

    @Test("표가 없는 컴퓨터 판은 미션을 세지 않는다")
    func 표_없음() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backend = RecordingMissionBackend()
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeWallet"], missionBackend: backend, missionDefaults: defaults())
        container.wallet.defaults.removeObject(forKey: "wallet.botTicket")
        await container.trackMoney(wonBotMatch())
        await container.missions.settle()
        #expect(backend.calls.isEmpty && container.missions.recent.isEmpty)
    }

    @Test("다른 게임의 표는 근거로 쓰지 않는다")
    func 다른_게임의_표() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backend = RecordingMissionBackend()
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeWallet"], missionBackend: backend, missionDefaults: defaults())
        await container.wallet.beginComputerGame(game: "archery", level: .hard)
        await container.trackMoney(wonBotMatch())
        await container.missions.settle()
        #expect(backend.calls.isEmpty)
    }

    @Test("대기실에서 연 컴퓨터 판은 표가 남아 있어도 미션을 세지 않는다")
    func 대기실_컴퓨터_판() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backend = RecordingMissionBackend()
        let arguments = ["-openingNoTimeout", "-noGameCenter", "-fakeRoom", "host", "-fakeWallet"]
        let container = AppContainer(store: store, arguments: arguments, missionBackend: backend, missionDefaults: defaults())
        await until { container.rooms.room != nil }
        // 앞선 메뉴 컴퓨터 판의 표가 지갑에 남아 있다.
        await container.wallet.beginComputerGame(game: "omok", level: .hard)
        let row = MatchRow(id: UUID(), code: "123456", hostUid: FixtureRoomBackend.me, guestUid: FixtureRoomBackend.other, hostName: "나#0001",
                           guestName: "상대#0007", log: try MatchLog.awaitingOpening(playerCount: 2).encoded(), eventCount: 0,
                           status: "playing", totals: nil, roomId: FixtureRoomBackend.roomID)
        let (transport, _) = InMemoryTurnTransport.pair()
        #expect(container.openSupabaseMatch(row, localUid: FixtureRoomBackend.me, transport: transport))
        #expect(container.roomGame == .yacht)
        await container.trackMoney(wonBotMatch())
        await container.missions.settle()
        #expect(backend.calls.isEmpty, "대기실의 컴퓨터 판이 미션을 청구했다")
        container.returnToHub()
    }

    @Test("온라인 판은 판 id를 근거로 청구하고, 관전한 판은 청구하지 않는다")
    func 온라인_판() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backend = RecordingMissionBackend()
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeWallet"], missionBackend: backend, missionDefaults: defaults())
        var log = MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1))
        for x in 0..<5 {
            _ = log.append(.init(x: x, y: 0))
            if x < 4 { _ = log.append(.init(x: x, y: 18)) }
        }
        let id = UUID()
        let (transport, _) = InMemoryTurnTransport.pair()
        let seats: [Participant] = [.human(name: "나"), .remote(playerID: "b", name: "상대")]
        let match = OnlineMatch(game: Omok.self, mode: .online(matchID: id.uuidString), participants: seats, log: log, transport: transport)
        await container.trackMoney(match)
        await container.missions.settle()
        #expect(backend.calls.map(\.mission) == ["omok.easy", "omok.medium", "omok.hard"])
        #expect(backend.calls.allSatisfy { $0.match == id && $0.ticket == nil })
        let watched = OnlineMatch(game: Omok.self, mode: .online(matchID: UUID().uuidString),
                                  participants: [.remote(playerID: "a", name: "A"), .remote(playerID: "b", name: "B")], log: log,
                                  transport: transport, spectating: true)
        await container.trackMoney(watched)
        await container.missions.settle()
        #expect(backend.calls.count == 3)
    }

    @Test("새 판을 열면 앞 판의 달성 표시를 치운다")
    func 새_판() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backend = RecordingMissionBackend()
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeWallet"], missionBackend: backend, missionDefaults: defaults())
        defer { container.returnToHub() }
        container.missions.achieve(["omok.easy"], evidence: .match(UUID()))
        await container.missions.settle()
        #expect(container.missions.recent.count == 1)
        container.returnToMenu()
        #expect(container.missions.recent.count == 1, "메뉴로 나간 것만으로 치우지 않는다")
        container.startOmokLocal(names: ["갑", "을"])
        #expect(container.missions.recent.isEmpty)
    }

    @Test("고정 장면: -fakeMissions는 다섯 개를 받은 목록이고 -fakeMissionAward는 2초 뒤 방금 받은 것이 된다")
    func 고정_장면() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: store, arguments: ["-noGameCenter", "-fakeMissions", "-fakeMissionAward", "omok.hard"],
                                     missionDefaults: defaults())
        container.fixtureAwardDelay = .milliseconds(50)
        #expect(container.missions.isAvailable && container.missions.missions.count == 24)
        await container.missions.refresh()
        #expect(container.missions.done == Set(FixtureMissionBackend.presetDone) && container.missions.doneCount == 5)
        container.showFixtureMissionAward()
        await until { !container.missions.recent.isEmpty }
        #expect(container.missions.recent.map(\.id) == ["omok.hard"] && container.missions.recent.first?.reward == 50_000)
        #expect(container.missions.doneCount == 6)
    }

    @Test("고정 장면: -fakeMissionsSignedOut은 목록만 보이고 받을 수 없다")
    func 로그인_전_장면() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: store, arguments: ["-noGameCenter", "-fakeMissions", "-fakeMissionsSignedOut"],
                                     missionDefaults: defaults())
        await container.missions.refresh()
        #expect(!container.missions.isAvailable && container.missions.missions.count == 24 && container.missions.done.isEmpty)
        container.missions.achieve(["omok.easy"], evidence: .match(UUID()))
        await container.missions.settle()
        #expect(container.missions.recent.isEmpty)
    }

    @Test("고정 판에서는 표가 없어도 컴퓨터 판을 끝내면 방금 받은 것이 생긴다")
    func 고정_판() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        // 고정 지갑 없이 고정 오목 판만 연다(지갑은 운영 서버를 보고 로그인하지 않아 표가 없다).
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeOmokNearWin"],
                                     missionDefaults: defaults())
        defer { container.returnToHub() }
        guard case .playingOmok(let match) = container.status else { Issue.record("오목 판이 아니다: \(container.status)"); return }
        let played = await match.play(.init(x: 4, y: 0))
        #expect(played)
        await until { container.missions.recent.count == 2 }
        #expect(container.missions.recent.map(\.id) == ["omok.easy", "omok.medium"])
    }
}
