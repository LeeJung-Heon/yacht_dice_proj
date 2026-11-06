import Testing
import GameCore
@testable import YachtDice

@Suite("섯다 첫 패로 될 수 있는 족보")
struct SeotdaOutcomeTests {
    @Test("8월 광은 남은 19장으로 12가지 족보가 되고 단계 순이다")
    func 팔월_광의_분포() {
        let got = SeotdaGuide.outcomes(first: .m08Gwang).map { "\($0.step) \($0.name) \($0.count)" }
        #expect(got == ["1 38광땡 1", "2 18광땡 1", "5 8땡 1", "19 갑오 1", "20 8끗 2", "21 7끗 2", "23 5끗 2", "24 4끗 2",
                        "25 3끗 2", "26 2끗 2", "27 1끗 1", "28 망통 2"])
    }

    @Test("스무 장 모두 남은 19장을 빠짐없이 단계 순으로 나누고 두 장 판정과 같다")
    func 스무_장() {
        for first in Seotda.deck {
            let outcomes = SeotdaGuide.outcomes(first: first)
            #expect(outcomes.map(\.count).reduce(0, +) == 19 && outcomes.allSatisfy { $0.count > 0 }, "\(first)")
            #expect(outcomes.map(\.step) == outcomes.map(\.step).sorted(), "\(first)")
            let pairs = Seotda.deck.filter { $0 != first }.map { SeotdaHand.evaluate(first, $0) }
            for outcome in outcomes {
                #expect(pairs.filter { $0.step == outcome.step && $0.name == outcome.name && $0.special == outcome.special }.count == outcome.count)
            }
        }
        #expect(SeotdaGuide.outcomes(first: .m04Yeol).contains { $0.special != nil })
    }

    @Test("판 화면 모형은 내 첫 패로 될 수 있는 족보를 싣는다")
    func 모형() {
        let s = Seotda.start(chips: [200_000, 200_000], ante: 10_000, dealer: 0, clockwise: true, seed: 3)
        let players = [SeotdaSession.Seat(name: "나", avatarStyle: 0, isComputer: false), .init(name: "컴퓨터", avatarStyle: 1, isComputer: true)]
        let model = SeotdaSession.model(s, mySeat: 0, players: players, result: nil)
        let first = try! #require(model.myCards.first)
        #expect(model.firstOutcomes == SeotdaGuide.outcomes(first: first))
    }
}
