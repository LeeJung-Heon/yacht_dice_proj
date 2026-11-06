@testable import GameCore

/// 뱀주사위 시험의 판: 시작한 뒤 자리·차례·바퀴를 직접 둔다.
func snakesTable(_ map: Snakes.MapID = .gym, players: Int = 2, first: Int = 0, clockwise: Bool = true,
                 positions: [Int]? = nil, turn: Int? = nil, rounds: Int = 0) -> Snakes.State {
    var s = Snakes.start(map: map, players: players, first: first, clockwise: clockwise, seed: 1)
    if let positions { s.positions = positions }
    if let turn { s.turn = turn }
    s.rounds = rounds
    return s
}

func snakesDice(_ a: Int, _ b: Int) -> Snakes.Dice { Snakes.Dice(a, b) }
