import Foundation
import Testing
import GameCore
@testable import YachtDice

@MainActor
final class FakeSnakesRewards: SnakesRewards {
    var begun: [Int] = []
    var finished: [Bool] = []
    var paid = 5_000
    var today = 135_000
    var cap = 500_000
    var retried = 0
    /// 이때까지는 서버가 이른 청구로 거절한다고 본다.
    var tooEarlyUntil = Date.distantPast
    /// 표 받기가 걸리는 시간과, 청구할 때 표를 이미 받았는지.
    var beginDelay: Duration = .zero
    var finishSawBegin: [Bool] = []
    private var reward: BotReward { BotReward(paid: paid, today: today, cap: cap, balance: 0) }
    func begin(computers: Int) async {
        if beginDelay > .zero { try? await Task.sleep(for: beginDelay) }
        begun.append(computers)
    }
    func finish(won: Bool) async -> BotReward? {
        finished.append(won)
        finishSawBegin.append(!begun.isEmpty)
        return won && Date() >= tooEarlyUntil ? reward : nil
    }
    /// 재청구마다 지갑의 마지막 보상으로 올리는지(판을 닫은 뒤에는 거짓).
    var publishes: [Bool] = []
    func retry(publish: Bool) async -> BotReward? {
        retried += 1
        publishes.append(publish)
        return Date() >= tooEarlyUntil ? reward : nil
    }
}

@MainActor
@Suite("뱀주사위 기기 안 판 세션", .serialized)
struct SnakesLocalMatchTests {
    private func store() -> SnakesSaveStore {
        SnakesSaveStore(defaults: UserDefaults(suiteName: "snakes.test.\(UUID().uuidString)")!)
    }

    /// 상태의 씨앗 수열에서 처음 굴림들이 이 눈이 되는 씨앗.
    private func seed(for dice: [(Int, Int)]) -> UInt64 {
        var candidate: UInt64 = 1
        while true {
            var rng = candidate
            if dice.allSatisfy({ want in let d = Snakes.dice(&rng); return d.a == want.0 && d.b == want.1 }) { return candidate }
            candidate += 1
        }
    }

    private func table(_ map: Snakes.MapID = .gym, players: Int = 2, positions: [Int], turn: Int, dice: [(Int, Int)]) -> Snakes.State {
        var s = Snakes.start(map: map, players: players, first: 0, clockwise: true, seed: seed(for: dice))
        s.positions = positions
        s.turn = turn
        return s
    }

    private func match(_ s: Snakes.State, introSeen: Bool = true, store: SnakesSaveStore, rewards: FakeSnakesRewards) -> SnakesLocalMatch {
        let m = SnakesLocalMatch(state: s, computers: s.players - 1, map: s.map, introSeen: introSeen, store: store, rewards: rewards)
        m.rollDelay = 0...0
        m.presentationTimeout = .milliseconds(5)
        m.minimumClaimAge = 0
        m.retryGap = 0
        return m
    }

    private let fast = OpeningTiming(pick: .seconds(60), choose: .seconds(60), reveal: .zero, tie: .zero,
                                     computerThinking: 0...0, timeoutsEnabled: false)

    private func until(_ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test("새 경기는 표를 받고 가위바위보로 선을 정한 뒤 모두 1칸에서 판을 연다")
    func 새_경기는_가위바위보_뒤에_판을_연다() async {
        let rewards = FakeSnakesRewards(), saves = store()
        let m = SnakesLocalMatch(computers: 1, map: .ice, seed: 5, store: saves, rewards: rewards, hands: { _, _ in .scissors }, openingTiming: fast)
        m.rollDelay = 0...0
        m.presentationTimeout = .milliseconds(5)
        m.start()
        #expect(m.model == nil && m.opening != nil && m.multiOpening == nil && saves.load() == nil)
        m.opening?.pick(.rock)
        await until { m.opening?.choosingHere == true }
        m.opening?.choose(first: true)
        await until { m.model != nil }
        #expect(m.state?.players == 2 && m.state?.positions == [1, 1] && m.state?.first == 0 && m.state?.map == .ice)
        #expect(m.state?.rolls == 0 && m.model?.showsIntro == true && saves.load()?.state == m.state)
        await m.waitForComputers()
        #expect(rewards.begun == [1])
        m.stop()

        let three = FakeSnakesRewards()
        let g = SnakesLocalMatch(computers: 3, map: .moon, seed: 9, store: store(), rewards: three, hands: { _, _ in .scissors }, openingTiming: fast)
        g.start()
        #expect(g.model == nil && g.multiOpening != nil && g.opening == nil)
        await g.throwHand(.rock)
        await g.chooseDirection(clockwise: false)
        #expect(g.state?.players == 4 && g.state?.first == 0 && g.state?.clockwise == false && g.model?.seats.map(\.name) == ["나", "컴퓨터 1", "컴퓨터 2", "컴퓨터 3"])
        await g.waitForComputers()
        #expect(three.begun == [3])
        g.stop()
    }

    @Test("컴퓨터는 팝업을 닫은 뒤에야 굴리고 내 차례까지 이어 굴린다")
    func 컴퓨터는_팝업을_닫은_뒤_내_차례까지_굴린다() async {
        let saves = store()
        let s = Snakes.start(map: .gym, players: 3, first: 1, clockwise: true, seed: 21)
        let m = match(s, introSeen: false, store: saves, rewards: FakeSnakesRewards())
        m.start()
        await m.waitForComputers()
        #expect(m.state?.rolls == 0 && m.model?.showsIntro == true && m.model?.canRoll == false)
        m.perform(.dismissIntro)
        await m.waitForComputers()
        #expect(m.state.map { Snakes.currentSeat($0) == 0 || $0.winner != nil } == true)
        #expect((m.state?.rolls ?? 0) >= 2 && saves.load()?.introSeen == true && saves.load()?.state == m.state)
    }

    @Test("사람은 자기 차례이고 팝업을 닫았을 때만 굴린다")
    func 사람은_자기_차례에만_굴린다() {
        let theirs = table(positions: [10, 10], turn: 1, dice: [(1, 2)])
        let a = match(theirs, store: store(), rewards: FakeSnakesRewards())
        a.perform(.roll)
        #expect(a.state == theirs)
        let mine = table(positions: [10, 10], turn: 0, dice: [(1, 2)])
        let b = match(mine, introSeen: false, store: store(), rewards: FakeSnakesRewards())
        b.perform(.roll)
        #expect(b.state == mine)
        let c = match(mine, store: store(), rewards: FakeSnakesRewards())
        c.perform(.roll)
        #expect(c.state?.positions[0] == 13 && c.state?.turn == 1 && c.state?.dice == Snakes.Dice(1, 2))
        c.stop()
    }

    @Test("이어 하기는 같은 판·맵·팝업 상태이고 이긴 경기의 보상은 한 번만 청구한다")
    func 이어하기는_같은_판이고_보상은_한번() async {
        let rewards = FakeSnakesRewards(), saves = store()
        let m = match(table(positions: [90, 1], turn: 0, dice: [(2, 2), (3, 3)]), store: saves, rewards: rewards)
        m.perform(.roll)
        #expect(m.state?.turn == 0 && m.state?.positions[0] == 94 && saves.load()?.state == m.state)
        let resumed = SnakesLocalMatch(resume: saves, rewards: rewards)
        #expect(resumed?.state == m.state && resumed?.map == .gym && resumed?.computers == 1)
        #expect(resumed?.introSeen == true && resumed?.began == m.began)
        m.perform(.roll)
        await m.waitForComputers()
        #expect(m.result?.won == true && m.result?.reward == 5_000)
        #expect(m.result?.ranking.first == .init(seat: 0, rank: 1, cell: 100) && m.model?.result == m.result)
        m.perform(.roll)
        await m.waitForComputers()
        #expect(rewards.finished == [true] && saves.load() == nil && rewards.begun.isEmpty)
    }

    @Test("이어 하기로 연 판은 화면이 마지막 굴림 재생을 마친 뒤에 컴퓨터가 굴린다")
    func 이어_하기는_재생을_마친_뒤_컴퓨터가_굴린다() async {
        let rewards = FakeSnakesRewards(), saves = store()
        let m = match(table(positions: [10, 10], turn: 0, dice: [(1, 2), (2, 3)]), store: saves, rewards: rewards)
        m.perform(.roll)
        m.stop()
        let saved = saves.load()?.state
        #expect(saved?.turn == 1 && saved?.events.isEmpty == false)
        guard let resumed = SnakesLocalMatch(resume: saves, rewards: rewards) else { Issue.record("이어 하기 실패"); return }
        resumed.rollDelay = 0...0
        resumed.presentationTimeout = .seconds(3)
        resumed.start()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(resumed.state == saved)
        resumed.didFinishPresenting()
        await until { resumed.state?.rolls != saved?.rolls }
        #expect(resumed.state?.rolls == (saved?.rolls ?? 0) + 1)
        resumed.stop()
    }

    @Test("좌석 수·차례·선·칸·나간 좌석이 맞지 않는 깨진 저장은 이어 하지 않는다")
    func 깨진_저장은_이어_하지_않는다() {
        let good = table(players: 3, positions: [5, 9, 12], turn: 1, dice: [(1, 2)])
        var short = good; short.positions = [5, 9]
        var turn = good; turn.turn = 3
        var first = good; first.first = -1
        var low = good; low.positions = [0, 9, 12]
        var high = good; high.positions = [5, 101, 12]
        var left = good; left.left = [4]
        for broken in [short, turn, first, low, high, left] {
            let saves = store()
            saves.save(SnakesSave(state: broken, introSeen: true, began: Date()))
            #expect(SnakesLocalMatch(resume: saves, rewards: FakeSnakesRewards()) == nil)
        }
        let saves = store()
        saves.save(SnakesSave(state: good, introSeen: true, began: Date()))
        #expect(SnakesLocalMatch(resume: saves, rewards: FakeSnakesRewards()) != nil)
    }

    @Test("시작 팝업은 첫 굴림 전 이어 하기에만 다시 뜬다")
    func 시작_팝업은_첫_굴림_전에만_다시_뜬다() {
        let rewards = FakeSnakesRewards(), saves = store()
        let m = match(Snakes.start(map: .pool, players: 2, first: 0, clockwise: true, seed: 4), introSeen: false, store: saves, rewards: rewards)
        #expect(SnakesLocalMatch(resume: saves, rewards: rewards)?.model?.showsIntro == true)
        m.perform(.dismissIntro)
        #expect(saves.load()?.introSeen == true && m.introSeen)
        #expect(SnakesLocalMatch(resume: saves, rewards: rewards)?.model?.showsIntro == false)
        m.stop()
    }

    @Test("컴퓨터가 먼저 100칸에 닿으면 지고 보상을 받지 않는다")
    func 컴퓨터가_먼저_닿으면_지고_청구하지_않는다() async {
        let rewards = FakeSnakesRewards(), saves = store()
        var finished: [Bool] = []
        let m = match(table(positions: [40, 98], turn: 1, dice: [(1, 1)]), store: saves, rewards: rewards)
        m.onFinished = { finished.append($0) }
        m.start()
        await m.waitForComputers()
        #expect(m.result?.won == false && m.result?.reward == nil && m.result?.ranking.first?.seat == 1)
        #expect(rewards.finished == [false] && finished == [false] && saves.load() == nil)
    }

    @Test("서버 최소 시간 전에 이기면 그 시간이 지난 뒤 다시 청구해 보상을 보인다")
    func 빨리_이겨도_최소_시간_뒤_보상을_보인다() async {
        let rewards = FakeSnakesRewards()
        rewards.tooEarlyUntil = Date().addingTimeInterval(0.3)
        let m = match(table(positions: [98, 1], turn: 0, dice: [(1, 1)]), store: store(), rewards: rewards)
        m.minimumClaimAge = 0.4
        m.perform(.roll)
        await m.waitForComputers()
        #expect(rewards.finished == [true] && rewards.retried == 1 && m.result?.reward == 5_000)
    }

    @Test("이른 청구가 거절되면 간격을 두고 몇 번 더 청구한다(표 받기가 늦은 날)")
    func 이른_청구가_거절되면_더_청구한다() async {
        let rewards = FakeSnakesRewards()
        rewards.tooEarlyUntil = Date().addingTimeInterval(0.5)
        let m = match(table(positions: [98, 1], turn: 0, dice: [(1, 1)]), store: store(), rewards: rewards)
        m.minimumClaimAge = 0.2
        m.retryGap = 0.2
        m.perform(.roll)
        await m.waitForComputers()
        #expect(rewards.retried >= 2 && m.result?.reward == 5_000)
    }

    @Test("판을 닫아도 이 판의 재청구는 하되 지갑의 마지막 보상으로 올리지 않고 결과도 바꾸지 않는다")
    func 판을_닫아도_재청구는_하되_올리지_않는다() async {
        let rewards = FakeSnakesRewards()
        rewards.tooEarlyUntil = Date().addingTimeInterval(0.25)
        let m = match(table(positions: [98, 1], turn: 0, dice: [(1, 1)]), store: store(), rewards: rewards)
        m.minimumClaimAge = 0.3
        m.perform(.roll)
        try? await Task.sleep(for: .milliseconds(50))
        m.stop()
        await m.waitForComputers()
        #expect(rewards.finished == [true] && rewards.publishes == [false] && m.result?.reward == nil)
    }

    @Test("표를 받기 전에 끝나도 표를 받은 뒤 청구한다")
    func 표를_받은_뒤_청구한다() async {
        let rewards = FakeSnakesRewards()
        rewards.beginDelay = .milliseconds(150)
        let m = SnakesLocalMatch(computers: 1, map: .gym, seed: 3, store: store(), rewards: rewards)
        m.perform(.leave)
        await m.waitForComputers()
        #expect(rewards.finishSawBegin == [true])
    }

    @Test("하루 상한이 차 0원이면 결과에 오늘 받은 보상과 상한을 싣는다")
    func 상한이_차면_결과에_상한을_싣는다() async {
        let rewards = FakeSnakesRewards()
        rewards.paid = 0
        rewards.today = 500_000
        let m = match(table(positions: [98, 1], turn: 0, dice: [(1, 1)]), store: store(), rewards: rewards)
        m.perform(.roll)
        await m.waitForComputers()
        #expect(m.result?.reward == 0 && m.result?.rewardLimit == RewardLimit(today: 500_000, cap: 500_000))
    }

    @Test("보상 없는 판(방의 컴퓨터 판)은 이겨도 최소 시간을 기다리지 않고 곧바로 끝난다")
    func 보상_없는_판은_이겨도_기다리지_않고_끝난다() async {
        var finished: [Bool] = []
        let s = table(positions: [98, 1], turn: 0, dice: [(1, 1)])
        let m = SnakesLocalMatch(state: s, computers: 1, map: .gym, introSeen: true, store: store(), rewards: NoSnakesRewards())
        m.minimumClaimAge = 30
        m.onFinished = { finished.append($0) }
        let start = ContinuousClock.now
        m.perform(.roll)
        await m.waitForComputers()
        #expect(finished == [true] && start.duration(to: .now) < .seconds(5) && m.result?.reward == nil && m.result?.won == true)
    }

    @Test("나가기는 보상 없이 지고 저장을 지운다")
    func 나가기는_보상_없이_짐() async {
        let rewards = FakeSnakesRewards(), saves = store()
        var finished: [Bool] = []
        let m = SnakesLocalMatch(computers: 1, map: .gym, seed: 3, store: saves, rewards: rewards)
        m.onFinished = { finished.append($0) }
        m.perform(.leave)
        await m.waitForComputers()
        #expect(rewards.finished == [false] && finished == [false] && saves.load() == nil)
        #expect(m.result == .init(won: false, reward: nil, ranking: []))
    }

    @Test("이어 하기 카드의 설명은 맵 이름과 컴퓨터 수다")
    func 이어하기_설명() {
        let s = Snakes.start(map: .workshop, players: 3, first: 0, clockwise: true, seed: 1)
        #expect(SnakesSave(state: s, introSeen: true).subtitle == "황동 공방 · 컴퓨터 2명")
    }
}
