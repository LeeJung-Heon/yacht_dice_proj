import Foundation
import Testing
import GameCore
import YachtCore
import DiceTrajectory
@testable import YachtDice

@Suite("온라인 판의 보유금과 판돈") @MainActor
struct OnlineMoneyTests {
    private let man = 10_000

    private func until(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func balances(_ backend: RecordingSeatMoneyBackend, id: UUID = UUID()) -> SeatMoney {
        SeatMoney(matchID: id, backend: backend, minimumInterval: .zero, settleDelays: [.milliseconds(20)])
    }

    private func serverEnd(_ transport: InMemoryTurnTransport, winner: Int) {
        var clock = MatchClock(phase: .play, actors: [], present: [true, true], started: true)
        clock.end = .init(reason: .timeout, winner: winner)
        transport.emitClock(.init(clock: clock, status: "finished", winnerSeat: winner, serverNow: Date(), eventCount: 0, revision: Date(),
                                  endReason: .timeout))
    }

    private let seats: [Participant] = [.human(name: "A"), .remote(playerID: "b", name: "B")]

    @Test("오목 판은 판돈을 들고, 열 때·차례가 바뀔 때·끝난 뒤에 좌석 보유금을 읽는다")
    func 판_세션() async throws {
        let backend = RecordingSeatMoneyBackend()
        let (ta, _) = InMemoryTurnTransport.pair()
        let match = OnlineMatch(game: Omok.self, mode: .online(matchID: "m"), participants: seats, log: MoveLog<Omok>(), transport: ta,
                                stake: 100_000, balances: balances(backend))
        #expect(match.stake == 100_000 && match.seatMoney.isEmpty)
        match.startListening()
        await until { !match.seatMoney.isEmpty }
        #expect(match.seatMoney == [0: 1_250_000, 1: 300_000] && backend.calls.count == 1)
        backend.result = [0: 1_250_000, 1: 250_000]
        let played = await match.play(Omok.Move(x: 7, y: 7))
        #expect(played)
        await until { match.seatMoney[1] == 250_000 }
        #expect(match.seatMoney == [0: 1_250_000, 1: 250_000] && backend.calls.count == 2)
        backend.result = [0: 1_150_000, 1: 350_000]
        serverEnd(ta, winner: 1)
        await until { match.outcome != nil }
        let before = backend.calls.count
        try await Task.sleep(for: .milliseconds(80))
        #expect(backend.calls.count > before || match.seatMoney[1] == 350_000, "끝난 뒤 정산을 기다려 다시 읽지 않았다")
        await until { match.seatMoney[1] == 350_000 }
        #expect(match.seatMoney == [0: 1_150_000, 1: 350_000])
        match.stop()
    }

    @Test("컴퓨터 좌석의 돈은 싣지 않고, 저장소가 없는 판(컴퓨터·같은 기기)은 비어 있다")
    func 컴퓨터_좌석() async throws {
        let backend = RecordingSeatMoneyBackend()
        let (ta, _) = InMemoryTurnTransport.pair()
        let server = OnlineMatch(game: Omok.self, mode: .online(matchID: "m"), participants: [.human(name: "A"), .bot(.normal)],
                                 log: MoveLog<Omok>(), transport: ta, balances: balances(backend))
        server.startListening()
        await until { !server.seatMoney.isEmpty }
        #expect(server.seatMoney == [0: 1_250_000])
        server.stop()
        let local = OnlineMatch(game: Omok.self, mode: .passAndPlay(names: ["갑", "을"]),
                                participants: [.human(name: "갑"), .human(name: "을")], log: MoveLog<Omok>(), transport: nil)
        #expect(local.seatMoney.isEmpty && local.stake == nil)
    }

    @Test("요트 판도 판돈과 좌석 보유금을 든다")
    func 요트() async throws {
        let backend = RecordingSeatMoneyBackend()
        let (ta, _) = InMemoryTurnTransport.pair()
        let session = GameSession(driver: LocalDriver(), stage: DiceStage(library: try TrajectoryLibrary.bundled()),
                                  record: MatchRecord(mode: .online(matchID: "m"), participants: seats, log: MatchLog(playerCount: 2)),
                                  transport: ta, stake: 50_000, balances: balances(backend))
        #expect(session.stake == 50_000 && session.seatMoney.isEmpty)
        session.startListening()
        await until { !session.seatMoney.isEmpty }
        #expect(session.seatMoney == [0: 1_250_000, 1: 300_000])
        session.stop()
        let local = GameSession(driver: LocalDriver(), stage: DiceStage(library: try TrajectoryLibrary.bundled()), log: MatchLog(playerCount: 1))
        #expect(local.seatMoney.isEmpty && local.stake == nil)
    }

    @Test("맞고 모형은 두 좌석의 보유금과 점당을 싣는다")
    func 맞고() async throws {
        let backend = RecordingSeatMoneyBackend()
        let id = UUID()
        let server = InMemoryMatgoServer(state: Matgo.initial(Opening(firstSeat: 0, seed: 5)))
        let (mine, theirs) = InMemoryTurnTransport.pair()
        await server.attach(mine, seat: 0)
        await server.attach(theirs, seat: 1)
        let players = [MatgoSession.Seat(name: "나", avatarStyle: 0, money: nil), MatgoSession.Seat(name: "상대", avatarStyle: 1, money: nil)]
        let match = MatgoOnlineMatch(matchID: id, mySeat: 0, players: players, pointValue: 1_000, needsOpening: false,
                                     transport: mine, backend: await server.backend(seat: 0), pollInterval: .seconds(30),
                                     balances: balances(backend, id: id))
        match.start()
        await until { match.model?.me.money != nil }
        #expect(match.model?.me.money == 1_250_000 && match.model?.opponent.money == 300_000)
        #expect(match.model?.online?.pointValue == 1_000)
        #expect(backend.calls.first == id)
        // 차례가 넘어가면 다시 읽는다.
        backend.result = [0: 1_250_000, 1: 280_000]
        let card = try #require(match.hand.first)
        await match.send(.play(card, shake: false))
        await until { match.model?.opponent.money == 280_000 || match.model?.prompt != MatgoTableModel.Prompt.none }
        match.stop()
    }

    @Test("섯다 모형은 사람 좌석에만 보유금을 싣고 판돈을 든다")
    func 섯다() async throws {
        let backend = RecordingSeatMoneyBackend()
        backend.result = [0: 1_250_000, 1: 999, 2: 85_000]
        let server = InMemorySeotdaServer(chips: [30 * man, 30 * man, 30 * man], ante: man, house: [false, true, false])
        await server.deal(dealer: 0, clockwise: true)
        let (mine, theirs) = InMemoryTurnTransport.pair()
        await server.attach(mine, seat: 0)
        await server.attach(theirs, seat: 2)
        let players = [SeotdaSession.Seat(name: "나", avatarStyle: 0, isComputer: false),
                       SeotdaSession.Seat(name: "컴퓨터", avatarStyle: 1, isComputer: true),
                       SeotdaSession.Seat(name: "하늘", avatarStyle: 2, isComputer: false)]
        let match = SeotdaOnlineMatch(matchID: UUID(), mySeat: 0, players: players, stake: man, held: 30 * man, transport: mine,
                                      backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: false,
                                      pollInterval: .seconds(30), balances: balances(backend))
        match.start()
        await until { match.model?.seats.first?.money != nil }
        let model = try #require(match.model)
        #expect(model.seats.map(\.money) == [1_250_000, nil, 85_000])
        #expect(model.online?.stake == man)
        match.stop()
        // 저장소가 없으면(컴퓨터 대전과 같은 길) 모두 비어 있다.
        let plain = SeotdaOnlineMatch(matchID: UUID(), mySeat: 0, players: players, stake: man, held: 30 * man, transport: mine,
                                      backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: false, pollInterval: .seconds(30))
        plain.start()
        await until { plain.model != nil }
        #expect(plain.model?.seats.allSatisfy { $0.money == nil } == true)
        plain.stop()
    }

    @Test("뱀주사위 모형은 사람 좌석에만 보유금을 싣고 판돈을 든다")
    func 뱀주사위() async throws {
        let backend = RecordingSeatMoneyBackend()
        backend.result = [0: 1_250_000, 1: 999, 2: 85_000]
        let server = InMemorySnakesServer(map: .gym, players: 3, bots: [false, true, false], seed: 7, autoplay: [])
        await server.begin(first: 0, clockwise: true)
        let (mine, theirs) = InMemoryTurnTransport.pair()
        await server.attach(mine, seat: 0)
        await server.attach(theirs, seat: 2)
        let players = [SnakesSession.Seat(name: "나", isComputer: false), SnakesSession.Seat(name: "컴퓨터", isComputer: true),
                       SnakesSession.Seat(name: "하늘", isComputer: false)]
        let match = SnakesOnlineMatch(matchID: UUID(), mySeat: 0, players: players, stake: man, transport: mine,
                                      backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: false,
                                      pollInterval: .seconds(30), balances: balances(backend))
        match.start()
        await until { match.model?.seats.first?.money != nil }
        let model = try #require(match.model)
        #expect(model.seats.map(\.money) == [1_250_000, nil, 85_000])
        #expect(model.online?.stake == man)
        match.stop()
    }

    @Test("보유금만 바뀐 모형은 지난 사건을 다시 재생하지 않는다")
    func 보유금만_바뀌면_재생하지_않는다() async {
        let seotdaTarget = SeotdaFixtureScene.onlineMyTurn.model
        var seotdaCount = 0
        let seotda = SeotdaPlayback(model: seotdaTarget, onSound: { _ in }, onPresented: { seotdaCount += 1 })
        seotda.receive(seotdaTarget, reduced: true, speed: 0)
        await seotda.waitUntilIdle()
        var richer = seotdaTarget
        richer.seats[0].money = 777
        seotda.receive(richer, reduced: true, speed: 0)
        #expect(!seotda.isPlaying && seotda.model.seats[0].money == 777 && seotdaCount == 1)

        let snakesTarget = SnakesFixtureScene.onlineMyTurn.model
        var snakesCount = 0
        let snakes = SnakesPlayback(model: snakesTarget, onSound: { _ in }, onPresented: { snakesCount += 1 })
        snakes.receive(snakesTarget, reduced: true, speed: 0)
        await snakes.waitUntilIdle()
        var paid = snakesTarget
        paid.seats[0].money = 777
        snakes.receive(paid, reduced: true, speed: 0)
        #expect(!snakes.isPlaying && snakes.model.seats[0].money == 777 && snakesCount == 1)
    }

    // MARK: 컨테이너

    private func makeContainer(_ backend: RecordingSeatMoneyBackend, arguments: [String] = []) throws -> (AppContainer, URL) {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "yacht-money-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-openingNoTimeout", "-noGameCenter"] + arguments,
                                     seatMoneyBackend: backend)
        return (container, directory)
    }

    @Test("서버 행으로 연 오목·요트 판은 그 판의 id로 보유금을 읽고 행의 판돈을 든다")
    func 행으로_열기() async throws {
        let backend = RecordingSeatMoneyBackend()
        let (container, directory) = try makeContainer(backend)
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let me = UUID(), them = UUID()
        var omok = MatchRow(id: UUID(), code: "111111", hostUid: me, guestUid: them, hostName: "A", guestName: "B",
                            log: try MoveLog<Omok>().encoded(), eventCount: 0, status: "playing", totals: nil, turnSeat: 0, game: "omok")
        omok.stake = 50_000
        #expect(container.openSupabaseMatch(omok, localUid: me, transport: InMemoryTurnTransport.pair().0))
        guard case .playingOmok(let match) = container.status else { Issue.record("오목이 아니다: \(container.status)"); return }
        #expect(match.stake == 50_000)
        await until { !match.seatMoney.isEmpty }
        #expect(match.seatMoney == [0: 1_250_000, 1: 300_000] && backend.calls == [omok.id])

        var yacht = MatchRow(id: UUID(), code: "222222", hostUid: me, guestUid: them, hostName: "A", guestName: "B",
                             log: try MatchLog.awaitingOpening(playerCount: 2).encoded(), eventCount: 0, status: "playing", totals: nil)
        yacht.stake = 10_000
        #expect(container.openSupabaseMatch(yacht, localUid: me, transport: InMemoryTurnTransport.pair().0))
        guard case .playing(let session) = container.status else { Issue.record("요트가 아니다: \(container.status)"); return }
        #expect(session.stake == 10_000)
        await until { !session.seatMoney.isEmpty }
        #expect(session.seatMoney == [0: 1_250_000, 1: 300_000] && backend.calls.last == yacht.id)
    }

    @Test("컴퓨터 대전과 같은 기기 대전은 보유금을 읽지 않는다")
    func 로컬_판() async throws {
        let backend = RecordingSeatMoneyBackend()
        let (container, directory) = try makeContainer(backend)
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        container.startOmokBot(.easy)
        guard case .playingOmok(let bot) = container.status else { Issue.record("오목이 아니다"); return }
        #expect(bot.seatMoney.isEmpty && bot.stake == nil)
        container.startOmokLocal(names: ["갑", "을"])
        container.startGame(mode: .versusBot(.easy))
        guard case .playing(let session) = container.status else { Issue.record("요트가 아니다"); return }
        #expect(session.seatMoney.isEmpty && session.stake == nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(backend.calls.isEmpty)
    }

    @Test("토너먼트 대진 판도 그 판의 id로 보유금을 읽는다")
    func 대진_판() async throws {
        let backend = RecordingSeatMoneyBackend()
        let (container, directory) = try makeContainer(backend, arguments: ["-fakeRoom", "tournament", "-fakeWallet"])
        defer { container.leaveTournament(); container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let row = try #require(FixtureTournamentBackend.row(FixtureTournamentBackend.semiB, flow: .semifinal))
        #expect(container.openSupabaseMatch(row, localUid: FixtureRoomBackend.me, transport: InMemoryTurnTransport.pair().0))
        guard case .playingArchery(let match) = container.status else { Issue.record("활쏘기가 아니다: \(container.status)"); return }
        await until { !match.seatMoney.isEmpty }
        #expect(backend.calls == [row.id])
        // 대진 판의 머리에는 판돈 대신 모인 돈을 보인다.
        await until { container.tournamentContext(matchID: row.id.uuidString) != nil }
        #expect(container.tournamentContext(matchID: row.id.uuidString)?.pot == 200_000)
    }

    @Test("고정 판(-fake…)은 눈에 띄는 고정 보유금을 쓴다")
    func 고정_판() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "yacht-money-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeWallet"])
        defer { container.returnToHub() }
        container.openFakeMatgoOnline()
        await until { if case .playingMatgoOnline(let match) = container.status { match.model?.me.money != nil } else { false } }
        guard case .playingMatgoOnline(let matgo) = container.status else { Issue.record("맞고가 아니다: \(container.status)"); return }
        #expect(matgo.model?.me.money == FixtureSeatMoneyBackend.money[0] && matgo.model?.opponent.money == FixtureSeatMoneyBackend.money[1])
        container.openFakeSeotdaOnline()
        await until { if case .playingSeotdaOnline(let match) = container.status { match.model?.seats.first?.money != nil } else { false } }
        guard case .playingSeotdaOnline(let seotda) = container.status else { Issue.record("섯다가 아니다: \(container.status)"); return }
        #expect(seotda.model?.seats.map(\.money) == [FixtureSeatMoneyBackend.money[0], nil, FixtureSeatMoneyBackend.money[2], nil])
        container.openFakeSnakesOnline()
        await until { if case .playingSnakesOnline(let match) = container.status { match.model?.seats.first?.money != nil } else { false } }
        guard case .playingSnakesOnline(let snakes) = container.status else { Issue.record("뱀주사위가 아니다: \(container.status)"); return }
        #expect(snakes.model?.seats.map(\.money) == [FixtureSeatMoneyBackend.money[0], nil, FixtureSeatMoneyBackend.money[2], nil])
        // 화면 시안용 고정 모형에도 값이 있다.
        #expect(MatgoFixtureScene.onlineMyTurn.deal.model.me.money != nil && MatgoFixtureScene.onlineMyTurn.deal.model.opponent.money != nil)
    }
}
