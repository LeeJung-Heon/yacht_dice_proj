import GameCore

/// 오목 컴퓨터. 놓인 돌 둘레의 빈 자리를 후보로 삼고, 두었을 때 생기는 내 줄과 막는 상대 줄의 모양으로 점수를 매긴다.
public enum OmokBot {
    public static func move(for state: Omok.State, level: BotLevel, using random: inout some RandomNumberGenerator) -> Omok.Move {
        let center = Omok.Move(x: Omok.size / 2, y: Omok.size / 2)
        guard let seat = state.nextSeat else { return center }
        let me = UInt8(seat + 1), them = UInt8(2 - seat)
        let candidates = candidates(in: state)
        guard !candidates.isEmpty else { return center }

        // 바로 이기는 자리는 어느 단계든 놓치지 않는다.
        if let win = candidates.first(where: { line(through: $0, stone: me, in: state).count >= 5 }) { return win }
        let scored = candidates.map { ($0, score($0, me: me, them: them, in: state)) }.sorted { $0.1 > $1.1 }
        switch level {
        case .easy:
            // 점수 상위 절반에서 무작위로 둔다. 상대의 넷도 놓칠 수 있다.
            return scored.prefix(max(1, scored.count / 2)).randomElement(using: &random)!.0
        case .normal, .hard:
            if let block = candidates.first(where: { line(through: $0, stone: them, in: state).count >= 5 }) { return block }
            if level == .normal { return best(scored, using: &random) }
            return lookAhead(scored.prefix(8).map(\.0), me: me, them: them, in: state, using: &random)
        }
    }

    // MARK: - 후보와 점수

    /// 놓인 돌에서 두 칸 안의 빈 교차점. 판이 비었으면 빈 배열이다.
    static func candidates(in state: Omok.State) -> [Omok.Move] {
        var result: [Omok.Move] = []
        for y in 0..<Omok.size {
            for x in 0..<Omok.size where state.stone(x: x, y: y) == 0 {
                var near = false
                for dy in -2...2 where !near {
                    for dx in -2...2 {
                        let nx = x + dx, ny = y + dy
                        if (0..<Omok.size).contains(nx), (0..<Omok.size).contains(ny), state.stone(x: nx, y: ny) != 0 { near = true; break }
                    }
                }
                if near { result.append(Omok.Move(x: x, y: y)) }
            }
        }
        return result
    }

    /// 그 자리에 `stone`을 두었다고 볼 때 한 방향의 줄 길이와 열린 끝의 수.
    private static func run(_ move: Omok.Move, dx: Int, dy: Int, stone: UInt8, in state: Omok.State) -> (count: Int, open: Int) {
        var count = 1, open = 0
        for sign in [1, -1] {
            var x = move.x + dx * sign, y = move.y + dy * sign
            while (0..<Omok.size).contains(x), (0..<Omok.size).contains(y), state.stone(x: x, y: y) == stone {
                count += 1; x += dx * sign; y += dy * sign
            }
            if (0..<Omok.size).contains(x), (0..<Omok.size).contains(y), state.stone(x: x, y: y) == 0 { open += 1 }
        }
        return (count, open)
    }

    private static let directions = [(1, 0), (0, 1), (1, 1), (1, -1)]

    /// 네 방향 가운데 가장 긴 줄.
    static func line(through move: Omok.Move, stone: UInt8, in state: Omok.State) -> (count: Int, open: Int) {
        directions.map { run(move, dx: $0.0, dy: $0.1, stone: stone, in: state) }.max { ($0.count, $0.open) < ($1.count, $1.open) }!
    }

    /// 모양의 값. 다섯 > 열린 넷 > 막힌 넷 = 열린 셋 둘 > 열린 셋 > 막힌 셋 > 열린 둘 > 막힌 둘 순이다.
    private static func value(count: Int, open: Int) -> Int {
        switch (min(count, 5), open) {
        case (5, _): 100_000
        case (4, 2): 10_000
        case (4, 1): 1_000
        case (3, 2): 500
        case (3, 1): 100
        case (2, 2): 50
        case (2, 1): 10
        case (_, 0): 0
        default: 1
        }
    }

    /// 두었을 때 생기는 내 모양과, 그 자리를 상대가 두었을 때 생겼을 상대 모양(막는 값)을 더한다.
    /// 막는 값은 같은 모양의 공격보다 조금 낮게 두어, 같은 크기면 내 줄을 늘린다.
    static func score(_ move: Omok.Move, me: UInt8, them: UInt8, in state: Omok.State) -> Int {
        var attack = 0, defense = 0
        for (dx, dy) in directions {
            let mine = run(move, dx: dx, dy: dy, stone: me, in: state)
            let theirs = run(move, dx: dx, dy: dy, stone: them, in: state)
            attack += value(count: mine.count, open: mine.open)
            defense += value(count: theirs.count, open: theirs.open)
        }
        // 가운데에 가까울수록 아주 조금 낫다. 같은 점수끼리의 순서만 가른다.
        let centrality = Omok.size - abs(move.x - Omok.size / 2) - abs(move.y - Omok.size / 2)
        return attack * 10 + defense * 9 + centrality
    }

    private static func best(_ scored: [(Omok.Move, Int)], using random: inout some RandomNumberGenerator) -> Omok.Move {
        let top = scored[0].1
        return scored.filter { $0.1 == top }.randomElement(using: &random)!.0
    }

    /// 상위 후보마다 상대의 최선 응수까지 보고, 내 점수에서 상대의 최선을 뺀 값이 가장 큰 수를 둔다.
    /// 상대가 그 다음에 바로 이길 수 있는 수는 고르지 않는다.
    private static func lookAhead(_ moves: [Omok.Move], me: UInt8, them: UInt8, in state: Omok.State,
                                  using random: inout some RandomNumberGenerator) -> Omok.Move {
        var bestMoves: [Omok.Move] = []
        var bestValue = Int.min
        for move in moves {
            let mine = score(move, me: me, them: them, in: state)
            let after = Omok.apply(move, to: state)
            let replies = candidates(in: after)
            let opponentWins = replies.contains { line(through: $0, stone: them, in: after).count >= 5 }
            let reply = replies.map { score($0, me: them, them: me, in: after) }.max() ?? 0
            let value = opponentWins ? Int.min / 2 : mine - reply * 8 / 10
            if value > bestValue { bestValue = value; bestMoves = [move] } else if value == bestValue { bestMoves.append(move) }
        }
        return bestMoves.randomElement(using: &random)!
    }
}
