import GameCore

/// 예상 탄착점을 중심으로 옮긴 뒤 단계별 조준 오차를 더한다.
public enum ArcheryBot {
    public static func move(for state: Archery.State, level: BotLevel,
                            using random: inout some RandomNumberGenerator) -> Archery.Move {
        guard let seed = state.seed else { return .start(seed: UInt32(truncatingIfNeeded: random.next()), firstSeat: 0) }
        let wind = Archery.wind(seed: seed, round: state.round, turn: state.turnIndex)
        let fraction: Int
        let spread: Int
        switch level {
        case .easy: fraction = 0; spread = 160
        case .normal: fraction = 1; spread = 75
        case .hard: fraction = 2; spread = 32
        }
        let compensated = Archery.Wind(x: wind.x * fraction / 2, z: wind.z * fraction / 2)
        let aim = centered(round: state.round, wind: compensated)
        return .shoot(.init(yaw: aim.yaw + Int.random(in: -spread...spread, using: &random),
                            pitch: aim.pitch + Int.random(in: -spread...spread, using: &random),
                            power: aim.power, holdMillis: Int.random(in: 900...1100, using: &random)))
    }

    /// 조준할 때만 두 축을 이분 탐색한다. 로그에는 결과 각도만 들어간다.
    private static func centered(round: Int, wind: Archery.Wind) -> Archery.Shot {
        let power = round <= 1 ? 450 : round == 2 ? 650 : 850
        var yaw = 0, pitch = 0
        for _ in 0..<2 {
            var low = 0, high = 2500
            while low < high {
                let mid = low + (high - low) / 2
                let shot = Archery.Shot(yaw: yaw, pitch: mid, power: power, holdMillis: 1000)
                if let impact = Archery.predictedImpact(shot, round: round, wind: wind), impact.y >= 0 {
                    high = mid
                } else { low = mid + 1 }
            }
            pitch = low
            low = -1000; high = 1000
            while low < high {
                let mid = low + (high - low) / 2
                let shot = Archery.Shot(yaw: mid, pitch: pitch, power: power, holdMillis: 1000)
                if let impact = Archery.predictedImpact(shot, round: round, wind: wind), impact.x >= 0 {
                    high = mid
                } else { low = mid + 1 }
            }
            yaw = low
        }
        return .init(yaw: yaw, pitch: pitch, power: power, holdMillis: 1000)
    }
}
