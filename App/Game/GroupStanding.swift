import Foundation
import YachtCore

/// 3–4인 판 결과의 한 줄. 결과 카드가 순위대로 그린다(여럿 결과 화면이 들어오면 그 화면 모형으로 옮겨 쓴다).
struct GroupStanding: Equatable, Sendable {
    let seat: Int
    let name: String
    let total: Int
    /// 1부터. 같은 점수는 같은 순위다. 무효인 판은 nil이다.
    let rank: Int?
    let dropped: Bool
    let isBot: Bool
    let isMe: Bool

    /// 순위대로 늘어놓는다. 남은 좌석은 점수 순(같으면 같은 순위, 좌석 순), 빠진 좌석은 그 아래에 늦게 빠진 사람부터 선다
    /// (`GameState.standings`, 서버 `seats[].rank`와 같은 규칙). 사람이 하나 남아 끝난 판(`last`)은 그 사람이 1등이고
    /// 남은 컴퓨터가 그 아래에 점수 순으로 선다. 무효인 판은 순위 없이 좌석 순이다.
    static func rows(state: GameState, participants: [Participant], end: ServerEnd?, localSeat: Int?) -> [GroupStanding] {
        var ranks: [Int?] = end?.reason == .void ? Array(repeating: nil, count: participants.count) : state.standings.map { $0 }
        if end?.reason == .last, let winner = end?.winnerSeat, ranks.indices.contains(winner), !state.dropped.contains(winner) {
            let totals = state.scorecards.map(\.total)
            let others = participants.indices.filter { $0 != winner && !state.dropped.contains($0) }
            ranks[winner] = 1
            for seat in others { ranks[seat] = 2 + others.filter { totals[$0] > totals[seat] }.count }
        }
        return participants.indices.map { seat in
            GroupStanding(seat: seat, name: participants[seat].displayName, total: state.scorecards[seat].total,
                          rank: ranks[seat], dropped: state.dropped.contains(seat), isBot: participants[seat].isBot,
                          isMe: seat == localSeat)
        }
        .sorted { ($0.rank ?? 0, $0.seat) < ($1.rank ?? 0, $1.seat) }
    }
}
