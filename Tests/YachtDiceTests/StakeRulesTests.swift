import Testing
@testable import YachtDice

@Suite("판돈 규칙")
struct StakeRulesTests {
    @Test("맞고는 점당 1천·5천·1만·5만 원이고 앉으려면 점당 × 20, 묶음은 최대 점당 × 100이다")
    func 맞고() {
        #expect(StakeRules.options(for: .matgo) == [1_000, 5_000, 10_000, 50_000])
        #expect(StakeRules.minimumBalance(for: .matgo, stake: 5_000) == 100_000)
        #expect(StakeRules.maxHold(for: .matgo, stake: 5_000) == 500_000)
        #expect(StakeRules.defaultStake(for: .matgo, available: 150_000) == 5_000)
        #expect(StakeRules.defaultStake(for: .matgo, available: 20_000) == 1_000)
        #expect(StakeRules.defaultStake(for: .matgo, available: 19_000) == nil)
    }

    @Test("섯다는 판돈 1만·2만·5만·10만 원이고 앉으려면 판돈 × 10, 묶음은 최대 판돈 × 50이다")
    func 섯다() {
        #expect(StakeRules.options(for: .seotda) == [10_000, 20_000, 50_000, 100_000])
        #expect(StakeRules.minimumBalance(for: .seotda, stake: 20_000) == 200_000)
        #expect(StakeRules.maxHold(for: .seotda, stake: 20_000) == 1_000_000)
        #expect(StakeRules.defaultStake(for: .seotda, available: 250_000) == 20_000)
        #expect(StakeRules.defaultStake(for: .seotda, available: 1_000_000) == 100_000)
        #expect(StakeRules.defaultStake(for: .seotda, available: 99_000) == nil)
    }

    @Test("뱀주사위는 다른 게임의 판돈 1만·5만·10만·50만 원이고 앉으려면 판돈만큼, 묶음은 판돈 그대로다")
    func 뱀주사위는_기본_판돈을_쓴다() {
        #expect(StakeRules.options(for: .snakes) == [10_000, 50_000, 100_000, 500_000])
        #expect(StakeRules.minimumBalance(for: .snakes, stake: 50_000) == 50_000 && StakeRules.maxHold(for: .snakes, stake: 50_000) == nil)
    }

    @Test("다른 게임은 지금의 판돈 선택지와 판돈만큼의 잔액이다")
    func 다른_게임() {
        for game in GameID.allCases where game != .matgo && game != .seotda {
            #expect(StakeRules.options(for: game) == [10_000, 50_000, 100_000, 500_000])
            #expect(StakeRules.minimumBalance(for: game, stake: 50_000) == 50_000)
            #expect(StakeRules.maxHold(for: game, stake: 50_000) == nil)
            #expect(StakeRules.defaultStake(for: game, available: 70_000) == 50_000)
            #expect(StakeRules.defaultStake(for: game, available: 900_000) == 100_000)
            #expect(StakeRules.defaultStake(for: game, available: 9_000) == nil)
        }
        #expect(StakeRules.minimumBalance(for: nil, stake: 10_000) == 10_000)
    }
}
