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
    var players: [TournamentPlayer]
    var bracket: [Int]
    var semifinalWinners: [Int?]
    var champion: Int?
    var pot: Int
    var stage: Stage

    func player(_ id: Int?) -> TournamentPlayer? {
        id.flatMap { id in players.first { $0.id == id } }
    }

    func player(in slot: Int) -> TournamentPlayer? {
        bracket.indices.contains(slot) ? player(bracket[slot]) : nil
    }
}
