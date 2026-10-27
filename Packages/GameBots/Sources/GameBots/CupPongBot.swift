import Foundation
import GameCore

/// 컵퐁 컴퓨터. 남은 컵마다 실제로 들어가는 던지기를 규칙의 물리로 찾아 겨눈 뒤, 단계만큼 손을 떤다.
public enum CupPongBot {
    public static func shot(for state: CupPong.State, level: BotLevel, using random: inout some RandomNumberGenerator) -> CupPong.Shot {
        let seat = state.nextSeat ?? 0
        let cups = state.cups[1 - seat]
        let aim = Self.aim(at: cups) ?? (dx: 0, power: 550)
        let spread = Self.spread(level)
        let dx = Double(aim.dx) + gaussian(&random) * spread.dx
        let power = Double(aim.power) + gaussian(&random) * spread.power
        return CupPong.Shot(dx: Int(dx.rounded()).clamped(to: -1000...1000), power: Int(power.rounded()).clamped(to: 0...1000))
    }

    /// 단계별 손떨림(표준편차). 꽉 찬 컵은 조금 빗나가도 옆 컵에 들어가므로 폭이 커야 단계가 갈린다.
    /// 꽉 찬 컵을 상대로 쉬움 20%, 보통 40%, 어려움 70% 안팎을 넣도록 맞춘 값이다.
    static func spread(_ level: BotLevel) -> (dx: Double, power: Double) {
        switch level {
        case .easy: (200, 100)
        case .normal: (90, 45)
        case .hard: (40, 20)
        }
    }

    // MARK: - 겨냥

    private static let dxRange = stride(from: -500, through: 500, by: 20)
    private static let powerRange = stride(from: 300, through: 800, by: 10)

    /// 앞쪽 컵(인덱스가 큰 쪽)부터 들어가는 던지기가 있는 컵을 골라 그 컵에 가장 넉넉히 들어가는 던지기를 준다.
    /// 다른 컵이 있고 없음에 따라 튕김이 달라지므로 컵 구성마다 한 번 찾아 기억한다.
    /// 세기 줄마다 따로 굴려 보므로 여러 코어에 나누어 굴린다. 결과는 나누지 않을 때와 같다.
    static func aim(at cups: [Bool]) -> (dx: Int, power: Int)? {
        if let cached = cache.value(for: cups) { return cached }
        let powers = Array(powerRange)
        let rows = RowCollector(count: powers.count)
        DispatchQueue.concurrentPerform(iterations: powers.count) { row in
            var hits: [(cup: Int, grid: Grid)] = []
            for dx in dxRange {
                if let cup = CupPong.simulate(CupPong.Shot(dx: dx, power: powers[row]), against: cups).landing.cup {
                    hits.append((cup, Grid(dx: dx, power: powers[row])))
                }
            }
            rows.store(hits, at: row)
        }
        var sinking: [Int: Set<Grid>] = [:]
        for hit in rows.all { sinking[hit.cup, default: []].insert(hit.grid) }
        let target = cups.indices.reversed().first { cups[$0] && !(sinking[$0] ?? []).isEmpty }
        let result = target.flatMap { sinking[$0] }.map(widest).map { (dx: $0.dx, power: $0.power) }
        cache.store(result, for: cups)
        return result
    }

    private struct Grid: Hashable { let dx: Int; let power: Int }

    /// 이웃 격자도 들어가는 것이 가장 많은 던지기. 손이 조금 떨려도 들어갈 가능성이 가장 크다.
    private static func widest(_ shots: Set<Grid>) -> Grid {
        shots.max { neighbours($0, in: shots) < neighbours($1, in: shots) || (neighbours($0, in: shots) == neighbours($1, in: shots) && ($0.dx, $0.power) > ($1.dx, $1.power)) }!
    }

    private static func neighbours(_ shot: Grid, in shots: Set<Grid>) -> Int {
        var count = 0
        for ddx in -2...2 {
            for dp in -2...2 where shots.contains(Grid(dx: shot.dx + ddx * 20, power: shot.power + dp * 10)) { count += 1 }
        }
        return count
    }

    /// 여러 코어가 세기 줄별 결과를 넣는 자리. 줄마다 한 번만 넣으므로 잠금이 짧다.
    private final class RowCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var rows: [[(cup: Int, grid: Grid)]]
        init(count: Int) { rows = Array(repeating: [], count: count) }
        func store(_ hits: [(cup: Int, grid: Grid)], at row: Int) { lock.withLock { rows[row] = hits } }
        var all: [(cup: Int, grid: Grid)] { lock.withLock { rows.flatMap { $0 } } }
    }

    private static let cache = AimCache()

    /// 컵 구성별 겨냥. 여러 판이 동시에 물을 수 있어 잠근다.
    private final class AimCache: @unchecked Sendable {
        private let lock = NSLock()
        private var aims: [[Bool]: (dx: Int, power: Int)?] = [:]
        func value(for cups: [Bool]) -> (dx: Int, power: Int)?? { lock.withLock { aims[cups] } }
        func store(_ aim: (dx: Int, power: Int)?, for cups: [Bool]) { lock.withLock { aims[cups] = aim } }
    }

    /// 표준 정규분포 값 하나(Box–Muller).
    private static func gaussian(_ random: inout some RandomNumberGenerator) -> Double {
        let u1 = Double.random(in: Double.ulpOfOne..<1, using: &random)
        let u2 = Double.random(in: 0..<1, using: &random)
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}

private extension Int {
    func clamped(to range: ClosedRange<Int>) -> Int { Swift.min(Swift.max(self, range.lowerBound), range.upperBound) }
}
