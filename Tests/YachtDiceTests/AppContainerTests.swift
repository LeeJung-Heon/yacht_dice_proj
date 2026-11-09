import Testing
import Foundation
import SwiftUI
import UIKit
import GameCore
import YachtCore
import YachtBot
@testable import YachtDice

@Suite("앱 컨테이너")
@MainActor
struct AppContainerTests {
    private func finishOpening(_ opening: OpeningSession?) async throws {
        let s = try #require(opening)
        s.pick(.rock); s.acknowledgeHandoff(); s.pick(.scissors)
        let deadline = ContinuousClock.now + .seconds(3)
        while !s.choosingHere, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(s.choosingHere)
        s.choose(first: true)
    }

    @Test("활쏘기 컴퓨터 판은 씨앗을 저장하고 첫 발 전에도 이어할 수 있다")
    func 활쏘기_컴퓨터() throws {
        let (container, dir) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: dir) }
        container.startArcheryBot(.easy)
        guard case .playingArchery(let match) = container.status else { Issue.record("활쏘기가 아니다"); return }
        #expect(container.currentGame == .archery)
        #expect(match.log.needsOpening && match.opening != nil && !match.isLocalTurn)
        #expect(match.state.firstSeat == 0)
        #expect(match.participants == [.human(name: "나"), .bot(.easy)])
        let saved = try #require(MatchStore(directory: dir).load())
        #expect(saved.game == "archery")
        container.returnToMenu()
        container.resumeSavedGame()
        guard case .playingArchery(let resumed) = container.status else { Issue.record("이어하기 실패"); return }
        #expect(resumed.state == match.state)
        #expect(resumed !== match && resumed.opening?.thrown == [false, false])
    }

    @Test("활쏘기 로컬 판은 한 발 뒤 점수와 차례를 복원한다")
    func 활쏘기_로컬() async throws {
        let (container, dir) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: dir) }
        container.startArcheryLocal(names: ["갑", "을"])
        guard case .playingArchery(let match) = container.status else { Issue.record("활쏘기가 아니다"); return }
        try await finishOpening(match.opening)
        let ok = await match.play(.shoot(.init(yaw: 0, pitch: 800, power: 450, holdMillis: 1000)))
        #expect(ok)
        container.returnToMenu()
        container.resumeSavedGame()
        guard case .playingArchery(let resumed) = container.status else { Issue.record("이어하기 실패"); return }
        #expect(resumed.state == match.state)
        #expect(resumed.state.turnIndex == 1)
        #expect(resumed.state.shotsTaken(by: 0) == 1)
    }


    @Test func 이전_3인_판은_가위바위보_없이_좌석_0이_굴린다() async throws {
        let (store, dir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = try MatchLog.decoded(from: Data(#"{"formatVersion":1,"playerCount":3,"events":[]}"#.utf8))
        let mode = GameMode.passAndPlay(names: ["A", "B", "C"])
        try store.save(MatchRecord(mode: mode, participants: mode.participants, log: log))
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter"])
        defer { container.returnToHub() }
        container.resumeSavedGame()
        guard case .playing(let session) = container.status else { Issue.record("이어하기 실패"); return }
        session.reduceMotion = true
        #expect(session.opening == nil && session.currentSeat == 0 && session.participants.count == 3)
        await session.send(.roll)
        #expect(session.record.log.events.count == 1 && session.visibleState.currentPlayer == 0)
        #expect(store.load()?.log.rulesVersion == 1)
    }

    @Test(arguments: [3, 4]) func 이전_여럿_판을_완주한_뒤_새_게임은_2인이다(count: Int) async throws {
        let (store, dir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let names = Array(["A", "B", "C", "D"].prefix(count))
        let mode = GameMode.passAndPlay(names: names)
        let data = try JSONSerialization.data(withJSONObject: ["formatVersion": 1, "playerCount": count, "events": []])
        var log = try MatchLog.decoded(from: data)
        for _ in 0..<(count * 12 - 1) {
            let category = try #require(log.state.scorecards[log.state.currentPlayer].openCategories.first)
            log.append(.rolled([1, 1, 1, 1, 1]))
            log.append(.committed(category, category.score([1, 1, 1, 1, 1])))
            log.append(.turnAdvanced)
        }
        try store.save(MatchRecord(mode: mode, participants: mode.participants, log: log))
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter"])
        defer { container.returnToHub() }
        container.resumeSavedGame()
        guard case .playing(let session) = container.status else { Issue.record("이어하기 실패"); return }
        session.reduceMotion = true
        #expect(session.opening == nil && session.participants.count == count)
        await session.send(.roll)
        await session.send(.commit(try #require(session.visibleState.scorecards[count - 1].openCategories.first)))
        #expect(session.visibleState.phase == .finished)
        session.startNewGame()
        #expect(session.participants == [.human(name: "A"), .human(name: "B")])
        #expect(session.record.mode == .passAndPlay(names: ["A", "B"]))
        #expect(session.record.log.playerCount == 2 && session.opening != nil && session.currentSeat == nil)
    }

    private func makeStore() throws -> (MatchStore, URL) {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "yacht-container-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (MatchStore(directory: directory), directory)
    }

    @Test("대기실에서 연 컴퓨터 판은 지갑 표를 받지 않고 메뉴로 나가면 같은 대기실로 돌아온다")
    func 대기실_컴퓨터_판() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeRoom", "host", "-fakeWallet"])
        container.wallet.defaults.removeObject(forKey: "wallet.botTicket")
        await container.rooms.resume(FixtureRoomBackend.roomID)
        try await Task.sleep(for: .seconds(1.7)) // 고정 상대가 준비 완료가 될 때까지
        await container.rooms.refreshRoom()
        try await container.startRoom()
        guard case .playing = container.status else { Issue.record("판이 열리지 않았다: \(container.status)"); return }
        try await Task.sleep(for: .milliseconds(200))
        #expect(container.wallet.defaults.data(forKey: "wallet.botTicket") == nil, "대기실 컴퓨터 판이 보상 표를 받았다")
        container.returnToMenu()
        guard case .room(.yacht) = container.status else { Issue.record("대기실로 돌아오지 않았다: \(container.status)"); return }
        let deadline = ContinuousClock.now + .seconds(2)
        while container.rooms.room?.status != "waiting", ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(container.rooms.room?.status == "waiting")
        #expect(container.savedRecord == nil && store.load() == nil, "대기실 컴퓨터 판이 메뉴의 이어하기로 남았다")
    }

    /// 고정 대기실(-fakeRoom host)의 사람끼리 요트 판 행. 방 꼬리표가 붙어 있다.
    private func roomMatchRow(guest: UUID? = FixtureRoomBackend.other) throws -> MatchRow {
        MatchRow(id: UUID(), code: "123456", hostUid: FixtureRoomBackend.me, guestUid: guest, hostName: "나#0001",
                 guestName: guest == nil ? nil : "상대#0007", log: try MatchLog.awaitingOpening(playerCount: 2).encoded(), eventCount: 0,
                 status: guest == nil ? "waiting" : "playing", totals: nil, roomId: FixtureRoomBackend.roomID)
    }

    private func fixtureRoomContainer(_ extra: [String] = [], scenario: String = "host") async throws -> (AppContainer, URL) {
        let (store, directory) = try makeStore()
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeRoom", scenario, "-fakeWallet"] + extra)
        let deadline = ContinuousClock.now + .seconds(2)
        while container.rooms.room == nil, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        return (container, directory)
    }

    @Test("방에서 열린 사람끼리 판은 메뉴로 나가면 같은 대기실로 가고, 판을 열지 못하면 대기실 표시가 남지 않는다")
    func 대기실_사람끼리_판() async throws {
        let (container, directory) = try await fixtureRoomContainer()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (transport, _) = InMemoryTurnTransport.pair()
        #expect(!container.openSupabaseMatch(try roomMatchRow(guest: nil), localUid: FixtureRoomBackend.me, transport: transport))
        #expect(container.roomGame == nil, "열지 못한 판이 대기실 표시를 남겼다")
        #expect(container.openSupabaseMatch(try roomMatchRow(), localUid: FixtureRoomBackend.me, transport: transport))
        #expect(container.roomGame == .yacht)
        container.returnToMenu()
        guard case .room(.yacht) = container.status else { Issue.record("대기실로 돌아오지 않았다: \(container.status)"); return }
    }

    @Test("진행 중인 온라인 판에서는 초대를 수락하지 못하고 판이 그대로다")
    func 판_도중_초대_수락() async throws {
        let (container, directory) = try await fixtureRoomContainer(["-fakeInvite"])
        defer { try? FileManager.default.removeItem(at: directory) }
        let (transport, _) = InMemoryTurnTransport.pair()
        #expect(container.openSupabaseMatch(try roomMatchRow(), localUid: FixtureRoomBackend.me, transport: transport))
        await container.rooms.loadInvites()
        let invite = try #require(container.rooms.invites.first)
        await #expect(throws: SupabaseService.ServiceError.matchInProgress) { try await container.respondInvite(invite, accept: true) }
        guard case .playing = container.status else { Issue.record("판이 접혔다: \(container.status)"); return }
    }

    @Test("대기실에서 나와 컴퓨터 셋이면 네 명의 로컬 판을 열고 보상 표 없이 같은 대기실로 돌아온다")
    func 대기실_혼자와_컴퓨터_셋() async throws {
        let (container, directory) = try await fixtureRoomContainer(scenario: "solo4")
        defer { try? FileManager.default.removeItem(at: directory) }
        container.wallet.defaults.removeObject(forKey: "wallet.botTicket")
        try await container.startRoom()
        guard case .playing(let session) = container.status else { Issue.record("판이 열리지 않았다: \(container.status)"); return }
        #expect(session.record.participants.count == 4)
        #expect(session.record.participants.filter(\.isHuman).count == 1)
        #expect(!session.record.log.needsOpening, "로컬 다인 판은 선공이 정해진 채 시작한다")
        try await Task.sleep(for: .milliseconds(200))
        #expect(container.wallet.defaults.data(forKey: "wallet.botTicket") == nil)
        container.returnToMenu()
        guard case .room(.yacht) = container.status else { Issue.record("대기실로 돌아오지 않았다: \(container.status)"); return }
    }

    @Test("사람 여럿의 4인 방은 방장이 시작하면 같은 대기실에 매인 4좌석 온라인 판을 연다")
    func 대기실_사람_여럿_4인() async throws {
        let (container, directory) = try await fixtureRoomContainer(scenario: "host4")
        defer { try? FileManager.default.removeItem(at: directory) }
        try await container.startRoom()
        guard case .playing(let session) = container.status else { Issue.record("판이 열리지 않았다: \(container.status)"); return }
        #expect(session.record.participants.count == 4)
        #expect(session.record.log.needsOpening, "여럿 가위바위보로 선공을 정해야 한다")
        guard case .online = session.record.mode else { Issue.record("온라인 판이 아니다"); return }
        #expect(container.roomGame == .yacht)
    }

    /// 토너먼트 대진 판 행. 손님 좌석이 컴퓨터면 `guestUid`가 비고 `guestBot`에 단계가 있다.
    private func bracketRow<G: Game>(_ game: G.Type, host: UUID, guest: UUID?, bot: String? = nil, bracket: Int) throws -> MatchRow {
        var row = MatchRow(id: UUID(), code: "123456", hostUid: host, guestUid: guest, hostName: "A#0001",
                           guestName: bot == nil ? "B#0002" : "컴퓨터 (보통)", log: try MoveLog<G>.awaitingOpening().encoded(),
                           eventCount: 0, status: "playing", totals: nil, game: G.id)
        row.guestBot = bot; row.tournamentId = UUID(); row.bracketGame = bracket
        return row
    }

    @Test func 컴퓨터_좌석_행을_열면_컴퓨터가_붙은_서버_판이다() throws {
        let (container, dir) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: dir) }
        let me = UUID()
        let row = try bracketRow(Omok.self, host: me, guest: nil, bot: "normal", bracket: 0)
        let (transport, _) = InMemoryTurnTransport.pair()
        #expect(container.openSupabaseMatch(row, localUid: me, transport: transport))
        guard case .playingOmok(let match) = container.status else { Issue.record("오목이 아니다: \(container.status)"); return }
        #expect(match.participants == [.human(name: "A#0001"), .bot(.normal)])
        #expect(match.mode == .online(matchID: row.id.uuidString) && !match.isSpectating && match.localSeat == 0)
        #expect(match.opening != nil, "사람은 서버 가위바위보에 손을 낸다")
    }

    @Test func 토너먼트_관전자는_자리_없이_결승을_연다() throws {
        let (container, dir) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: dir) }
        let a = UUID(), b = UUID(), me = UUID()
        let row = try bracketRow(Archery.self, host: a, guest: b, bracket: 2)
        let (transport, _) = InMemoryTurnTransport.pair()
        #expect(!container.openSupabaseMatch(row, localUid: me, transport: transport), "자리가 없는 사람은 대국자로 열지 못한다")
        #expect(container.openSupabaseMatch(row, localUid: me, transport: transport, spectating: true))
        guard case .playingArchery(let match) = container.status else { Issue.record("활쏘기가 아니다: \(container.status)"); return }
        #expect(match.isSpectating && match.localSeat == nil && match.opening == nil)
        #expect(match.participants == [.remote(playerID: a.uuidString, name: "A#0001"), .remote(playerID: b.uuidString, name: "B#0002")])
        // 컴퓨터가 결승에 오르면 컴퓨터 좌석도 관전자에게는 원격 좌석이다.
        let botFinal = try bracketRow(Archery.self, host: a, guest: nil, bot: "normal", bracket: 2)
        #expect(container.openSupabaseMatch(botFinal, localUid: me, transport: transport, spectating: true))
        guard case .playingArchery(let botMatch) = container.status else { Issue.record("활쏘기가 아니다: \(container.status)"); return }
        #expect(botMatch.participants == [.remote(playerID: a.uuidString, name: "A#0001"), .remote(playerID: "bot-1", name: "컴퓨터 (보통)")])
        #expect(botMatch.isSpectating)
    }

    // MARK: 토너먼트 흐름 (고정 대기실 -fakeRoom tournament + 고정 토너먼트)

    private typealias T = FixtureTournamentBackend

    /// 고정 토너먼트 대기실의 빈 좌석 3에 컴퓨터를 앉히고 방장이 시작한다.
    private func startedTournament(_ extra: [String] = []) async throws -> (AppContainer, URL) {
        let (container, directory) = try await fixtureRoomContainer(extra, scenario: "tournament")
        try await container.rooms.addBot(level: "normal")
        try await container.startRoom()
        return (container, directory)
    }

    private func wait(_ timeout: Duration = .seconds(3), _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// 서버가 판을 끝냈다는 시계를 흘린다.
    private func serverEnd(_ transport: InMemoryTurnTransport, winner: Int) {
        var clock = MatchClock(phase: .play, actors: [], present: [true, true], started: true)
        clock.end = .init(reason: .timeout, winner: winner)
        transport.emitClock(.init(clock: clock, status: "finished", winnerSeat: winner, serverNow: Date(), eventCount: 0, revision: Date(),
                                  endReason: .timeout))
    }

    /// 서버가 사람 좌석과 첫 로그의 규칙 버전이 달라 토너먼트 시작을 거절하면, 상대 한 명이 아니라 모두에게 업데이트를 묻는다.
    @Test func 토너먼트_시작이_규칙_버전으로_거절되면_모두_업데이트하라고_알린다() async throws {
        func room(capacity: Int) -> RoomState {
            let seats = (0..<capacity).map { seat in
                RoomSeat(seat: seat, uid: seat == 0 ? FixtureRoomBackend.me : UUID(), nickname: "사람", tag: seat + 1, avatarStyle: nil,
                         botLevel: nil, ready: true, present: true, wins: 0, games: 0)
            }
            return RoomState(id: UUID(), game: "archery", title: "넷이서", capacity: capacity, stake: 10_000, locked: false,
                             status: "waiting", hostUid: FixtureRoomBackend.me, currentMatch: nil, seats: seats)
        }
        for (capacity, expected) in [(4, SupabaseService.ServiceError.tournamentVersionMismatch), (2, .rulesVersionMismatch)] {
            let backend = RecordingRoomBackend(state: room(capacity: capacity))
            backend.startError = SupabaseService.ServiceError.rulesVersionMismatch
            let (store, directory) = try makeStore()
            defer { try? FileManager.default.removeItem(at: directory) }
            let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeWallet"], roomBackend: backend)
            await container.rooms.resume(backend.current.id)
            await #expect(throws: expected) { try await container.startRoom() }
        }
        #expect(SupabaseService.ServiceError.tournamentVersionMismatch.errorDescription == "모두 같은 버전으로 업데이트해야 토너먼트를 시작할 수 있다")
    }

    /// 내 대진 판 행을 읽지 못하면 짧은 간격으로 몇 번 다시 읽고, 그래도 안 되면 토너먼트 화면이 "판으로" 단추를 보인다.
    @Test func 내_대진_판을_읽지_못하면_다시_읽고_그래도_안_되면_판으로_단추를_보인다() async throws {
        let (container, directory) = try await startedTournament(["-fakeTournamentMatchFailures", "5"])
        defer { container.leaveTournament(); try? FileManager.default.removeItem(at: directory) }
        container.tournamentMatchRetryInterval = .milliseconds(20)
        #expect(container.tournamentMatchRetries == 3)
        #expect(await container.openTournamentMatch(T.semiB, spectating: false) == false)
        #expect(container.tournamentMatchUnavailable == T.semiB)
        guard case .tournament(.archery) = container.status else { Issue.record("토너먼트 화면을 떠났다: \(container.status)"); return }
        // "판으로"를 누르면 다시 읽는다. 고정 서버는 다섯 번 실패한 뒤 판을 준다.
        #expect(await container.openTournamentMatch(T.semiB, spectating: false))
        #expect(container.tournamentMatchUnavailable == nil)
        guard case .playingArchery = container.status else { Issue.record("판이 열리지 않았다: \(container.status)"); return }
    }

    @Test func 토너먼트_시작_응답이면_토너먼트_화면으로_간다() async throws {
        let (container, directory) = try await startedTournament()
        defer { container.leaveTournament(); try? FileManager.default.removeItem(at: directory) }
        guard case .tournament(.archery) = container.status else { Issue.record("토너먼트 화면이 아니다: \(container.status)"); return }
        #expect(container.currentGame == .archery)
        #expect(container.tournament?.id == T.tournamentID && container.tournament?.step == .drawing)
        #expect(container.rooms.room?.currentTournament == T.tournamentID)
    }

    @Test func 토너먼트_판이_끝나고_메뉴로_가면_토너먼트_화면으로_돌아온다() async throws {
        let (container, directory) = try await startedTournament(["-fakeMatchMoney", "win"])
        defer { container.leaveTournament(); try? FileManager.default.removeItem(at: directory) }
        let (transport, _) = InMemoryTurnTransport.pair()
        let row = try #require(T.row(T.semiB, flow: .semifinal))
        #expect(container.openSupabaseMatch(row, localUid: FixtureRoomBackend.me, transport: transport))
        guard case .playingArchery(let match) = container.status else { Issue.record("활쏘기가 아니다: \(container.status)"); return }
        #expect(container.tournamentContext(matchID: row.id.uuidString) == .init(stage: .semifinalB, pot: 200_000, spectating: false))
        #expect(container.tournamentMatchInProgress)
        serverEnd(transport, winner: 0)
        await wait { match.outcome != nil }
        #expect(!container.tournamentMatchInProgress)
        await wait { container.wallet.money[row.id] != nil }
        #expect(container.wallet.money[row.id] != nil, "대국자의 대진 판은 결과를 보고한다")
        container.returnToMenu()
        guard case .tournament(.archery) = container.status else { Issue.record("토너먼트 화면으로 오지 않았다: \(container.status)"); return }
        try await Task.sleep(for: .milliseconds(100))
        #expect(transport.leaveCount == 0, "끝난 판을 기권했다")
        // 세션이 아직 그 판을 가리켜도 다시 열지 않는다.
        #expect(await container.openTournamentMatch(row.id, spectating: false) == false)
        guard case .tournament = container.status else { Issue.record("끝난 판을 다시 열었다: \(container.status)"); return }
    }

    @Test func 토너먼트_판_도중_메뉴로_가면_기권하고_토너먼트_화면으로_간다() async throws {
        let (container, directory) = try await startedTournament()
        defer { container.leaveTournament(); try? FileManager.default.removeItem(at: directory) }
        let (transport, _) = InMemoryTurnTransport.pair()
        #expect(container.openSupabaseMatch(try #require(T.row(T.semiB, flow: .semifinal)), localUid: FixtureRoomBackend.me, transport: transport))
        container.returnToMenu()
        guard case .tournament(.archery) = container.status else { Issue.record("토너먼트 화면으로 오지 않았다: \(container.status)"); return }
        await wait { transport.leaveCount == 1 }
        #expect(transport.leaveCount == 1)
    }

    @Test func 관전자가_메뉴로_가면_대기실로_간다() async throws {
        let (container, directory) = try await startedTournament(["-fakeTournamentFlow", "eliminated"])
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(container.tournament?.step == .drawing)
        container.tournament?.finishDraw()
        #expect(container.tournament?.step == .eliminated(winner: 1))
        container.tournament?.watchFinal()
        container.tournament?.finishAdvance()
        #expect(container.tournament?.step == .watching(T.finalID))
        #expect(await container.openTournamentMatch(T.finalID, spectating: true))
        guard case .playingArchery(let match) = container.status else { Issue.record("결승이 열리지 않았다: \(container.status)"); return }
        #expect(match.isSpectating && container.tournamentContext(matchID: T.finalID.uuidString)?.spectating == true)
        #expect(!container.tournamentMatchInProgress)
        container.returnToMenu()
        guard case .room(.archery) = container.status else { Issue.record("대기실로 오지 않았다: \(container.status)"); return }
    }

    @Test func 토너먼트_중인_방에서는_컴퓨터_판_끝내기를_부르지_않는다() async throws {
        let (container, directory) = try await startedTournament(["-fakeTournamentFlow", "eliminated"])
        defer { try? FileManager.default.removeItem(at: directory) }
        let (transport, _) = InMemoryTurnTransport.pair()
        #expect(container.openSupabaseMatch(try #require(T.row(T.finalID, flow: .eliminated)), localUid: FixtureRoomBackend.me,
                                            transport: transport, spectating: true))
        container.returnToMenu()
        try await Task.sleep(for: .milliseconds(300))
        await container.rooms.refreshRoom()
        // 고정 방의 컴퓨터 판 끝내기는 방을 대기로 되돌린다. 토너먼트 중인 방은 그대로 진행 중이어야 한다.
        #expect(container.rooms.room?.status == "playing" && container.rooms.room?.currentTournament == T.tournamentID)
    }

    @Test func 관전자는_돈_보고를_하지_않는다() async throws {
        let (container, directory) = try await startedTournament(["-fakeTournamentFlow", "eliminated", "-fakeMatchMoney", "win"])
        defer { container.leaveTournament(); try? FileManager.default.removeItem(at: directory) }
        let (transport, _) = InMemoryTurnTransport.pair()
        #expect(container.openSupabaseMatch(try #require(T.row(T.finalID, flow: .eliminated)), localUid: FixtureRoomBackend.me,
                                            transport: transport, spectating: true))
        guard case .playingArchery(let match) = container.status else { Issue.record("결승이 열리지 않았다: \(container.status)"); return }
        serverEnd(transport, winner: 1)
        await wait { match.outcome != nil }
        try await Task.sleep(for: .milliseconds(300))
        #expect(container.wallet.money[T.finalID] == nil, "관전자가 남의 판 결과를 보고했다")
    }

    @Test func 토너먼트_행을_알림으로_열면_세션을_붙여_머리띠를_준다() async throws {
        let (container, directory) = try await fixtureRoomContainer(["-fakeTournamentFlow", "final"], scenario: "tournament")
        defer { container.leaveTournament(); try? FileManager.default.removeItem(at: directory) }
        #expect(container.tournament == nil)
        let row = try #require(T.row(T.finalID, flow: .final))
        let (transport, _) = InMemoryTurnTransport.pair()
        #expect(container.openSupabaseMatch(row, localUid: FixtureRoomBackend.me, transport: transport))
        #expect(container.tournament?.id == row.tournamentId)
        await wait { container.tournamentContext(matchID: row.id.uuidString) != nil }
        #expect(container.tournamentContext(matchID: row.id.uuidString) == .init(stage: .final, pot: 200_000, spectating: false))
        #expect(container.tournament?.step != .drawing, "알림으로 연 판에 추첨을 보였다")
        // 알림으로 연 판도 메뉴로 가면 대기실이 아니라 토너먼트 화면으로 간다.
        container.returnToMenu()
        guard case .tournament(.archery) = container.status else { Issue.record("토너먼트 화면으로 오지 않았다: \(container.status)"); return }
    }

    @Test func 토너먼트에_남아_있으면_초대를_수락하지_못한다() async throws {
        let (container, directory) = try await startedTournament(["-fakeInvite"])
        defer { container.leaveTournament(); try? FileManager.default.removeItem(at: directory) }
        #expect(container.tournament?.isStillIn == true)
        await container.rooms.loadInvites()
        let invite = try #require(container.rooms.invites.first)
        await #expect(throws: SupabaseService.ServiceError.matchInProgress) { try await container.respondInvite(invite, accept: true) }
        guard case .tournament = container.status else { Issue.record("토너먼트를 접었다: \(container.status)"); return }
    }

    @Test("4인 방장이 시작하면 앱이 보낸 첫 로그를 담은 실제 4좌석 시작 행으로 판을 연다")
    func 대기실_4인_시작은_앱이_보낸_로그로_실제_행을_연다() async throws {
        // samples/start4.json의 행. 서버는 앱이 보낸 첫 로그를 그대로 행에 담는다.
        guard case .match(let sample) = try JSONDecoder().decode(RoomStartResponse.self, from: Data(GroupMatchSampleTests.start4.utf8))
        else { Issue.record("시작 응답이 판이 아니다"); return }
        let host = sample.hostUid
        let seats = sample.groupSeats.map { seat in
            RoomSeat(seat: seat.seat, uid: seat.uid, nickname: seat.bot == nil ? "사람" : nil, tag: seat.bot == nil ? seat.seat + 1 : nil,
                     avatarStyle: nil, botLevel: seat.bot, ready: true, present: true, wins: 0, games: 0)
        }
        let room = RoomState(id: try #require(sample.roomId), game: "yacht", title: "넷이서", capacity: 4, stake: 10_000, locked: false,
                             status: "waiting", hostUid: host, currentMatch: nil, seats: seats)
        let backend = RecordingRoomBackend(state: room)
        backend.echoRow = sample
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeWallet"], roomBackend: backend)
        await container.rooms.resume(room.id)
        try await container.startRoom()
        let sent = try #require(backend.startedLogs.last, "시작하면서 첫 로그를 보내지 않았다")
        var row = sample
        row.log = try JSONEncoder().encode(sent)
        let log = try #require(row.yachtLog(), "앱이 보낸 첫 로그를 읽을 수 없다")
        #expect(log.playerCount == 4, "4인 방의 첫 로그가 \(log.playerCount)인용이다")
        let hub = try InMemoryGroupHub(log: log, opening: row.opening)
        #expect(container.openSupabaseMatch(row, localUid: host, transport: hub.transport(seat: 0)))
        guard case .playing(let session) = container.status else { Issue.record("판이 열리지 않았다: \(container.status)"); return }
        #expect(session.participants.count == 4 && session.participants[3] == .bot(.normal))
        #expect(session.record.log.needsOpening && session.multiOpening != nil)
        #expect(container.roomGame == .yacht)
    }

    @Test("컴퓨터 보상 표가 한 장이라 섯다와 다른 컴퓨터 판은 새로 열 때 서로의 이어 할 판을 지운다")
    func 섯다와_다른_컴퓨터_판은_서로의_저장을_지운다() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let seotda = SeotdaSaveStore(defaults: UserDefaults(suiteName: "seotda.container.\(UUID().uuidString)")!)
        let container = AppContainer(store: store, seotdaStore: seotda, arguments: ["-openingNoTimeout", "-noGameCenter"])
        defer { container.returnToHub() }
        container.startMatgoBot(.hard)
        container.returnToMenu()
        #expect(store.load()?.game == Matgo.id)
        container.startSeotdaBot(computers: 1, level: .easy)
        #expect(store.load() == nil)
        #expect(container.savedRecord == nil)
        // 섯다는 가위바위보로 선을 정한 뒤부터 저장하므로, 판이 열려 저장된 것과 같은 저장을 둔다.
        let state = Seotda.start(chips: [200_000, 200_000], ante: 10_000, dealer: 0, clockwise: true, seed: 1)
        seotda.save(SeotdaSave(state: state, levels: [nil, .easy]))
        container.returnToMenu()
        #expect(container.savedSeotda != nil)
        container.startMatgoBot(.easy)
        #expect(container.savedSeotda == nil && seotda.load() == nil)
    }

    @Test("컴퓨터 보상 표가 한 장이라 뱀주사위와 다른 컴퓨터 판은 새로 열 때 서로의 이어 할 판을 지운다")
    func 뱀주사위와_다른_컴퓨터_판은_서로의_저장을_지운다() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let seotda = SeotdaSaveStore(defaults: UserDefaults(suiteName: "snakes.container.s.\(UUID().uuidString)")!)
        let snakes = SnakesSaveStore(defaults: UserDefaults(suiteName: "snakes.container.\(UUID().uuidString)")!)
        let container = AppContainer(store: store, seotdaStore: seotda, snakesStore: snakes, arguments: ["-openingNoTimeout", "-noGameCenter"])
        defer { container.returnToHub() }
        let saved = SnakesSave(state: Snakes.start(map: .gym, players: 2, first: 0, clockwise: true, seed: 1), introSeen: true)
        snakes.save(saved)
        container.returnToMenu()
        #expect(container.savedSnakes == saved)
        container.startMatgoBot(.easy)
        #expect(container.savedSnakes == nil && snakes.load() == nil)
        container.returnToMenu()
        #expect(store.load()?.game == Matgo.id)
        seotda.save(SeotdaSave(state: Seotda.start(chips: [200_000, 200_000], ante: 10_000, dealer: 0, clockwise: true, seed: 1), levels: [nil, .easy]))
        container.returnToMenu()
        container.startSnakesBot(computers: 2, map: .map(.ice))
        #expect(store.load() == nil && container.savedRecord == nil && seotda.load() == nil && container.savedSeotda == nil)
        guard case .playingSnakes(let match) = container.status else { Issue.record("뱀주사위가 아니다: \(container.status)"); return }
        #expect(match.computers == 2 && match.map == .ice)
        snakes.save(saved)
        container.returnToMenu()
        #expect(container.savedSnakes != nil)
        container.startSeotdaBot(computers: 1, level: .easy)
        #expect(snakes.load() == nil && container.savedSnakes == nil)
    }

    @Test("판 도중 로비로 갔다가 메뉴로 오면 뱀주사위·섯다 이어 하기 카드가 다시 보인다")
    func 로비에서_메뉴로_오면_이어_하기를_다시_읽는다() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let seotda = SeotdaSaveStore(defaults: UserDefaults(suiteName: "resume.container.s.\(UUID().uuidString)")!)
        let snakes = SnakesSaveStore(defaults: UserDefaults(suiteName: "resume.container.\(UUID().uuidString)")!)
        let container = AppContainer(store: store, seotdaStore: seotda, snakesStore: snakes, arguments: ["-openingNoTimeout", "-noGameCenter"])
        defer { container.returnToHub() }
        container.startSnakesBot(computers: 1, map: .map(.gym))
        #expect(container.savedSnakes == nil)
        // 판이 열려 굴림마다 저장된 것과 같은 저장을 두고, 초대를 받아 로비로 갔다가 로비의 뒤로 단추로 메뉴에 온다.
        let saved = SnakesSave(state: Snakes.start(map: .gym, players: 2, first: 0, clockwise: true, seed: 1), introSeen: true)
        snakes.save(saved)
        container.showLobby(.snakes)
        container.showMenu(.snakes)
        #expect(container.savedSnakes == saved)
        container.startSeotdaBot(computers: 1, level: .easy)
        seotda.save(SeotdaSave(state: Seotda.start(chips: [200_000, 200_000], ante: 10_000, dealer: 0, clockwise: true, seed: 1), levels: [nil, .easy]))
        container.showLobby(.seotda)
        container.returnToHub()
        #expect(container.savedSeotda != nil)
    }

    @Test("뱀주사위 방의 컴퓨터 판은 서버가 정한 맵과 컴퓨터 수로 보상 없이 열고 메뉴의 이어 하기로 남기지 않는다")
    func 뱀주사위_방_컴퓨터_판은_서버가_정한_맵으로_보상_없이_연다() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let snakes = SnakesSaveStore(defaults: UserDefaults(suiteName: "snakes.roombot.\(UUID().uuidString)")!)
        let container = AppContainer(store: store, snakesStore: snakes, arguments: ["-openingNoTimeout", "-noGameCenter"])
        defer { container.returnToHub() }
        container.startRoomSnakesBot(computers: 2, map: .pool)
        guard case .playingSnakes(let match) = container.status else { Issue.record("뱀주사위가 아니다"); return }
        #expect(match.map == .pool && match.computers == 2 && match.rewards is NoSnakesRewards)
        #expect(snakes.load() == nil && container.savedSnakes == nil)
    }

    @Test("무작위 맵은 경기를 만들 때 다섯 맵 가운데 하나로 정하고 판도 그 맵이다")
    func 무작위_맵은_만들_때_정한다() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let snakes = SnakesSaveStore(defaults: UserDefaults(suiteName: "snakes.random.\(UUID().uuidString)")!)
        let container = AppContainer(store: store, snakesStore: snakes,
                                     arguments: ["-openingNoTimeout", "-noGameCenter", "-instantComputer", "-openingComputerHand", "scissors"])
        defer { container.returnToHub() }
        container.startSnakesBot(computers: 1, map: .random)
        guard case .playingSnakes(let match) = container.status else { Issue.record("뱀주사위가 아니다"); return }
        #expect(Snakes.MapID.allCases.contains(match.map))
        match.opening?.pick(.rock)
        let deadline = ContinuousClock.now + .seconds(8)
        while match.opening?.choosingHere != true, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        match.opening?.choose(first: true)
        while match.state == nil, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(match.state?.map == match.map)
    }

    @Test("쓸 수 없는 섯다 저장은 이어 하기를 누르면 메뉴 카드에서 바로 사라진다")
    func 쓸_수_없는_섯다_저장은_이어하기가_사라진다() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let seotda = SeotdaSaveStore(defaults: UserDefaults(suiteName: "seotda.broken.\(UUID().uuidString)")!)
        let state = Seotda.start(chips: [200_000, 200_000], ante: 10_000, dealer: 0, clockwise: true, seed: 1)
        seotda.save(SeotdaSave(state: state, levels: [nil, .easy, .easy]))
        let container = AppContainer(store: store, seotdaStore: seotda, arguments: ["-openingNoTimeout", "-noGameCenter"])
        #expect(container.savedSeotda != nil)
        container.resumeSeotda()
        #expect(container.savedSeotda == nil)
        if case .playingSeotda = container.status { Issue.record("깨진 저장으로 판을 열었다") }
    }

    @Test("섯다 방의 컴퓨터 판은 좌석마다의 단계로 보상 없이 열고 메뉴의 이어 하기로 남기지 않는다")
    func 섯다_방_컴퓨터_판은_좌석마다_단계로_보상_없이_연다() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let seotda = SeotdaSaveStore(defaults: UserDefaults(suiteName: "seotda.room.\(UUID().uuidString)")!)
        let container = AppContainer(store: store, seotdaStore: seotda, arguments: ["-openingNoTimeout", "-noGameCenter"])
        defer { container.returnToHub() }
        container.startRoomSeotdaBot(levels: [.hard, .easy])
        guard case .playingSeotda(let match) = container.status else { Issue.record("섯다가 아니다"); return }
        #expect(match.levels == [nil, .hard, .easy])
        #expect(match.rewards is NoSeotdaRewards)
        #expect(seotda.load() == nil && container.savedSeotda == nil)
    }

    private func makeContainer() throws -> (AppContainer, URL) {
        let (store, directory) = try makeStore()
        return (AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter"]), directory)
    }

    @Test("저장된 판이 없으면 허브에서 시작한다")
    func 허브_시작() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter"])
        guard case .hub = container.status else { Issue.record("허브가 아니다: \(container.status)"); return }
        #expect(container.savedRecord == nil)
    }

    @Test("허브에서 게임을 고르면 그 게임의 메뉴가 열리고 뒤로 가면 허브다")
    func 허브_메뉴() throws {
        let (container, dir) = try makeContainer()
        defer { try? FileManager.default.removeItem(at: dir) }
        guard case .hub = container.status else { Issue.record("허브가 아니다"); return }
        container.showMenu(.omok)
        guard case .menu(.omok) = container.status else { Issue.record("오목 메뉴가 아니다"); return }
        container.returnToHub()
        guard case .hub = container.status else { Issue.record("허브로 돌아오지 않았다"); return }
    }

    @Test("오목 로컬 2인을 시작하면 OnlineMatch가 만들어지고 수를 두면 저장된다")
    func 오목_로컬() async throws {
        let (container, dir) = try makeContainer()
        defer { try? FileManager.default.removeItem(at: dir) }
        container.startOmokLocal(names: ["갑", "을"])
        guard case .playingOmok(let match) = container.status else { Issue.record("오목이 아니다"); return }
        try await finishOpening(match.opening)
        let played = await match.play(Omok.Move(x: 7, y: 7))
        #expect(played)
        let saved = try #require(MatchStore(directory: dir).load())
        #expect(saved.game == "omok" && saved.mode == .passAndPlay(names: ["갑", "을"]))
        container.returnToMenu()
        guard case .menu(.omok) = container.status else { Issue.record("오목 메뉴가 아니다"); return }
        container.resumeSavedGame()
        guard case .playingOmok(let resumed) = container.status else { Issue.record("이어하기 실패"); return }
        #expect(resumed.state.stone(x: 7, y: 7) == 1)
    }

    @Test("이어할 수 없는 오목 저장은 지우고 허브로 돌아간다")
    func 못_이어하는_오목() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        // 같은 자리에 두 번 둔 로그라 재적용에서 거부된다
        let 깨진_로그 = Data(#"{"rulesVersion":2,"moves":[{"x":7,"y":7},{"x":7,"y":7}]}"#.utf8)
        try store.save(MatchRecord(game: Omok.id, mode: .passAndPlay(names: ["갑", "을"]),
                                   participants: [.human(name: "갑"), .human(name: "을")], moveLog: 깨진_로그))
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter"])
        #expect(container.savedRecord != nil, "저장은 읽혀야 한다")
        container.resumeSavedGame()
        guard case .hub = container.status else { Issue.record("허브가 아니다: \(container.status)"); return }
        #expect(container.savedRecord == nil)
        #expect(MatchStore(directory: directory).load() == nil, "죽은 저장이 남아 이어하기 버튼이 계속 뜬다")
    }

    @Test("모드를 고르면 그 모드의 세션이 만들어지고 저장된다")
    func 게임_시작() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter"])
        container.startGame(mode: .versusBot(.easy))
        guard case .playing(let session) = container.status else { Issue.record("게임이 아니다"); return }
        #expect(session.participants == [.human(name: "나"), .bot(.easy)])
        session.reduceMotion = true
        await session.send(.roll)
        #expect(store.load()?.mode == .versusBot(.easy))
    }

    @Test("저장된 판이 있으면 메뉴에 이어하기가 뜨고, 이어하면 그 판이다")
    func 이어하기() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        var record = MatchRecord(mode: .passAndPlay(names: ["A", "B"]))
        record.log.open(.init(firstSeat: 0, seed: 0))
        record.log.append(.rolled([1, 2, 3, 4, 5]))
        try store.save(record)

        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter"])
        #expect(container.savedRecord?.mode == .passAndPlay(names: ["A", "B"]))
        container.resumeSavedGame()
        guard case .playing(let session) = container.status else { Issue.record("게임이 아니다"); return }
        #expect(session.visibleState.dice == [1, 2, 3, 4, 5])
        #expect(session.participants.count == 2)
    }

    @Test("-resetMatch 인자는 저장을 지운다")
    func 리셋_인자() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try store.save(MatchRecord(mode: .solo))
        let container = AppContainer(store: store, arguments: ["-resetMatch"])
        #expect(container.savedRecord == nil)
    }

    @Test("메뉴로 돌아가면 진행 중인 판은 저장된 채 남는다")
    func 메뉴_복귀() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: store, arguments: ["-openingNoTimeout", "-noGameCenter"])
        container.startGame(mode: .solo)
        guard case .playing(let session) = container.status else { Issue.record("게임이 아니다"); return }
        session.reduceMotion = true
        await session.send(.roll)
        container.returnToMenu()
        guard case .menu(.yacht) = container.status else { Issue.record("요트 메뉴가 아니다"); return }
        #expect(container.savedRecord?.log.events.count == 1)
    }

    @Test("컵퐁 로컬 2인을 시작하면 OnlineMatch<CupPong>가 만들어지고 던진 뒤 이어하기가 된다")
    func 컵퐁_로컬() async throws {
        let (container, dir) = try makeContainer()
        defer { try? FileManager.default.removeItem(at: dir) }
        container.startCupPongLocal(names: ["갑", "을"])
        guard case .playingCupPong(let match) = container.status else { Issue.record("컵퐁이 아니다"); return }
        try await finishOpening(match.opening)
        let ok = await match.play(CupPong.Shot(dx: 0, power: 350)); #expect(ok)
        let saved = try #require(MatchStore(directory: dir).load())
        #expect(saved.game == "cuppong")
        container.returnToMenu()
        guard case .menu(.cuppong) = container.status else { Issue.record("컵퐁 메뉴가 아니다"); return }
        container.resumeSavedGame()
        guard case .playingCupPong(let resumed) = container.status else { Issue.record("이어하기 실패"); return }
        #expect(resumed.state.remaining(seat: 1) == 9)
    }

    @Test("알까기 로컬 2인을 시작하면 OnlineMatch<Alkkagi>가 만들어지고 튕긴 뒤 이어하기가 된다")
    func 알까기_로컬() async throws {
        let (container, dir) = try makeContainer()
        defer { try? FileManager.default.removeItem(at: dir) }
        container.startAlkkagiLocal(names: ["갑", "을"])
        guard case .playingAlkkagi(let match) = container.status else { Issue.record("알까기가 아니다"); return }
        try await finishOpening(match.opening)
        // 배치 두 수를 먼저 두어야 튕길 수 있다.
        for seat in 0..<2 { let 배치 = await match.play(.setup(Alkkagi.defaultPlacement(seat: seat))); #expect(배치, "\(seat) 배치") }
        let ok = await match.play(.flick(Alkkagi.Flick(stone: 0, dx: 0, dy: 1000, power: 1000))); #expect(ok)
        let saved = try #require(MatchStore(directory: dir).load())
        #expect(saved.game == "alkkagi" && saved.mode == .passAndPlay(names: ["갑", "을"]))
        container.returnToMenu()
        guard case .menu(.alkkagi) = container.status else { Issue.record("알까기 메뉴가 아니다"); return }
        container.resumeSavedGame()
        guard case .playingAlkkagi(let resumed) = container.status else { Issue.record("이어하기 실패"); return }
        #expect(resumed.state.remaining(seat: 1) == 4)
    }
}

@Suite("앱 루트 화면 수명주기", .serialized)
@MainActor
struct AppRootLifecycleTests {
    @Test("같은 게임의 새 판은 입력 상태를 새로 만들고 이전 훅을 거둔 뒤 새 훅을 단다")
    func 알까기_판을_직접_교체하면_화면을_다시_만든다() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "yacht-root-lifecycle-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-noGameCenter"])
        container.startAlkkagiLocal(names: ["첫 판 흑", "첫 판 백"])
        guard case .playingAlkkagi(let first) = container.status else {
            Issue.record("첫 알까기 판을 열지 못했다")
            return
        }

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: AppRootContent(container: container).environment(\.scenePhase, .active))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previousKeyWindow?.makeKey()
            first.stop()
            if case .playingAlkkagi(let current) = container.status { current.stop() }
        }

        try await waitForUpdates(in: host.view) {
            first.onRemoteMove != nil && first.presentsLocalMoves && rotationInput(in: host.view) != nil
        }
        try #require(first.onRemoteMove != nil, "첫 화면의 task가 실제로 실행되어야 한다")
        try #require(first.presentsLocalMoves, "첫 화면의 onAppear가 실제로 실행되어야 한다")
        let firstInput = try #require(rotationInput(in: host.view))

        // 메뉴나 다른 종류의 화면을 거치지 않아야 같은 SwiftUI 분기의 재사용을 재현한다.
        container.startAlkkagiLocal(names: ["새 판 흑", "새 판 백"])
        guard case .playingAlkkagi(let second) = container.status else {
            Issue.record("새 알까기 판을 열지 못했다")
            return
        }
        try #require(first !== second)
        try await waitForUpdates(in: host.view) {
            second.onRemoteMove != nil && second.presentsLocalMoves && first.onRemoteMove == nil
                && rotationInput(in: host.view) !== firstInput
        }

        #expect(second.onRemoteMove != nil, "새 판의 task가 실행되어 원격 수 재생 훅을 달아야 한다")
        #expect(second.presentsLocalMoves, "새 판의 onAppear가 로컬 수 연출을 켜야 한다")
        #expect(first.onRemoteMove == nil, "이전 화면의 onDisappear가 오래된 재생 훅을 거둬야 한다")
        let secondInput = try #require(rotationInput(in: host.view))
        #expect(secondInput !== firstInput, "진행 중인 터치 상태를 가진 입력면을 새 판에 재사용하면 안 된다")
    }

    /// 알까기 입력면은 두 손가락 회전을 받는 실제 UIView다. 비공개 SwiftUI 상태는 읽지 않는다.
    private func rotationInput(in view: UIView) -> UIView? {
        if view.isMultipleTouchEnabled,
           view.gestureRecognizers?.contains(where: { $0 is UIRotationGestureRecognizer }) == true {
            return view
        }
        for child in view.subviews {
            if let input = rotationInput(in: child) { return input }
        }
        return nil
    }

    private func waitForUpdates(in view: UIView, until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(3)
        repeat {
            view.setNeedsLayout()
            view.layoutIfNeeded()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        } while Date() < deadline
    }
}
