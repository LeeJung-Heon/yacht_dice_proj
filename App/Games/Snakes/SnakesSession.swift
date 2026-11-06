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
                                  cell: s.positions[seat], isTurn: s.turn == seat, left: (s.left ?? []).contains(seat))
        }
        return SnakesTableModel(map: s.map, seats: seats, mySeat: mySeat, order: Snakes.order(s), dice: s.dice,
                                canRoll: s.turn == mySeat && s.winner == nil && introSeen,
                                showsIntro: !introSeen && s.rolls == 0, wavesIn: Snakes.wavesIn(s), round: s.rounds + 1,
                                events: s.events, result: result, presentationID: s.rolls)
    }

    /// 서버 view(씨앗 없는 상태)로 만든 모형. 같은 상태로 만든 모형과 `online`만 다르고, 읽지 못하는 사건이 있으면 nil이다.
    static func model(view: SnakesWire.State, mySeat: Int, players: [Seat], introSeen: Bool, result: SnakesTableModel.Result?,
                      online: SnakesTableModel.Online?) -> SnakesTableModel? {
        guard let state = view.state() else { return nil }
        var model = model(state, mySeat: mySeat, players: players, introSeen: introSeen, result: result)
        model.online = online
        return model
    }

    /// 엔진 순위(`Snakes.ranks`) 순: 이긴 사람이 1등, 나머지는 끝난 칸이 높은 순이고 같은 칸은 같은 등수(1·2·2·4), 나간 좌석은 늦게 나갈수록 위다.
    static func ranking(_ s: Snakes.State) -> [SnakesTableModel.Place] {
        let ranks = Snakes.ranks(s)
        return (0..<s.players).sorted { ranks[$0] != ranks[$1] ? ranks[$0] < ranks[$1] : $0 < $1 }
            .map { .init(seat: $0, rank: ranks[$0], cell: s.positions[$0]) }
    }
}
