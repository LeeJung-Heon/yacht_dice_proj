import Foundation

/// 게임마다 방장이 고르는 판돈(맞고는 점당)과 그 판돈의 방에 앉는 데 필요한 돈. 서버(`create_room`·`room_take_seat`·
/// `set_ready`·`set_room_stake`·`start_room`)도 같은 값(`stake_minimum`)으로 검사하고, 모자란 사람은 대기실에서 뺀다.
enum StakeRules {
    /// 맞고 밖의 게임이 고르는 판돈.
    static let stakes = [10_000, 50_000, 100_000, 500_000]
    /// 맞고의 점당 금액.
    static let matgoPointValues = [1_000, 5_000, 10_000, 50_000]
    /// 섯다의 판돈(앤티).
    static let seotdaStakes = [10_000, 20_000, 50_000, 100_000]

    static func options(for game: GameID) -> [Int] {
        switch game {
        case .matgo: matgoPointValues
        case .seotda: seotdaStakes
        // 사과 게임은 기기 안 전용이라 판돈이 없다.
        case .apple: []
        default: stakes
        }
    }

    /// 처음 고르는 판돈. 맞고·섯다는 앉을 수 있는(한 판 최대 금액이 쓸 수 있는 돈 안인) 가장 큰 값이고, 다른 게임은 쓸 수 있는 것 중
    /// 10만 원 이하에서 가장 큰 값이다. 고를 수 있는 값이 없으면 nil이다.
    static func defaultStake(for game: GameID, available: Int) -> Int? {
        guard game == .matgo || game == .seotda else { return options(for: game).filter { $0 <= min(available, 100_000) }.last }
        return options(for: game).filter { minimumBalance(for: game, stake: $0) <= available }.last
    }

    /// 방을 만들고 앉고 준비하는 데 필요한 쓸 수 있는 돈. 한 판에서 잃을 수 있는 가장 큰 돈(최대 판돈)과 같다: 맞고는 점당 × 100,
    /// 섯다는 판돈 × 50, 그 밖은 판돈 그대로다(서버 `stake_minimum`).
    static func minimumBalance(for game: GameID?, stake: Int) -> Int {
        maxHold(for: game, stake: stake) ?? stake
    }

    /// 고를 수 있는 판돈이 하나도 없을 때, 가장 낮은 판돈에 필요한 돈. 하나라도 고를 수 있으면 nil이다.
    /// 방 만들기 화면이 까닭("보유금이 가장 낮은 판돈의 최대 금액보다 적다")과 함께 보인다.
    static func shortfall(for game: GameID, available: Int) -> Int? {
        guard let lowest = options(for: game).map({ minimumBalance(for: game, stake: $0) }).min(), lowest > available else { return nil }
        return lowest
    }

    /// 한 판에 묶이는 최대 금액. 맞고는 점당 × 100, 섯다는 판돈 × 50(그 사람의 판 칩)이고 다른 게임은 판돈 그대로라 nil이다.
    static func maxHold(for game: GameID?, stake: Int) -> Int? {
        switch game {
        case .matgo: stake * 100
        case .seotda: stake * 50
        default: nil
        }
    }

    /// 게임 화면 머리에 적는 판돈 글자. 맞고 "점당 1,000원 · 최대 10만 원", 섯다 "판돈 1만 원 · 최대 50만 원", 그 밖 "판돈 10만 원".
    /// 대기실·로비의 `MatgoStakeLabel`·`SeotdaStakeLabel`과 같은 금액을 같은 순서로 적는다.
    static func label(for game: GameID?, stake: Int) -> String {
        let name = game == .matgo ? "점당" : "판돈"
        guard let maximum = maxHold(for: game, stake: stake) else { return "\(name) \(Won.text(stake))" }
        return "\(name) \(Won.text(stake)) · 최대 \(Won.text(maximum))"
    }
}
