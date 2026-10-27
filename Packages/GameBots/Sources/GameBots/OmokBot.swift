import GameCore

/// 오목 컴퓨터. 놓인 돌 둘레의 빈 자리를 후보로 삼고, 두었을 때 생기는 내 줄과 막는 상대 줄의 모양으로 점수를 매긴다.
public enum OmokBot {
    public static func move(for state: Omok.State, level: BotLevel, using random: inout some RandomNumberGenerator) -> Omok.Move {
        let center = Omok.Move(x: Omok.size / 2, y: Omok.size / 2)
        guard let seat = state.nextSeat else { return center }
        let me = state.stone(forSeat: seat), them = state.stone(forSeat: 1 - seat)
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
            // 넷을 잇달아 두어 이기는 수순이 있으면 그 첫 수를 둔다.
            if let forced = continuousFourWin(in: state, stone: me, depth: 6) { return forced }
            // 열린 넷이나 넷·열린 셋 겹침은 상대가 한 번에 다 막지 못해 이긴다. 만들 수 있으면 먼저 만든다.
            if let winning = scored.first(where: { makesWinningThreat($0.0, stone: me, in: state) }) { return winning.0 }
            return lookAhead(scored.prefix(12).map(\.0), me: me, them: them, in: state, using: &random)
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

    /// 차례와 상관없이 `stone`을 그 자리에 놓은 판.
    private static func placing(_ move: Omok.Move, stone: UInt8, in state: Omok.State) -> Omok.State {
        var next = state
        next.cells[move.y * Omok.size + move.x] = stone
        return next
    }

    /// `stone`이 두면 다섯이 되는 빈 자리들.
    private static func fivePoints(for stone: UInt8, in state: Omok.State) -> [Omok.Move] {
        candidates(in: state).filter { line(through: $0, stone: stone, in: state).count >= 5 }
    }

    /// `move`를 지나는 네 줄에서 네 칸 안의, `stone`이 두면 다섯이 되는 빈 자리들. 방금 둔 돌로 새로 생긴 다섯 자리는 모두 여기 있다.
    private static func fivePoints(around move: Omok.Move, for stone: UInt8, in state: Omok.State) -> [Omok.Move] {
        var points: [Omok.Move] = []
        for (dx, dy) in directions {
            for step in -4...4 where step != 0 {
                let point = Omok.Move(x: move.x + dx * step, y: move.y + dy * step)
                guard (0..<Omok.size).contains(point.x), (0..<Omok.size).contains(point.y), state.stone(x: point.x, y: point.y) == 0,
                      !points.contains(point), line(through: point, stone: stone, in: state).count >= 5 else { continue }
                points.append(point)
            }
        }
        return points
    }

    /// 넷을 잇달아 두어 이기는 수순(상대는 매번 다섯 자리를 막을 수밖에 없다)의 첫 수. 없으면 nil.
    /// 상대에게 이미 다섯 자리가 있으면 상대가 막지 않고 이기므로 수순이 성립하지 않는다.
    static func continuousFourWin(in state: Omok.State, stone: UInt8, depth: Int) -> Omok.Move? {
        let them: UInt8 = stone == 1 ? 2 : 1
        guard fivePoints(for: them, in: state).isEmpty else { return nil }
        return fourSequence(in: state, stone: stone, them: them, depth: depth)
    }

    /// `continuousFourWin`의 탐색. 수순 안에서는 상대가 막는 자리 둘레만 보면 상대의 다섯 자리를 알 수 있다.
    private static func fourSequence(in state: Omok.State, stone: UInt8, them: UInt8, depth: Int) -> Omok.Move? {
        guard depth > 0 else { return nil }
        for move in candidates(in: state) {
            let shapes = directions.map { run(move, dx: $0.0, dy: $0.1, stone: stone, in: state) }
            guard shapes.contains(where: { $0.count >= 4 }) else { continue }
            if shapes.contains(where: { $0.count >= 5 }) { return move }
            let after = placing(move, stone: stone, in: state)
            let points = fivePoints(around: move, for: stone, in: after)
            if points.count >= 2 { return move }
            guard let block = points.first else { continue }
            let blocked = placing(block, stone: them, in: after)
            // 상대가 막는 자리로 상대가 다섯이 되거나 넷이 되면(다섯 자리가 생기면) 이 수순은 안 된다.
            guard line(through: block, stone: them, in: after).count < 5,
                  fivePoints(around: block, for: them, in: blocked).isEmpty else { continue }
            if fourSequence(in: blocked, stone: stone, them: them, depth: depth - 1) != nil { return move }
        }
        return nil
    }

    /// 그 자리에 `stone`을 두었을 때 네 방향에 생기는 모양 값의 합.
    static func attack(_ move: Omok.Move, stone: UInt8, in state: Omok.State) -> Int {
        directions.reduce(0) { sum, direction in
            let shape = run(move, dx: direction.0, dy: direction.1, stone: stone, in: state)
            return sum + value(count: shape.count, open: shape.open)
        }
    }

    /// 두었을 때 생기는 내 모양과, 그 자리를 상대가 두었을 때 생겼을 상대 모양(막는 값)을 더한다.
    /// 막는 값은 같은 모양의 공격보다 조금 낮게 두어, 같은 크기면 내 줄을 늘린다.
    static func score(_ move: Omok.Move, me: UInt8, them: UInt8, in state: Omok.State) -> Int {
        // 가운데에 가까울수록 아주 조금 낫다. 같은 점수끼리의 순서만 가른다.
        let centrality = Omok.size - abs(move.x - Omok.size / 2) - abs(move.y - Omok.size / 2)
        return attack(move, stone: me, in: state) * 10 + attack(move, stone: them, in: state) * 9 + centrality
    }

    /// 두면 상대가 한 번에 다 막지 못하는 위협이 생기는가. 열린 넷, 또는 넷과 열린 셋이 함께 생기는 자리다.
    static func makesWinningThreat(_ move: Omok.Move, stone: UInt8, in state: Omok.State) -> Bool {
        let shapes = directions.map { run(move, dx: $0.0, dy: $0.1, stone: stone, in: state) }
        if shapes.contains(where: { $0.count == 4 && $0.open == 2 }) { return true }
        let fours = shapes.filter { $0.count == 4 && $0.open >= 1 }.count
        let openThrees = shapes.filter { $0.count == 3 && $0.open == 2 }.count
        return fours >= 2 || (fours >= 1 && openThrees >= 1)
    }

    /// 두면 열린 셋이 둘 생기는가. 상대가 하나를 막는 사이 다른 하나가 열린 넷이 되므로, 상대에게 넷이 없으면 이긴다.
    static func makesDoubleThree(_ move: Omok.Move, stone: UInt8, in state: Omok.State) -> Bool {
        directions.filter { direction in
            let shape = run(move, dx: direction.0, dy: direction.1, stone: stone, in: state)
            return shape.count == 3 && shape.open == 2
        }.count >= 2
    }

    private static func best(_ scored: [(Omok.Move, Int)], using random: inout some RandomNumberGenerator) -> Omok.Move {
        let top = scored[0].1
        return scored.filter { $0.1 == top }.randomElement(using: &random)!.0
    }

    /// 상위 후보마다 상대의 최선 응수까지 보고, 내 점수에서 상대가 응수로 얻을 공격 값을 뺀 값이 가장 큰 수를 둔다.
    /// 상대의 막는 값은 빼지 않는다 — 넣으면 상대가 막을 수밖에 없는 내 넷이 오히려 나쁜 수로 보인다.
    /// 상대가 그 다음에 바로 이기거나 넷을 잇달아 두어 이길 수 있는 수는 고르지 않는다.
    private static func lookAhead(_ moves: [Omok.Move], me: UInt8, them: UInt8, in state: Omok.State,
                                  using random: inout some RandomNumberGenerator) -> Omok.Move {
        var bestMoves: [Omok.Move] = []
        var bestValue = Int.min
        // 내 돌은 상대의 넷 자리를 빼앗기만 하므로, 지금 상대에게 넷을 잇는 수순이 없으면 어느 수를 두어도 생기지 않는다.
        let theyHaveSequence = continuousFourWin(in: state, stone: them, depth: 6) != nil
        for move in moves {
            let mine = score(move, me: me, them: them, in: state)
            let after = Omok.apply(move, to: state)
            let replies = candidates(in: after)
            // 바로 지거나, 상대가 넷을 잇달아 두어 이기는 수순이 남는 수는 고르지 않는다.
            let opponentWins = replies.contains { line(through: $0, stone: them, in: after).count >= 5 }
                || (theyHaveSequence && continuousFourWin(in: after, stone: them, depth: 6) != nil)
            let reply = replies.map { attack($0, stone: them, in: after) * 10 }.max() ?? 0
            // 상대가 다음 수에 막을 수 없는 위협(열린 셋 둘 포함)을 만들 수 있게 두는 수는, 바로 지는 수 다음으로 나쁘다.
            let opponentThreat = replies.contains {
                makesWinningThreat($0, stone: them, in: after) || makesDoubleThree($0, stone: them, in: after)
            }
            // 내 열린 셋 둘은 상대에게 그런 위협이 없을 때만 이기는 수라, 위협을 허용하는 벌보다 작게 더한다.
            let doubleThree = makesDoubleThree(move, stone: me, in: state) ? 1_000_000 : 0
            let value = opponentWins ? Int.min / 2 : mine + doubleThree - reply * 8 / 10 - (opponentThreat ? 3_000_000 : 0)
            if value > bestValue { bestValue = value; bestMoves = [move] } else if value == bestValue { bestMoves.append(move) }
        }
        return bestMoves.randomElement(using: &random)!
    }
}
