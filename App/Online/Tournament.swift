import Foundation

/// 토너먼트 참가자 한 칸(`tournaments.entrants`). 방 좌석 순서이고, 컴퓨터면 `uid`가 없고 `bot`에 단계가 있다.
/// 계정을 지운 사람은 서버가 `uid`·`name`을 대리 계정·"탈퇴한 사용자"로 바꾸고 `left`를 단다(앱은 읽지 않는다).
struct TournamentEntrant: Decodable, Equatable, Sendable {
    let seat: Int
    let uid: UUID?
    let name: String
    let avatarStyle: Int?
    let bot: String?
}

/// 대진 판 한 칸(`tournaments.games`). 0 준결승 A, 1 준결승 B, 2 결승이다.
/// `players`는 [좌석 0의 참가자, 좌석 1의 참가자]의 방 좌석이고, 결승은 정해지기 전 [nil, nil], 부전승이면 [승자, nil]이다.
struct TournamentGame: Decodable, Equatable, Sendable {
    enum How: String, Decodable, Sendable { case played, random, present, bothOut, walkover }
    let players: [Int?]
    let match: UUID?
    let winner: Int?
    let how: How?
}

/// 부른 사람의 토너먼트 돈. 금액과 잔액은 정산된 뒤에만 있다.
struct TournamentMoney: Decodable, Equatable, Sendable {
    enum State: String, Decodable, Sendable { case noStake = "none", held, pending, settled, refunded, disputed }
    let state: State
    let amount: Int?
    let balanceAfter: Int?
}

/// 서버 `tournament_state`. 사람 참가자만 읽는다.
struct TournamentState: Decodable, Equatable, Sendable {
    enum Stage: String, Decodable, Sendable { case semifinals, final, finished, void }
    let id: UUID
    let roomId: UUID?
    let game: String
    let stake: Int?
    let pot: Int
    let stage: Stage
    /// 칸 순서의 방 좌석 넷. 준결승 A = 칸 0·1, B = 칸 2·3.
    let bracket: [Int]
    let entrants: [TournamentEntrant]
    let games: [TournamentGame]
    let champion: Int?
    let money: TournamentMoney

    /// 그 계정의 방 좌석. 참가자가 아니면 nil.
    func seat(of uid: UUID) -> Int? { entrants.first { $0.uid == uid }?.seat }
}
