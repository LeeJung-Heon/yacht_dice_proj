import Foundation
import Testing
import GameCore
import YachtBot
@testable import YachtDice

@MainActor
final class FakeSeotdaRewards: SeotdaRewards {
    var begun: [BotDifficulty] = []
    var finished: [Bool] = []
    var paid = 25_000
    var today = 135_000
    var cap = 500_000
    var retried = 0
    /// 이때까지는 서버가 이른 청구로 거절한다고 본다.
    var tooEarlyUntil = Date.distantPast
    /// 표 받기가 걸리는 시간과, 청구할 때 표를 이미 받았는지.
    var beginDelay: Duration = .zero
    var finishSawBegin: [Bool] = []
    private var reward: BotReward { BotReward(paid: paid, today: today, cap: cap, balance: 0) }
    func begin(level: BotDifficulty) async {
        if beginDelay > .zero { try? await Task.sleep(for: beginDelay) }
        begun.append(level)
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
@Suite("섯다 기기 안 판 세션", .serialized)
struct SeotdaLocalMatchTests {
    private let man = 10_000

    private func store() -> SeotdaSaveStore {
        let defaults = UserDefaults(suiteName: "seotda.test.\(UUID().uuidString)")!
        return SeotdaSaveStore(defaults: defaults)
    }

    private func deck(_ prefix: [HwatuCard]) -> [HwatuCard] { prefix + Seotda.deck.filter { !prefix.contains($0) } }

    private func match(_ state: Seotda.State, levels: [BotDifficulty?], store: SeotdaSaveStore, rewards: FakeSeotdaRewards) -> SeotdaLocalMatch {
        let match = SeotdaLocalMatch(state: state, levels: levels, store: store, rewards: rewards)
        match.thinking = 0...0
        match.presentationTimeout = .milliseconds(5)
        match.minimumClaimAge = 0
        match.retryGap = 0
        return match
    }

    private let fast = OpeningTiming(pick: .seconds(60), choose: .seconds(60), reveal: .zero, tie: .zero,
                                     computerThinking: 0...0, timeoutsEnabled: false)

    /// 판이 열릴 때까지(가위바위보의 비동기 단계가 끝날 때까지) 기다린다.
    private func until(_ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test("새 경기는 컴퓨터 수만큼 좌석을 두고 표를 받고, 가위바위보로 선을 정한 뒤 저장한다")
    func 새_경기() async {
        let rewards = FakeSeotdaRewards(), saves = store()
        let match = SeotdaLocalMatch(computers: [.hard, .hard], seed: 11, store: saves, rewards: rewards,
                                     hands: { _, _ in .scissors }, openingTiming: fast)
        match.thinking = 0...0
        match.presentationTimeout = .milliseconds(5)
        match.start()
        await match.throwHand(.rock)
        await match.chooseDirection(clockwise: true)
        await match.waitForComputers()
        #expect(match.state.players == 3)
        #expect(match.state.chips.reduce(0, +) + match.state.pot == 60 * man)
        #expect(match.state.ante == man)
        #expect(match.model?.seats.map(\.name) == ["나", "컴퓨터 1", "컴퓨터 2"])
        #expect(rewards.begun == [.hard])
        #expect(saves.load()?.state == match.state)
    }

    @Test("컴퓨터는 화면 알림이 없어도 시간 제한 뒤 사람 차례까지 둔다")
    func 컴퓨터는_사람_차례까지_둔다() async {
        let rewards = FakeSeotdaRewards()
        let s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 1, clockwise: true, deck: deck([]))
        let m = match(s, levels: [nil, .normal, .easy], store: store(), rewards: rewards)
        m.start()
        await m.waitForComputers()
        #expect(Seotda.currentSeat(m.state) == 0 || m.result != nil)
    }

    @Test("이어 하기는 같은 상태이고 이긴 경기의 보상은 한 번만 청구한다")
    func 이어하기는_같은_상태이고_보상은_한번() async {
        let rewards = FakeSeotdaRewards(), saves = store()
        let s = Seotda.start(chips: [20 * man, man], ante: man, dealer: 0, clockwise: true,
                             deck: deck([.m10Yeol, .m02Hongdan, .m10Cheongdan, .m08Pi1]))
        let m = match(s, levels: [nil, .easy], store: saves, rewards: rewards)
        m.start()
        m.perform(.bet(.check))
        await m.waitForComputers()
        let resumed = SeotdaLocalMatch(resume: saves, rewards: rewards)
        #expect(resumed?.state == m.state)
        #expect(resumed?.levels == [nil, .easy])
        #expect(resumed?.began == m.began)
        // 컴퓨터는 한도 0이라 체크나 다이뿐이고, 어느 쪽이든 장땡을 든 내가 혼자 남는다.
        while m.result == nil, Seotda.currentSeat(m.state) == 0 {
            m.perform(.bet(.check))
            await m.waitForComputers()
        }
        #expect(m.result?.won == true && m.result?.reward == 25_000)
        m.didFinishPresenting()
        m.perform(.bet(.check))
        await m.waitForComputers()
        #expect(rewards.finished == [true])
        #expect(saves.load() == nil)
    }

    @Test("이어 하기로 연 판은 화면이 마지막 사건 재생을 마친 뒤에 컴퓨터가 둔다")
    func 이어_하기는_재생을_마친_뒤_컴퓨터가_둔다() async {
        var s = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true, deck: deck([]))
        if Seotda.currentSeat(s) == 0 { s = Seotda.apply(.check, to: s) }
        #expect(Seotda.currentSeat(s) == 1 && !s.events.isEmpty)
        let saves = store()
        saves.save(SeotdaSave(state: s, levels: [nil, .easy], began: Date()))
        guard let resumed = SeotdaLocalMatch(resume: saves, rewards: FakeSeotdaRewards()) else { Issue.record("이어 하기 실패"); return }
        resumed.thinking = 0...0
        resumed.presentationTimeout = .seconds(3)
        resumed.start()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(resumed.state == s)
        resumed.didFinishPresenting()
        await until { resumed.state != s }
        #expect(resumed.state != s)
        resumed.stop()
    }

    @Test("사람이 일어나면 컴퓨터가 남아도 경기가 끝나고 진다")
    func 사람이_일어나면_경기가_끝난다() async {
        let rewards = FakeSeotdaRewards(), saves = store()
        var finished: [Bool] = []
        let s = Seotda.start(chips: [man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: deck([.m02Hongdan, .m10Yeol, .m09Yeol, .m08Pi1, .m10Cheongdan, .m09Cheongdan]))
        let m = match(s, levels: [nil, .easy, .easy], store: saves, rewards: rewards)
        m.onFinished = { finished.append($0) }
        m.start()
        while m.result == nil, Seotda.currentSeat(m.state) == 0 {
            m.perform(.bet(.check))
            await m.waitForComputers()
        }
        await m.waitForComputers()
        #expect(m.result == .init(won: false, reward: nil))
        #expect(!m.state.seated[0])
        // 남은 컴퓨터 둘의 다음 판(앤티·나누기)은 화면에 넘기지 않고 내가 일어나는 데서 끝난다.
        #expect(m.model?.events.last == .stoodUp(seat: 0))
        #expect(rewards.finished == [false])
        #expect(finished == [false])
        #expect(saves.load() == nil)
    }

    @Test("셋이서 두 컴퓨터가 모두 일어나 혼자 남으면 이기고 보상을 청구한다")
    func 혼자_남으면_이기고_보상을_청구한다() async {
        let rewards = FakeSeotdaRewards()
        let s = Seotda.start(chips: [20 * man, man, man], ante: man, dealer: 0, clockwise: true,
                             deck: deck([.m10Yeol, .m02Hongdan, .m03Hongdan, .m10Cheongdan, .m08Pi1, .m07Chodan]))
        let m = match(s, levels: [nil, .hard, .hard], store: store(), rewards: rewards)
        m.start()
        while m.result == nil, Seotda.currentSeat(m.state) == 0 {
            m.perform(.bet(.check))
            await m.waitForComputers()
        }
        #expect(Seotda.winner(m.state) == 0)
        #expect(m.result?.won == true && m.result?.reward == 25_000)
        #expect(m.model?.result == m.result)
        #expect(rewards.finished == [true])
    }

    @Test("서버 최소 시간 전에 이기면 그 시간이 지난 뒤 다시 청구해 보상을 보인다")
    func 이른_청구는_최소_시간_뒤에_다시_한다() async {
        let rewards = FakeSeotdaRewards()
        rewards.tooEarlyUntil = Date().addingTimeInterval(0.3)
        let s = Seotda.start(chips: [20 * man, man, man], ante: man, dealer: 0, clockwise: true,
                             deck: deck([.m10Yeol, .m02Hongdan, .m03Hongdan, .m10Cheongdan, .m08Pi1, .m07Chodan]))
        let m = match(s, levels: [nil, .hard, .hard], store: store(), rewards: rewards)
        m.minimumClaimAge = 0.3
        m.start()
        while m.result == nil, Seotda.currentSeat(m.state) == 0 {
            m.perform(.bet(.check))
            await m.waitForComputers()
        }
        await m.waitForComputers()
        #expect(rewards.finished == [true])
        #expect(rewards.retried == 1)
        #expect(m.result?.won == true && m.result?.reward == 25_000)
    }

    /// 컴퓨터 둘이 앤티를 못 내 일어나 내가 혼자 남는 판(첫 판에서 이긴다).
    private func quickWin(_ rewards: FakeSeotdaRewards) -> SeotdaLocalMatch {
        let s = Seotda.start(chips: [20 * man, man, man], ante: man, dealer: 0, clockwise: true,
                             deck: deck([.m10Yeol, .m02Hongdan, .m03Hongdan, .m10Cheongdan, .m08Pi1, .m07Chodan]))
        return match(s, levels: [nil, .hard, .hard], store: store(), rewards: rewards)
    }

    private func playToEnd(_ m: SeotdaLocalMatch) async {
        m.start()
        while m.result == nil, Seotda.currentSeat(m.state) == 0 {
            m.perform(.bet(.check))
            await m.waitForComputers()
        }
    }

    @Test("이른 청구가 거절되면 간격을 두고 몇 번 더 청구한다(표 받기가 늦은 날)")
    func 이른_청구가_거절되면_더_청구한다() async {
        let rewards = FakeSeotdaRewards()
        rewards.tooEarlyUntil = Date().addingTimeInterval(0.5)
        let m = quickWin(rewards)
        m.minimumClaimAge = 0.2
        m.retryGap = 0.2
        await playToEnd(m)
        await m.waitForComputers()
        #expect(m.result?.won == true && rewards.retried >= 2 && m.result?.reward == 25_000)
    }

    @Test("판을 닫아도 이 판의 재청구는 하되 지갑의 마지막 보상으로 올리지 않고 결과도 바꾸지 않는다")
    func 판을_닫아도_재청구는_하되_올리지_않는다() async {
        let rewards = FakeSeotdaRewards()
        rewards.tooEarlyUntil = Date().addingTimeInterval(0.6)
        let m = quickWin(rewards)
        m.minimumClaimAge = 0.8
        m.start()
        while m.result == nil, Seotda.currentSeat(m.state) == 0 {
            m.perform(.bet(.check))
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(m.result?.won == true)
        m.stop()
        await m.waitForComputers()
        #expect(rewards.finished == [true] && rewards.publishes == [false] && m.result?.reward == nil)
    }

    @Test("표를 받기 전에 끝나도 표를 받은 뒤 청구한다")
    func 표를_받은_뒤_청구한다() async {
        let rewards = FakeSeotdaRewards()
        rewards.beginDelay = .milliseconds(150)
        let m = SeotdaLocalMatch(computers: [.normal], seed: 3, store: store(), rewards: rewards, openingTiming: fast)
        m.perform(.leave)
        await m.waitForComputers()
        #expect(rewards.finishSawBegin == [true])
    }

    @Test("하루 상한이 차 0원이면 결과에 오늘 받은 보상과 상한을 싣는다")
    func 상한이_차면_결과에_상한을_싣는다() async {
        let rewards = FakeSeotdaRewards()
        rewards.paid = 0
        rewards.today = 500_000
        let m = quickWin(rewards)
        await playToEnd(m)
        await m.waitForComputers()
        #expect(m.result?.reward == 0 && m.result?.rewardLimit == RewardLimit(today: 500_000, cap: 500_000))
    }

    @Test("나가기는 보상 없이 지고 저장을 지운다")
    func 나가기는_보상_없이_짐() async {
        let rewards = FakeSeotdaRewards(), saves = store()
        var finished: [Bool] = []
        let m = SeotdaLocalMatch(computers: [.easy], seed: 3, store: saves, rewards: rewards)
        m.thinking = 0...0
        m.onFinished = { finished.append($0) }
        m.perform(.leave)
        await m.waitForComputers()
        #expect(rewards.finished == [false])
        #expect(finished == [false])
        #expect(saves.load() == nil)
        #expect(m.result == .init(won: false, reward: nil))
    }

    @Test("이어 하기 카드의 설명은 컴퓨터 수와 단계다")
    func 이어하기_설명() {
        let s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true, deck: deck([]))
        #expect(SeotdaSave(state: s, levels: [nil, .hard, .hard]).subtitle == "컴퓨터 2명 · 어려움")
        #expect(SeotdaSave(state: s, levels: [nil, .easy]).subtitle == "컴퓨터 1명 · 쉬움")
    }

    @Test("컴퓨터가 하나면 두 사람 가위바위보 뒤 이긴 사람이 선을 고른다")
    func 컴퓨터_하나면_가위바위보_뒤_이긴_사람이_선을_고른다() async {
        let saves = store()
        let m = SeotdaLocalMatch(computers: [.easy], seed: 5, store: saves, rewards: FakeSeotdaRewards(),
                                 hands: { _, _ in .scissors }, openingTiming: fast)
        m.thinking = 0...0
        m.presentationTimeout = .milliseconds(5)
        m.start()
        #expect(m.model == nil && m.opening != nil && m.multiOpening == nil)
        m.opening?.pick(.rock)
        await until { m.opening?.choosingHere == true }
        m.opening?.choose(first: false)
        await until { m.model != nil }
        #expect(m.state?.dealer == 1 && m.state?.clockwise == true)
        #expect(saves.load()?.state.dealer == 1)
        m.stop()
    }

    @Test("컴퓨터가 셋이면 여럿 가위바위보로 선과 방향을 정한다")
    func 컴퓨터_셋이면_여럿_가위바위보로_선과_방향을_정한다() async {
        let m = SeotdaLocalMatch(computers: [.easy, .easy, .easy], seed: 9, store: store(), rewards: FakeSeotdaRewards(),
                                 hands: { _, _ in .scissors }, openingTiming: fast)
        m.thinking = 0...0
        m.presentationTimeout = .milliseconds(5)
        m.start()
        #expect(m.model == nil && m.multiOpening != nil && m.opening == nil)
        await m.throwHand(.rock)
        #expect(m.model == nil && m.multiOpening?.canChoose == true)
        await m.chooseDirection(clockwise: false)
        #expect(m.state?.dealer == 0 && m.state?.clockwise == false && m.state?.players == 4)
        m.stop()
    }

    @Test("가위바위보로 선을 정하기 전에는 저장하지 않고, 그 사이 나가면 저장 없이 진다")
    func 가위바위보_전에는_저장하지_않는다() async {
        let saves = store(), rewards = FakeSeotdaRewards()
        let m = SeotdaLocalMatch(computers: [.easy, .easy], seed: 3, store: saves, rewards: rewards,
                                 hands: { _, _ in .scissors }, openingTiming: fast)
        m.start()
        #expect(saves.load() == nil)
        m.perform(.leave)
        await m.waitForComputers()
        #expect(saves.load() == nil && m.result == .init(won: false, reward: nil) && rewards.finished == [false])
    }

    @Test("이어 받은 판을 끝까지 두면 표를 새로 받지 않고 이긴 경기의 보상은 한 번만 청구한다")
    func 이어_받은_판을_끝까지_두면_한_번만_청구한다() async {
        let saves = store(), first = FakeSeotdaRewards(), later = FakeSeotdaRewards()
        let s = Seotda.start(chips: [20 * man, man, man], ante: man, dealer: 0, clockwise: true,
                             deck: deck([.m10Yeol, .m02Hongdan, .m03Hongdan, .m10Cheongdan, .m08Pi1, .m07Chodan]))
        _ = match(s, levels: [nil, .hard, .hard], store: saves, rewards: first)
        let resumed = SeotdaLocalMatch(resume: saves, rewards: later)!
        resumed.thinking = 0...0
        resumed.presentationTimeout = .milliseconds(5)
        resumed.minimumClaimAge = 0
        resumed.start()
        while resumed.result == nil, Seotda.currentSeat(resumed.state) == 0 {
            resumed.perform(.bet(.check))
            await resumed.waitForComputers()
        }
        await resumed.waitForComputers()
        #expect(resumed.result == .init(won: true, reward: 25_000, rewardLimit: RewardLimit(today: 135_000, cap: 500_000)))
        #expect(later.begun.isEmpty && later.finished == [true] && first.finished.isEmpty)
    }

    @Test("표 없이 끝난 경기는 앞선 경기의 보상을 결과에 보이지 않는다")
    func 한_판_더_직후_옛_보상을_보이지_않는다() async {
        let backend = RecordingWalletBackend()
        let wallet = WalletStore(backend: backend, isAccount: { true }, defaults: UserDefaults(suiteName: "seotda.wallet.\(UUID().uuidString)")!)
        let rewards = WalletSeotdaRewards(wallet: wallet)
        await rewards.begin(level: .hard)
        #expect(await rewards.finish(won: true)?.paid == 15_000)
        // 다음 경기는 표를 받지 못했다(로그아웃·통신 실패). 지갑에 남은 앞선 보상을 이번 결과로 보이지 않는다.
        #expect(await rewards.finish(won: true) == nil)
        #expect(await rewards.retry(publish: true) == nil)
    }

    @Test("내 차례가 아니면 내 수를 받지 않는다")
    func 차례() async {
        let s = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 1, clockwise: true, deck: deck([]))
        let m = match(s, levels: [nil, .easy], store: store(), rewards: FakeSeotdaRewards())
        m.perform(.bet(.ttadang))
        #expect(m.state == s)
    }
}
