import Foundation

enum OnlineMenuCard: Equatable {
    case create, join
    case resume(MatchRow)
    case match(MatchRow, canDelete: Bool)
}

/// 3–4좌석 판은 방장·손님 칸이 아니라 `seat_uids`의 내 좌석으로 내 판을 가린다.
func onlineMenuCards(matches: [MatchRow], game: GameID, uid: UUID) -> [OnlineMenuCard] {
    let mine = matches.filter { $0.seat(of: uid) != nil }
    if let active = mine.first(where: { $0.status == "playing" && $0.clock != nil }) {
        return [.resume(active)]
    }
    return [.create, .join] + mine.filter { !$0.isWaiting && $0.status != "finished" && $0.game == game.rawValue }
        .map { .match($0, canDelete: $0.status != "finished" && !($0.status == "playing" && $0.clock != nil)) }
}
