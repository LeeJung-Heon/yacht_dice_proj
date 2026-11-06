import Foundation

public extension Snakes {
    /// 정한 두 눈으로 지금 차례를 굴린다(온라인 서버가 정한 눈을 재생할 때도 쓴다). 판이 끝났거나 눈이 1...6이 아니면 그대로다.
    ///
    /// 순서: 굴림·걸음(100을 넘치면 되돌아옴) → 정확히 100이면 이김 → 착지(얼음 빙판 끝까지 미끄러짐, 길, 길·빙판이 없을 때만
    /// 공방 컨베이어·달 분화구) → 겹침 → 더블이면 같은 사람, 아니면 다음 사람과 바퀴·파도.
    static func apply(_ dice: Dice, to state: State) -> State {
        guard state.winner == nil, let seat = state.turn, (1...6).contains(dice.a), (1...6).contains(dice.b) else { return state }
        var s = state
        let map = SnakesMap.of(s.map)
        s.events = [.rolled(seat: seat, dice: dice)]
        s.dice = dice
        s.rolls += 1
        let start = s.positions[seat]
        let path = walkPath(from: start, steps: dice.sum)
        var cell = path.last ?? start
        s.events.append(.walked(seat: seat, path: path))
        if start + dice.sum > goal { s.events.append(.bounced(seat: seat)) }
        s.positions[seat] = cell
        if cell == goal {
            s.events.append(.won(seat: seat))
            s.winner = seat
            s.turn = nil
            return s
        }

        // 착지.
        var moved = false
        if let run = map.iceRun(containing: cell), let end = run.last, cell != end, let index = run.firstIndex(of: cell) {
            let slide = Array(run[(index + 1)...])
            s.events.append(.iceSlid(seat: seat, path: slide))
            cell = end
            moved = true
        }
        if let route = map.path(at: cell) {
            s.events.append(route.up ? .climbed(seat: seat, from: cell, to: route.to) : .descended(seat: seat, from: cell, to: route.to))
            cell = route.to
            moved = true
        }
        if !moved {
            if map.conveyors.contains(cell), dice.sum % 2 == 0 {
                s.events.append(.conveyed(seat: seat, path: [cell + 1, cell + 2]))
                cell += 2
            } else if map.craters.contains(cell), dice.sum % 2 == 1 {
                s.events.append(.cratered(seat: seat, from: cell, to: cell - 1))
                cell -= 1
            }
        }
        s.positions[seat] = cell

        let together = active(s).sorted().filter { s.positions[$0] == cell }
        if together.count > 1 { s.events.append(.stacked(cell: cell, seats: together)) }

        if dice.isDouble {
            s.events.append(.double(seat: seat))
            return s
        }
        advance(&s, after: seat)
        return s
    }

    /// 그 좌석이 판에서 나간다. 끝난 판·이미 나간 좌석·없는 좌석이면 그대로다. 남은 사람(컴퓨터 좌석을 모르면 남은 좌석)이 하나 이하면
    /// 그 좌석(없으면 남은 첫 좌석)이 이기고 끝나며, 아니고 그의 차례였으면 더블이 아닌 굴림처럼 다음 남은 좌석으로 넘긴다.
    static func leave(_ seat: Int, from state: State) -> State {
        guard state.winner == nil, state.turn != nil, (0..<state.players).contains(seat), !(state.left ?? []).contains(seat) else { return state }
        var s = state
        s.events = [.left(seat: seat)]
        s.left = (s.left ?? []) + [seat]
        let remaining = active(s)
        let humans = remaining.filter { s.bots?[$0] != true }
        if humans.count <= 1, let last = humans.first ?? remaining.first {
            s.winner = last
            s.turn = nil
            s.events.append(.lastStanding(seat: last))
            return s
        }
        if s.turn == seat { advance(&s, after: seat) }
        return s
    }

    /// 더블이 아닌 굴림(또는 차례인 좌석이 나감) 뒤 다음 남은 좌석으로 넘긴다. 다음 좌석의 `order` 자리가 지금보다 앞이거나 같으면
    /// 바퀴가 끝나고, 물놀이장은 세 바퀴마다 물 구역의 남은 말을 한 칸씩 뒤로 민다.
    private static func advance(_ s: inout State, after seat: Int) {
        let order = order(s)
        let left = s.left ?? []
        let from = order.firstIndex(of: seat) ?? 0
        guard let next = (1...order.count).lazy.map({ order[(from + $0) % order.count] }).first(where: { !left.contains($0) }) else { return }
        if (order.firstIndex(of: next) ?? 0) <= from {
            s.rounds += 1
            s.events.append(.roundEnded(round: s.rounds))
            if s.map == .pool, s.rounds % waveEvery == 0 {
                let map = SnakesMap.of(s.map)
                var pushes: [Push] = []
                for other in 0..<s.players where !left.contains(other) && map.isWater(s.positions[other]) {
                    pushes.append(Push(seat: other, from: s.positions[other], to: s.positions[other] - 1))
                }
                for push in pushes { s.positions[push.seat] = push.to }
                s.events.append(.wave(pushes: pushes))
            }
        }
        s.turn = next
        s.events.append(.turn(seat: next))
    }
}
