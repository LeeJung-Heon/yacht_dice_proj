import Foundation
import GameCore

/// 알까기 컴퓨터. 배치 단계면 진영 안에 돌을 놓고, 튕길 차례면 제 돌마다 여러 방향·세기를 규칙의 물리로 굴려 보아
/// 상대 돌을 많이 떨어뜨리고 제 돌은 덜 떨어뜨리는 수를 고르며, 라운드가 끝났고 다음 선공이면 다음 라운드를 연다.
public enum AlkkagiBot {
    public static func move(for state: Alkkagi.State, level: BotLevel, using random: inout some RandomNumberGenerator) -> Alkkagi.Move {
        guard let seat = state.nextSeat else { return .nextRound }
        switch state.phase {
        case .roundOver: return .nextRound
        case .setup: return .setup(placement(seat: seat, map: state.map, level: level, using: &random))
        case .play: return .flick(flick(for: state, seat: seat, level: level, using: &random))
        }
    }

    // MARK: - 배치

    /// 기본 배치에서 돌마다 이웃 교차점으로 옮겨 본다. 규칙에 맞는 옮김만 받아들인다. 쉬움은 기본 배치 그대로다.
    static func placement(seat: Int, map: Alkkagi.Map, level: BotLevel, using random: inout some RandomNumberGenerator) -> [Alkkagi.Point] {
        var points = Alkkagi.defaultPlacement(seat: seat)
        guard level != .easy else { return points }
        let steps = [(Alkkagi.spacing, 0), (-Alkkagi.spacing, 0), (0, Alkkagi.spacing), (0, -Alkkagi.spacing)]
        for index in points.indices {
            for _ in 0..<3 {
                let (dx, dy) = steps.randomElement(using: &random)!
                var moved = points
                moved[index] = Alkkagi.Point(x: points[index].x + dx, y: points[index].y + dy)
                if Alkkagi.placementIsValid(moved, seat: seat, map: map) { points = moved; break }
            }
        }
        return points
    }

    // MARK: - 튕김

    private static let directions: [(dx: Int, dy: Int)] = (0..<24).map { index in
        let angle = Double(index) * .pi / 12
        return (Int((cos(angle) * 1000).rounded()), Int((sin(angle) * 1000).rounded()))
    }
    private static let powers = [300, 500, 700, 1000]

    struct Candidate {
        let flick: Alkkagi.Flick
        let score: Double
        let ownDropped: Int
    }

    /// 살아 있는 제 돌마다 24방향 × 세기 4단계를 굴려 본 후보와 점수.
    /// 점수는 떨어뜨린 상대 돌 × 10 − 떨어진 제 돌 × 12에, 남은 제 돌이 가장자리에서 떨어진 정도를 1 미만으로 더한 것이다.
    /// 가장자리 항은 같은 떨어뜨림 수 사이에서만 순서를 가른다.
    static func candidates(for state: Alkkagi.State, seat: Int) -> [Candidate] {
        var result: [Candidate] = []
        for stone in state.stones[seat].indices where state.stones[seat][stone] != nil {
            for direction in directions {
                for power in powers {
                    let flick = Alkkagi.Flick(stone: stone, dx: direction.dx, dy: direction.dy, power: power)
                    let final = Alkkagi.simulate(state, flick).final
                    let theirsBefore = state.stones[1 - seat].compactMap { $0 }.count
                    let mineBefore = state.stones[seat].compactMap { $0 }.count
                    let theirsDropped = theirsBefore - final[1 - seat].compactMap { $0 }.count
                    let mineDropped = mineBefore - final[seat].compactMap { $0 }.count
                    let safety = final[seat].compactMap { $0 }.reduce(0.0) { sum, point in
                        let edge = min(point.x, point.y, Alkkagi.boardMax - point.x, Alkkagi.boardMax - point.y)
                        return sum + Double(max(0, edge)) / Double(Alkkagi.boardMax / 2)
                    } / Double(Alkkagi.stonesPerSeat + 1)
                    result.append(Candidate(flick: flick, score: Double(theirsDropped * 10 - mineDropped * 12) + safety, ownDropped: mineDropped))
                }
            }
        }
        return result
    }

    static func flick(for state: Alkkagi.State, seat: Int, level: BotLevel, using random: inout some RandomNumberGenerator) -> Alkkagi.Flick {
        let ranked = candidates(for: state, seat: seat).sorted { $0.score > $1.score }
        guard let best = ranked.first else { return Alkkagi.Flick(stone: 0, dx: 0, dy: 1000, power: 300) }
        switch level {
        case .hard:
            return ranked.filter { $0.score == best.score }.randomElement(using: &random)!.flick
        case .normal:
            return ranked.prefix(5).randomElement(using: &random)!.flick
        case .easy:
            // 제 돌을 떨어뜨리지 않는 수 가운데 무작위. 그런 수가 없으면 가장 나은 수를 둔다.
            let safe = ranked.filter { $0.ownDropped == 0 }
            return (safe.randomElement(using: &random) ?? best).flick
        }
    }
}
