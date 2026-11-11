import Testing
@testable import YachtDice

@Suite("판돈 규칙")
struct StakeRulesTests {
    @Test("맞고는 점당 1천·5천·1만·5만 원이고 앉으려면 한 판 최대 금액인 점당 × 100이 있어야 한다")
    func 맞고() {
        #expect(StakeRules.options(for: .matgo) == [1_000, 5_000, 10_000, 50_000])
        #expect(StakeRules.minimumBalance(for: .matgo, stake: 5_000) == 500_000)
        #expect(StakeRules.maxHold(for: .matgo, stake: 5_000) == 500_000)
        #expect(StakeRules.defaultStake(for: .matgo, available: 600_000) == 5_000)
        #expect(StakeRules.defaultStake(for: .matgo, available: 499_000) == 1_000)
        #expect(StakeRules.defaultStake(for: .matgo, available: 100_000) == 1_000)
        #expect(StakeRules.defaultStake(for: .matgo, available: 99_000) == nil)
    }

    @Test("섯다는 판돈 1만·2만·5만·10만 원이고 앉으려면 한 판 최대 금액인 판돈 × 50이 있어야 한다")
    func 섯다() {
        #expect(StakeRules.options(for: .seotda) == [10_000, 20_000, 50_000, 100_000])
        #expect(StakeRules.minimumBalance(for: .seotda, stake: 20_000) == 1_000_000)
        #expect(StakeRules.maxHold(for: .seotda, stake: 20_000) == 1_000_000)
        #expect(StakeRules.defaultStake(for: .seotda, available: 1_200_000) == 20_000)
        #expect(StakeRules.defaultStake(for: .seotda, available: 5_000_000) == 100_000)
        #expect(StakeRules.defaultStake(for: .seotda, available: 499_000) == nil)
    }

    @Test("앉는 기준은 맞고·섯다에서 한 판에 묶이는 최대 금액과 같다")
    func 기준은_최대_묶음과_같다() {
        for game in [GameID.matgo, .seotda] {
            for stake in StakeRules.options(for: game) {
                #expect(StakeRules.minimumBalance(for: game, stake: stake) == StakeRules.maxHold(for: game, stake: stake))
            }
        }
    }

    @Test("고를 수 있는 판돈이 하나도 없으면 가장 낮은 판돈에 필요한 돈을 알려 주고, 하나라도 있으면 nil이다")
    func 모자란_돈() {
        #expect(StakeRules.shortfall(for: .matgo, available: 99_000) == 100_000)
        #expect(StakeRules.shortfall(for: .matgo, available: 100_000) == nil)
        #expect(StakeRules.shortfall(for: .seotda, available: 0) == 500_000)
        #expect(StakeRules.shortfall(for: .seotda, available: 500_000) == nil)
        #expect(StakeRules.shortfall(for: .yacht, available: 9_999) == 10_000)
        #expect(StakeRules.shortfall(for: .snakes, available: 10_000) == nil)
    }

    @Test("판돈 글자: 맞고는 점당과 최대, 섯다는 판돈과 최대, 그 밖은 판돈만 적는다")
    func 판돈_글자() {
        #expect(StakeRules.label(for: .matgo, stake: 1_000) == "점당 1,000원 · 최대 10만 원")
        #expect(StakeRules.label(for: .seotda, stake: 10_000) == "판돈 1만 원 · 최대 50만 원")
        for game in GameID.allCases where game != .matgo && game != .seotda {
            #expect(StakeRules.label(for: game, stake: 100_000) == "판돈 10만 원")
        }
        #expect(StakeRules.label(for: nil, stake: 50_000) == "판돈 5만 원")
        // 대기실·로비가 읽는 글자와 같은 금액을 같은 순서로 적는다.
        #expect(MatgoStakeLabel.reading(5_000) == StakeRules.label(for: .matgo, stake: 5_000).replacingOccurrences(of: " ·", with: ","))
        #expect(SeotdaStakeLabel.reading(20_000) == StakeRules.label(for: .seotda, stake: 20_000).replacingOccurrences(of: " ·", with: ","))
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
