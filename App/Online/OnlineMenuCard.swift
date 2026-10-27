import Foundation

enum OnlineMenuCard: Equatable {
    case create, join
    case resume(MatchRow)
    case match(MatchRow, canDelete: Bool)
}

func onlineMenuCards(matches: [MatchRow], game: GameID, uid: UUID) -> [OnlineMenuCard] {
    let mine = matches.filter { $0.hostUid == uid || $0.guestUid == uid }
    if let active = mine.first(where: { $0.status == "playing" && $0.clock != nil }) {
        return [.resume(active)]
    }
    return [.create, .join] + mine.filter { !$0.isWaiting && $0.status != "finished" && $0.game == game.rawValue }
        .map { .match($0, canDelete: $0.status != "finished" && !($0.status == "playing" && $0.clock != nil)) }
}
