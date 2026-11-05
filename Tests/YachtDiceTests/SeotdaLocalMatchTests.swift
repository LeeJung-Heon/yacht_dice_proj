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
    var retried = 0
    /// 이때까지는 서버가 이른 청구로 거절한다고 본다.
    var tooEarlyUntil = Date.distantPast
    func begin(level: BotDifficulty) async { begun.append(level) }
    func finish(won: Bool) async -> Int? {
        finished.append(won)
        return won && Date() >= tooEarlyUntil ? paid : nil
    }
    func retry() async -> Int? {
        retried += 1
        return Date() >= tooEarlyUntil ? paid : nil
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
        return match
    }

    @Test("새 경기는 컴퓨터 수만큼 좌석을 두고 표를 받고 저장한다")
    func 새_경기() async {
        let rewards = FakeSeotdaRewards(), saves = store()
        let match = SeotdaLocalMatch(computers: [.hard, .hard], seed: 11, store: saves, rewards: rewards)
        match.thinking = 0...0
        match.presentationTimeout = .milliseconds(5)
        match.start()
        await match.waitForComputers()
        #expect(match.state.players == 3)
        #expect(match.state.chips.reduce(0, +) + match.state.pot == 60 * man)
        #expect(match.state.ante == man)
        #expect(match.model.seats.map(\.name) == ["나", "컴퓨터 1", "컴퓨터 2"])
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
        #expect(m.result == .init(won: true, reward: 25_000))
        m.didFinishPresenting()
        m.perform(.bet(.check))
        await m.waitForComputers()
        #expect(rewards.finished == [true])
        #expect(saves.load() == nil)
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
        #expect(m.model.events.last == .stoodUp(seat: 0))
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
        #expect(m.result == .init(won: true, reward: 25_000))
        #expect(m.model.result == m.result)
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
        #expect(m.result == .init(won: true, reward: 25_000))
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

    @Test("내 차례가 아니면 내 수를 받지 않는다")
    func 차례() async {
        let s = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 1, clockwise: true, deck: deck([]))
        let m = match(s, levels: [nil, .easy], store: store(), rewards: FakeSeotdaRewards())
        m.perform(.bet(.ttadang))
        #expect(m.state == s)
    }
}
