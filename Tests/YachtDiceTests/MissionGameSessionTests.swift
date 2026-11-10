import Foundation
import Testing
import GameCore
import YachtBot
@testable import YachtDice

/// 세션이 알린 미션을 차례대로 모은다.
@MainActor
final class MissionLog {
    var reports: [Set<String>] = []
    var all: Set<String> { reports.reduce(into: []) { $0.formUnion($1) } }
}

@MainActor
private func until(_ timeout: Duration = .seconds(3), _ condition: @MainActor () -> Bool) async {
    let deadline = ContinuousClock.now + timeout
    while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
}

@MainActor
@Suite("섯다 판의 미션", .serialized)
struct SeotdaMissionSessionTests {
    private let man = 10_000

    private func saves() -> SeotdaSaveStore { SeotdaSaveStore(defaults: UserDefaults(suiteName: "seotda.missions.\(UUID().uuidString)")!) }
    private func deck(_ prefix: [HwatuCard]) -> [HwatuCard] { prefix + Seotda.deck.filter { !prefix.contains($0) } }

    /// 컴퓨터(좌석 1)가 선이고 둘째 바퀴에서 체크한 뒤 내 차례인 판. 내가 체크하면 공개에서 내 장땡이 이긴다.
    private func beforeShowdown(chips: [Int]) -> Seotda.State {
        var s = Seotda.start(chips: chips, ante: man, dealer: 1, clockwise: true,
                             deck: deck([.m02Hongdan, .m10Yeol, .m08Pi1, .m10Cheongdan]))
        for move in [Seotda.Move.check, .check, .check] { s = Seotda.apply(move, to: s) }
        precondition(Seotda.currentSeat(s) == 0 && s.round == 2 && s.hands[0] == [.m10Yeol, .m10Cheongdan])
        return s
    }

    private func match(_ state: Seotda.State, rewards: FakeSeotdaRewards, log: MissionLog?) -> SeotdaLocalMatch {
        let match = SeotdaLocalMatch(state: state, levels: [nil, .easy], store: saves(), rewards: rewards)
        match.thinking = 0...0
        match.presentationTimeout = .milliseconds(5)
        match.minimumClaimAge = 0
        match.retryGap = 0
        if let log { match.onMissions = { log.reports.append($0) } }
        return match
    }

    @Test("기기 판: 공개에서 땡으로 이긴 손을 그 자리에서 알린다")
    func 공개_승() async {
        let log = MissionLog()
        let m = match(beforeShowdown(chips: [20 * man, 20 * man]), rewards: FakeSeotdaRewards(), log: log)
        m.perform(.bet(.check))
        #expect(log.reports == [["seotda.easy", "seotda.medium"]])
        #expect(m.result == nil, "경기는 이어진다")
        m.stop()
    }

    @Test("기기 판: 한 손에서 앤티의 스무 배를 따면 어려움도 알린다")
    func 큰_판() async {
        var s = beforeShowdown(chips: [20 * man, 20 * man])
        // 두 사람이 10만 원씩 낸 판돈 20만 원.
        s.bets = [10 * man, 10 * man]; s.chips = [10 * man, 10 * man]; s.pot = 20 * man
        let log = MissionLog()
        let m = match(s, rewards: FakeSeotdaRewards(), log: log)
        m.perform(.bet(.check))
        #expect(log.reports == [["seotda.easy", "seotda.medium", "seotda.hard"]])
        m.stop()
    }

    @Test("기기 판: 마지막 손에서 이룬 미션은 컴퓨터 보상 청구가 표를 지우기 전에 알린다")
    func 마지막_손() async {
        let rewards = FakeSeotdaRewards()
        let log = MissionLog()
        // 컴퓨터는 앤티를 내면 판 칩이 떨어져, 이 손을 지면 일어나고 경기가 끝난다.
        let m = match(beforeShowdown(chips: [20 * man, man]), rewards: rewards, log: nil)
        var finishedBefore: [Bool] = []
        m.onMissions = { ids in
            log.reports.append(ids)
            finishedBefore.append(!rewards.finished.isEmpty)
        }
        m.perform(.bet(.check))
        await m.waitForComputers()
        #expect(m.result?.won == true && rewards.finished == [true])
        #expect(log.reports == [["seotda.easy", "seotda.medium"]] && finishedBefore == [false])
    }

    @Test("기기 판: 미션을 잇지 않은 판(방의 컴퓨터 판)은 알리지 않고 그대로 돈다")
    func 잇지_않은_판() async {
        let m = match(beforeShowdown(chips: [20 * man, 20 * man]), rewards: FakeSeotdaRewards(), log: nil)
        m.perform(.bet(.check))
        #expect(m.state.handNumber == 2)
        m.stop()
    }

    private let players = [SeotdaSession.Seat(name: "나", avatarStyle: 0, isComputer: false),
                           SeotdaSession.Seat(name: "하늘", avatarStyle: 1, isComputer: false)]

    @Test("온라인 판: 새 상태의 사건에서 이긴 손을 알리고, 같은 상태를 다시 읽어도 두 번 알리지 않는다")
    func 온라인() async throws {
        let server = InMemorySeotdaServer(chips: [30 * man, 30 * man], ante: man, house: [false, false])
        await server.deal(dealer: 1, clockwise: true, deck: deck([.m02Hongdan, .m10Yeol, .m08Pi1, .m10Cheongdan]))
        let (mine, theirs) = InMemoryTurnTransport.pair()
        await server.attach(mine, seat: 0)
        await server.attach(theirs, seat: 1)
        let match = SeotdaOnlineMatch(matchID: UUID(), mySeat: 0, players: players, stake: man, held: 30 * man, transport: mine,
                                      backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: false,
                                      pollInterval: .seconds(30))
        let log = MissionLog()
        match.onMissions = { log.reports.append($0) }
        match.start()
        await until { match.model != nil }
        #expect(log.reports.isEmpty)
        // 상대(선) 체크 → 나 체크 → 둘째 장 → 상대 체크 → 나 체크 → 공개.
        _ = try await server.move(seat: 1, revision: await server.revision, move: .check)
        await until { match.currentSeat == 0 }
        await match.perform(.bet(.check))
        _ = try await server.move(seat: 1, revision: await server.revision, move: .check)
        await until { match.currentSeat == 0 && match.model?.round == 2 }
        await match.perform(.bet(.check))
        #expect(log.reports == [["seotda.easy", "seotda.medium"]])
        match.refresh()
        try await Task.sleep(for: .milliseconds(100))
        #expect(log.reports.count == 1)
        match.stop()
    }
}

@MainActor
@Suite("뱀주사위 판의 미션", .serialized)
struct SnakesMissionSessionTests {
    private func saves() -> SnakesSaveStore { SnakesSaveStore(defaults: UserDefaults(suiteName: "snakes.missions.\(UUID().uuidString)")!) }

    /// 상태의 씨앗 수열에서 처음 굴림들이 이 눈이 되는 씨앗.
    private func seed(for dice: [(Int, Int)]) -> UInt64 {
        var candidate: UInt64 = 1
        while true {
            var rng = candidate
            if dice.allSatisfy({ want in let d = Snakes.dice(&rng); return d.a == want.0 && d.b == want.1 }) { return candidate }
            candidate += 1
        }
    }

    private func table(positions: [Int], turn: Int = 0, dice: [(Int, Int)]) -> Snakes.State {
        var s = Snakes.start(map: .gym, players: positions.count, first: 0, clockwise: true, seed: seed(for: dice))
        s.positions = positions
        s.turn = turn
        return s
    }

    private func tune(_ m: SnakesLocalMatch, log: MissionLog?) -> SnakesLocalMatch {
        m.rollDelay = 0...0
        m.presentationTimeout = .milliseconds(5)
        m.minimumClaimAge = 0
        m.retryGap = 0
        if let log { m.onMissions = { log.reports.append($0) } }
        return m
    }

    private func match(_ s: Snakes.State, store: SnakesSaveStore, rewards: FakeSnakesRewards = FakeSnakesRewards(),
                       log: MissionLog?) -> SnakesLocalMatch {
        tune(SnakesLocalMatch(state: s, computers: s.players - 1, map: s.map, introSeen: true, store: store, rewards: rewards), log: log)
    }

    @Test("기기 판: 오르는 길을 탄 굴림에서 쉬움을 알린다")
    func 오름() {
        let log = MissionLog()
        // 체육관: 1 → 6(2+3)에서 27칸으로 오른다.
        let m = match(table(positions: [1, 1], dice: [(2, 3)]), store: saves(), log: log)
        m.perform(.roll)
        #expect(m.state?.positions[0] == 27 && log.reports == [["snakes.easy"]])
        m.stop()
    }

    @Test("기기 판: 직전 더블은 이어 하기 저장에 남아, 다시 연 판에서 더블을 굴리면 보통이다")
    func 더블은_이어_하기에_남는다() {
        let store = saves(), log = MissionLog()
        // 10 → 14(2+2) → 20(3+3): 길이 없는 칸이다.
        let m = match(table(positions: [10, 10], dice: [(2, 2), (3, 3)]), store: store, log: log)
        m.perform(.roll)
        #expect(log.reports.isEmpty && store.load()?.missions?.lastDouble == true)
        m.stop()
        let resumedLog = MissionLog()
        guard let resumed = SnakesLocalMatch(resume: store, rewards: FakeSnakesRewards()) else { Issue.record("이어 하기 실패"); return }
        _ = tune(resumed, log: resumedLog)
        resumed.perform(.roll)
        #expect(resumed.state?.positions[0] == 20 && resumedLog.reports == [["snakes.medium"]])
        resumed.stop()
    }

    @Test("기기 판: 내려가는 길 없이 100칸에 닿으면 컴퓨터 보상 청구 전에 어려움을 알린다")
    func 어려움() async {
        let rewards = FakeSnakesRewards(), log = MissionLog()
        let m = match(table(positions: [95, 1], dice: [(2, 3)]), store: saves(), rewards: rewards, log: nil)
        var finishedBefore: [Bool] = []
        m.onMissions = { ids in
            log.reports.append(ids)
            finishedBefore.append(!rewards.finished.isEmpty)
        }
        m.perform(.roll)
        await m.waitForComputers()
        #expect(m.result?.won == true && rewards.finished == [true])
        #expect(log.reports == [["snakes.hard"]] && finishedBefore == [false])
    }

    @Test("기기 판: 내려간 기록은 이어 하기 저장에 남아, 다시 연 판에서 이겨도 어려움이 아니다")
    func 내려감은_이어_하기에_남는다() async {
        let store = saves()
        // 27 → 30(1+2)에서 9칸으로 내려간다. 상대는 3(1+2)을 굴리고, 내 다음 굴림은 5(2+3)다.
        let m = match(table(positions: [27, 1], dice: [(1, 2), (1, 2), (2, 3)]), store: store, log: MissionLog())
        m.perform(.roll)
        await m.waitForComputers()
        m.stop()
        guard var saved = store.load() else { Issue.record("저장이 없다"); return }
        #expect(saved.state.positions[0] == 9 && saved.missions?.descended == true && saved.state.turn == 0)
        // 저장된 판에서 내 말만 95칸으로 옮긴다(기록은 그대로다).
        saved.state.positions[0] = 95
        store.save(saved)
        let log = MissionLog()
        guard let resumed = SnakesLocalMatch(resume: store, rewards: FakeSnakesRewards()) else { Issue.record("이어 하기 실패"); return }
        _ = tune(resumed, log: log)
        resumed.perform(.roll)
        await resumed.waitForComputers()
        #expect(resumed.result?.won == true && log.reports.isEmpty)
    }

    @Test("기기 판: 기록이 없는 예전 저장도 읽히고, 굴림이 있던 판은 어려움을 주지 않는다")
    func 예전_저장() async throws {
        let defaults = UserDefaults(suiteName: "snakes.missions.\(UUID().uuidString)")!
        let store = SnakesSaveStore(defaults: defaults)
        var state = table(positions: [1, 1], dice: [(2, 3)])
        state.rolls = 6
        // 예전 앱이 쓴 저장: `missions` 키가 없다.
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(SnakesSave(state: state, introSeen: true, began: Date()))) as? [String: Any])
        json["missions"] = nil
        defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: "snakes.saved")
        let saved = try #require(store.load())
        #expect(saved.missions == nil && saved.state == state)
        let log = MissionLog()
        let resumed = try #require(SnakesLocalMatch(resume: store, rewards: FakeSnakesRewards()))
        _ = tune(resumed, log: log)
        resumed.perform(.roll)
        // 오르는 길은 그 굴림만 보면 되므로 받는다.
        #expect(log.reports == [["snakes.easy"]])
        #expect(store.load()?.missions?.unbroken == false)
        resumed.stop()

        var last = table(positions: [95, 1], dice: [(2, 3)])
        last.rolls = 6
        json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(SnakesSave(state: last, introSeen: true, began: Date()))) as? [String: Any])
        json["missions"] = nil
        defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: "snakes.saved")
        let winLog = MissionLog()
        let winner = try #require(SnakesLocalMatch(resume: store, rewards: FakeSnakesRewards()))
        _ = tune(winner, log: winLog)
        winner.perform(.roll)
        await winner.waitForComputers()
        #expect(winner.result?.won == true && winLog.reports.isEmpty)
    }

    @Test("기기 판: 표 받기가 늦으면 표를 받은 뒤에 알린다")
    func 늦은_표() async {
        let rewards = FakeSnakesRewards(), log = MissionLog()
        rewards.beginDelay = .milliseconds(300)
        let fast = OpeningTiming(pick: .seconds(60), choose: .seconds(60), reveal: .zero, tie: .zero,
                                 computerThinking: 0...0, timeoutsEnabled: false)
        let m = SnakesLocalMatch(computers: 1, map: .gym, seed: seed(for: [(2, 3)]), store: saves(), rewards: rewards,
                                 hands: { _, _ in .scissors }, openingTiming: fast)
        var begunBefore: [Bool] = []
        _ = tune(m, log: nil)
        m.onMissions = { ids in
            log.reports.append(ids)
            begunBefore.append(!rewards.begun.isEmpty)
        }
        m.start()
        m.opening?.pick(.rock)
        await until { m.opening?.choosingHere == true }
        m.opening?.choose(first: true)
        await until { m.model != nil }
        m.perform(.dismissIntro)
        m.perform(.roll)
        #expect(m.state?.positions[0] == 27)
        #expect(log.reports.isEmpty && rewards.begun.isEmpty, "표를 받기 전에 알렸다")
        await until { !log.reports.isEmpty }
        #expect(log.reports == [["snakes.easy"]] && begunBefore == [true])
        m.stop()
    }

    private let pair = [SnakesSession.Seat(name: "나", isComputer: false), SnakesSession.Seat(name: "하늘", isComputer: false)]

    private func session(_ server: InMemorySnakesServer, log: MissionLog) async -> SnakesOnlineMatch {
        let (mine, theirs) = InMemoryTurnTransport.pair()
        await server.attach(mine, seat: 0)
        await server.attach(theirs, seat: 1)
        let match = SnakesOnlineMatch(matchID: UUID(), mySeat: 0, players: pair, stake: 10_000, transport: mine,
                                      backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: false,
                                      pollInterval: .seconds(30))
        match.onMissions = { log.reports.append($0) }
        match.start()
        await until { match.model != nil }
        await match.perform(.dismissIntro)
        return match
    }

    @Test("온라인 판: 굴림 0부터 받은 판에서 내려가는 길 없이 이기면 어려움이다")
    func 온라인_처음부터() async {
        let server = InMemorySnakesServer(map: .gym, players: 2, bots: nil, seed: seed(for: [(2, 3)]))
        await server.begin(first: 0, clockwise: true)
        // 판을 연 상태에서 내 말만 95칸에 둔다(굴림은 아직 없다).
        var start = await server.state!
        start.positions[0] = 95
        await server.replace(start, revisionJump: 1)
        let log = MissionLog()
        let match = await session(server, log: log)
        await match.perform(.roll)
        #expect(match.view?.winner == 0 && log.reports == [["snakes.hard"]])
        match.stop()
    }

    @Test("온라인 판: 도중에 다시 연 판은 이겨도 어려움을 주지 않고, 오르는 길은 그대로 알린다")
    func 온라인_다시_연_판() async {
        let server = InMemorySnakesServer(map: .gym, players: 2, bots: nil, seed: 1)
        await server.begin(first: 0, clockwise: true)
        // 굴림 넷이 지나간 판: 내 차례이고 다음 눈은 5(2+3)다.
        var late = await server.state!
        late.rolls = 4
        late.positions = [1, 20]
        late.rng = seed(for: [(2, 3), (1, 2), (2, 3)])
        late.events = [.rolled(seat: 1, dice: Snakes.Dice(1, 2)), .walked(seat: 1, path: [18, 19, 20]), .turn(seat: 0)]
        await server.replace(late, revisionJump: 4)
        let log = MissionLog()
        let match = await session(server, log: log)
        await match.perform(.roll)
        #expect(match.view?.positions[0] == 27 && log.reports == [["snakes.easy"]])
        // 상대가 굴린 뒤 내 말을 95칸에 두고 굴려 이긴다.
        _ = try? await server.roll(seat: 1, revision: await server.revision)
        var near = await server.state!
        near.positions[0] = 95
        near.events = [.turn(seat: 0)]
        await server.replace(near, revisionJump: 1)
        await until { match.view?.positions[0] == 95 }
        await match.perform(.roll)
        #expect(match.view?.winner == 0 && log.reports == [["snakes.easy"]])
        match.stop()
    }
}

@MainActor
@Suite("온라인 맞고 판의 미션")
struct MatgoMissionSessionTests {
    private let players = [MatgoSession.Seat(name: "나", avatarStyle: 0, money: nil), MatgoSession.Seat(name: "상대", avatarStyle: 1, money: nil)]
    private let sevenPoints: [HwatuCard] = [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m01Hongdan, .m02Hongdan, .m03Hongdan]
    private let tenPi: [HwatuCard] = [.m01Pi1, .m01Pi2, .m02Pi1, .m02Pi2, .m03Pi1, .m03Pi2, .m04Pi1, .m04Pi2, .m05Pi1, .m05Pi2]
    private let safe: [HwatuCard] = [.m12Gwang, .m06Pi1, .m06Pi2, .m07Pi1, .m07Pi2, .m08Pi1, .m08Pi2, .m09Pi1, .m09Pi2]

    /// 내가(좌석 0) 7점과 피 열 장을 먹은 판. `finished`면 내가 1고 뒤 스톱해 이긴 판이다.
    private func table(finished: Bool, winner: Int = 0) -> Matgo.State {
        var s = Matgo.State(dealer: 0, hands: [[], []], floor: [], deck: [], rng: 1)
        s.captured = [sevenPoints + tenPi, safe]
        s.goCount = [1, 0]
        if finished { s.phase = .finished(winner: winner, chongtong: false) }
        return s
    }

    private func session(_ state: Matgo.State, log: MissionLog) async -> (MatgoOnlineMatch, InMemoryMatgoServer, InMemoryTurnTransport) {
        let server = InMemoryMatgoServer(state: state)
        let (mine, theirs) = InMemoryTurnTransport.pair()
        await server.attach(mine, seat: 0)
        await server.attach(theirs, seat: 1)
        let match = MatgoOnlineMatch(matchID: UUID(), mySeat: 0, players: players, pointValue: 1_000, needsOpening: false,
                                     transport: mine, backend: await server.backend(seat: 0), pollInterval: .seconds(30))
        match.onMissions = { log.reports.append($0) }
        match.start()
        return (match, server, mine)
    }

    private func serverEnd(_ transport: InMemoryTurnTransport, winner: Int) {
        var clock = MatchClock(phase: .play, actors: [], present: [true, true], started: true)
        clock.end = .init(reason: .timeout, winner: winner)
        transport.emitClock(.init(clock: clock, status: "finished", winnerSeat: winner, serverNow: Date(), eventCount: 0, revision: Date(),
                                  endReason: .timeout))
    }

    @Test("끝난 view를 받으면 한 번 판정해 알린다")
    func 끝난_판() async {
        let log = MissionLog()
        let (match, server, _) = await session(table(finished: false), log: log)
        await until { match.view != nil }
        #expect(log.reports.isEmpty)
        await server.replace(table(finished: true), revisionJump: 1)
        await until { match.isFinished }
        #expect(log.reports == [["matgo.easy", "matgo.medium"]])
        match.refresh()
        try? await Task.sleep(for: .milliseconds(80))
        #expect(log.reports.count == 1)
        match.stop()
    }

    @Test("내가 진 판은 피 미션만 알린다")
    func 진_판() async {
        let log = MissionLog()
        let (match, server, _) = await session(table(finished: false), log: log)
        await until { match.view != nil }
        await server.replace(table(finished: true, winner: 1), revisionJump: 1)
        await until { match.isFinished }
        #expect(log.reports == [["matgo.easy"]])
        match.stop()
    }

    @Test("서버가 끝낸 판은 상대가 나가 이겼어도 이겨야 하는 미션을 주지 않는다")
    func 서버가_끝낸_판() async {
        let log = MissionLog()
        let (match, _, transport) = await session(table(finished: false), log: log)
        await until { match.view != nil }
        serverEnd(transport, winner: 0)
        await until { match.isFinished }
        #expect(match.model?.result?.points == MatgoOnlineMatch.leavePoints)
        #expect(log.reports == [["matgo.easy"]])
        match.stop()
    }

    @Test("내가 시간을 넘기거나 나가 진 판은 아무것도 알리지 않는다")
    func 내가_나간_판() async {
        let log = MissionLog()
        let (match, _, transport) = await session(table(finished: false), log: log)
        await until { match.view != nil }
        serverEnd(transport, winner: 1)
        await until { match.isFinished }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(log.reports.isEmpty)
        match.stop()
    }
}
