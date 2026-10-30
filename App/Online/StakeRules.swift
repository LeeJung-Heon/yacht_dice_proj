import Foundation

/// 게임마다 방장이 고르는 판돈(맞고는 점당)과 그 판돈의 방에 앉는 데 필요한 돈. 서버(`create_room`·`set_ready`·
/// `start_room`)도 같은 값으로 검사한다.
enum StakeRules {
    /// 맞고 밖의 게임이 고르는 판돈.
    static let stakes = [10_000, 50_000, 100_000, 500_000]
    /// 맞고의 점당 금액.
    static let matgoPointValues = [1_000, 5_000, 10_000, 50_000]

    static func options(for game: GameID) -> [Int] {
        game == .matgo ? matgoPointValues : stakes
    }

    /// 처음 고르는 판돈. 맞고는 앉을 수 있는 가장 큰 점당이고, 다른 게임은 쓸 수 있는 것 중 10만 원 이하에서 가장 큰 값이다.
    /// 고를 수 있는 값이 없으면 nil이다.
    static func defaultStake(for game: GameID, available: Int) -> Int? {
        guard game == .matgo else { return stakes.filter { $0 <= min(available, 100_000) }.last }
        return matgoPointValues.filter { minimumBalance(for: game, stake: $0) <= available }.last
    }

    /// 앉고 준비하는 데 필요한 쓸 수 있는 돈. 맞고는 점당 × 20이다.
    static func minimumBalance(for game: GameID?, stake: Int) -> Int {
        game == .matgo ? stake * 20 : stake
    }

    /// 한 판에 묶일 수 있는 최대 금액. 맞고만 점당 × 100이고 다른 게임은 판돈 그대로라 nil이다.
    static func maxHold(for game: GameID?, stake: Int) -> Int? {
        game == .matgo ? stake * 100 : nil
    }
}
