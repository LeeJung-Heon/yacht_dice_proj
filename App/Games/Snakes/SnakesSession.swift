import Foundation
import GameCore

/// 엔진 상태를 판 화면 모형으로 옮긴다.
enum SnakesSession {
    struct Seat: Equatable, Sendable {
        var name: String
        var isComputer: Bool
    }

    static func model(_ s: Snakes.State, mySeat: Int, players: [Seat], introSeen: Bool, result: SnakesTableModel.Result?) -> SnakesTableModel {
        let seats = (0..<s.players).map { seat in
            SnakesTableModel.Seat(seat: seat, name: players.indices.contains(seat) ? players[seat].name : "",
                                  token: SnakesToken.allCases[seat % SnakesToken.allCases.count],
                                  isComputer: players.indices.contains(seat) && players[seat].isComputer,
                                  cell: s.positions[seat], isTurn: s.turn == seat)
        }
        return SnakesTableModel(map: s.map, seats: seats, mySeat: mySeat, order: Snakes.order(s), dice: s.dice,
                                canRoll: s.turn == mySeat && s.winner == nil && introSeen,
                                showsIntro: !introSeen && s.rolls == 0, wavesIn: Snakes.wavesIn(s), round: s.rounds + 1,
                                events: s.events, result: result, presentationID: s.rolls)
    }

    /// 이긴 사람이 1등이고 나머지는 끝난 칸이 높은 순이며, 같은 칸은 같은 등수(1·2·2·4)다.
    static func ranking(_ s: Snakes.State) -> [SnakesTableModel.Place] {
        func key(_ seat: Int) -> Int { seat == s.winner ? Int.max : s.positions[seat] }
        let sorted = (0..<s.players).sorted { key($0) != key($1) ? key($0) > key($1) : $0 < $1 }
        var places: [SnakesTableModel.Place] = []
        for (index, seat) in sorted.enumerated() {
            let rank = index > 0 && key(sorted[index - 1]) == key(seat) ? places[index - 1].rank : index + 1
            places.append(.init(seat: seat, rank: rank, cell: s.positions[seat]))
        }
        return places
    }
}
