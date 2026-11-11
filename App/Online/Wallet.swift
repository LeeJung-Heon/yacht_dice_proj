import Foundation
import YachtCore

/// 서버 `wallet_status()`·`claim_attendance()`의 응답. `balance`는 쓸 수 있는 돈, `held`는 판에 묶인 돈이다.
struct WalletStatus: Decodable, Equatable, Sendable {
    let balance: Int
    let held: Int
    let attendanceToday: Bool
    let botToday: Int
    let botCap: Int
}

/// 지갑 내역 한 줄(`wallet_entries`).
struct WalletEntry: Decodable, Identifiable, Equatable, Sendable {
    /// 서버 `wallet_entries.kind`. 이 앱이 모르는 값(나중에 생기는 종류)은 `other`로 읽어 내역 목록 전체가 깨지지 않게 한다.
    enum Kind: String, Decodable, Sendable {
        case start, attendance, bot, win, loss, mission, grant, other

        init(from decoder: any Decoder) throws {
            self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }
    }
    let id: Int
    let amount: Int
    let balanceAfter: Int
    let kind: Kind
    let game: String?
    let opponent: String?
    let level: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, amount, kind, game, opponent, level
        case balanceAfter = "balance_after", createdAt = "created_at"
    }
}

/// 참가 확인 카드가 보는 대기 방(`peek_room`). 예전 앱이 연 방은 판돈이 없다.
struct RoomPeek: Decodable, Equatable, Sendable {
    let game: String
    let hostName: String
    let stake: Int?
}

/// 판돈 판의 내 좌석 기준 돈(`match_money`).
struct MatchMoney: Decodable, Equatable, Sendable {
    enum State: String, Decodable, Sendable { case pending, settled, refunded, disputed }
    let state: State
    let stake: Int
    let amount: Int
    let balanceAfter: Int?
}

/// 컴퓨터 보상 청구 결과(`claim_bot_reward`). `paid`가 0이면 하루 상한이 찼다.
struct BotReward: Decodable, Equatable, Sendable {
    let paid: Int
    let today: Int
    let cap: Int
    let balance: Int

    var limit: RewardLimit { RewardLimit(today: today, cap: cap) }
}

/// 컴퓨터 판 결과에 싣는 오늘의 보상 합과 하루 상한. 상한이 차 0원을 받으면 결과가 상한 안내를 보인다.
struct RewardLimit: Equatable, Sendable {
    var today: Int
    var cap: Int
}

/// 판이 끝났을 때 이 앱이 자기 게임 로직으로 본 결과. 행은 끝났는데 로컬 판이 아직이면 `.unfinished`다.
enum LocalOutcome: Equatable, Sendable {
    case win(seat: Int)
    case draw
    case unfinished

    /// 끝난 요트 판의 결과. 돈은 사람끼리만 오가므로 `people`(사람 좌석)만 센다. 빠지지 않은 사람 가운데 총점이 가장 높은 좌석이
    /// 이기고, 3–4좌석 판은 1등이 동점이어도 그 가운데 가장 낮은 좌석을 보고한다(서버가 1등끼리 나눈다). 2좌석 판은 지금처럼 동점이면 무승부다.
    static func yacht(_ state: GameState, people: [Int]) -> LocalOutcome {
        let totals = state.scorecards.map(\.total)
        let alive = people.filter { totals.indices.contains($0) && !state.dropped.contains($0) }
        guard let best = alive.map({ totals[$0] }).max() else { return .draw }
        let top = alive.filter { totals[$0] == best }.sorted()
        if state.playerCount == 2, top.count > 1 { return .draw }
        return .win(seat: top[0])
    }
}

enum WalletError: Error, Equatable {
    /// 쓸 수 없는 컴퓨터 보상 표(남의 것, 이미 쓴 것, 24시간 지난 것). 다시 청구하지 않는다.
    case invalidTicket
}
