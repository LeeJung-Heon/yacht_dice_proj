import Foundation

struct TournamentPlayer: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let avatarStyle: Int
    let isBot: Bool
    let isMe: Bool
}

/// 서버가 정한 대진과 결과를 받아 그린다. 추첨 연출이 대진을 다시 무작위로 정하지 않는다.
struct TournamentPresentation: Equatable, Sendable {
    enum Stage: Equatable, Sendable { case draw, semifinals, advance, final, champion }
    enum MoneyState: Equatable, Sendable {
        /// void 무효 토너먼트, dispute 결과 보고가 맞지 않음, tie 사람이 모두 같은 순위.
        enum RefundReason: Equatable, Sendable { case void, dispute, tie }
        case won(Int)
        case paidTo(name: String, amount: Int, isMe: Bool)
        case refunded(reason: RefundReason, amount: Int)
        case pending
        case none
    }
    var players: [TournamentPlayer]
    var bracket: [Int]
    var semifinalWinners: [Int?]
    var champion: Int?
    var pot: Int
    var stage: Stage
    /// 서버의 정산 결과를 그대로 받는다. 생략한 호출자는 기존 우승 상금 표시를 쓴다.
    var money: MoneyState? = nil
    /// 둘 다 자리에 오지 않아 끝난 판의 참가자 좌석이다.
    var absentPlayers: [Int] = []

    var moneyState: MoneyState { money ?? .won(pot) }

    func player(_ id: Int?) -> TournamentPlayer? {
        id.flatMap { id in players.first { $0.id == id } }
    }

    func player(in slot: Int) -> TournamentPlayer? {
        bracket.indices.contains(slot) ? player(bracket[slot]) : nil
    }
}
