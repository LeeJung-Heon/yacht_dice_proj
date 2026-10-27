extension Archery {
    public static let targetHeight = 1500

    /// 위치는 mm, 방향은 mm/s 속도 벡터로 담아 화면에서만 정규화한다.
    public struct Frame: Equatable, Sendable {
        public let step: Int
        public let x: Int
        public let y: Int
        public let z: Int
        public let dx: Int
        public let dy: Int
        public let dz: Int
        public init(step: Int, x: Int, y: Int, z: Int, dx: Int, dy: Int, dz: Int) {
            self.step = step; self.x = x; self.y = y; self.z = z
            self.dx = dx; self.dy = dy; self.dz = dz
        }
    }

    public struct Flight: Equatable, Sendable {
        public let frames: [Frame]
        public let impact: Impact?
        public let steps: Int
    }

    public struct Jitter: Equatable, Sendable {
        public let yaw: Int
        public let pitch: Int
        public init(yaw: Int, pitch: Int) { self.yaw = yaw; self.pitch = pitch }
    }

    /// 삼각함수도 백만 배 정수로 계산해 기기의 부동소수점 연산에 의존하지 않는다.
    private static func sine(_ centidegrees: Int) -> Int {
        let scale = 1_000_000
        let x = centidegrees * 3_141_593 / 18_000
        var term = x
        var sum = x
        for n in 1...8 {
            term = -(term * x / scale) * x / scale / ((2 * n) * (2 * n + 1))
            sum += term
        }
        return sum
    }

    /// 1/1000mm와 초당 240단계로 중력과 공기 저항을 적분한다.
    public static func simulate(_ shot: Shot, distance: Int, wind: Wind, jitter: Jitter) -> Flight {
        guard valid(shot), (1...100_000).contains(distance),
              (-10_000...10_000).contains(wind.x), (-10_000...10_000).contains(wind.z),
              (-1000...1000).contains(jitter.yaw), (-1000...1000).contains(jitter.pitch)
        else { return Flight(frames: [], impact: nil, steps: 0) }
        let scale = 1000
        let trigScale = 1_000_000
        let yaw = shot.yaw + jitter.yaw, pitch = shot.pitch + jitter.pitch
        let speed = (8000 + shot.power * 52) * scale
        let horizontal = speed * sine(9000 - pitch) / trigScale
        var vx = horizontal * sine(yaw) / trigScale
        var vy = speed * sine(pitch) / trigScale
        var vz = horizontal * sine(9000 - yaw) / trigScale
        var x = 0, y = targetHeight * scale, z = 0
        let plane = distance * scale
        var frames: [Frame] = []
        func frame(_ step: Int) -> Frame {
            Frame(step: step, x: x / scale, y: y / scale, z: z / scale,
                  dx: vx / scale, dy: vy / scale, dz: vz / scale)
        }
        frames.append(frame(0))
        for step in 1...2400 {
            let oldX = x, oldY = y, oldZ = z
            vx += (wind.x * scale - vx) / 8 / 240
            vz += (wind.z * scale - vz) / 8 / 240
            vy -= 9_810 * scale / 240 + vy / 8 / 240
            x += vx / 240; y += vy / 240; z += vz / 240
            if z >= plane, z > oldZ {
                // 한 단계 안에서도 과녁 면을 통과한 순간을 보간한다.
                let numerator = plane - oldZ, denominator = z - oldZ
                x = oldX + (x - oldX) * numerator / denominator
                y = oldY + (y - oldY) * numerator / denominator
                z = plane
                frames.append(frame(step))
                return Flight(frames: frames, impact: y > 0 ? Impact(x: x / scale, y: y / scale - targetHeight) : nil, steps: step)
            }
            if y <= 0 {
                let numerator = oldY, denominator = oldY - y
                x = oldX + (x - oldX) * numerator / denominator
                z = oldZ + (z - oldZ) * numerator / denominator
                y = 0
                frames.append(frame(step))
                return Flight(frames: frames, impact: nil, steps: step)
            }
            if step.isMultiple(of: 4) { frames.append(frame(step)) }
        }
        return Flight(frames: frames, impact: nil, steps: 2400)
    }

    /// 과녁 위 mm로 정한 흔들림을 화면과 발사가 함께 쓴다. 두 삼각파는 프레임 사이에도 연속이다.
    public static func sway(seed: UInt32, turn: Int, holdMillis: Int) -> Impact {
        let hold = min(60_000, max(0, holdMillis))
        let amplitude = min(180, max(0, hold - 2000) * 60 / 1000)
        let phase = mixed(UInt64(seed) ^ (UInt64(clamping: turn) &* 0x9e3779b9))
        func wave(_ period: Int, _ offset: Int) -> Int {
            let t = (hold + offset) % period
            return (abs(t - period / 2) * 4 * 1000 / period - 1000) * amplitude / 1000
        }
        return Impact(x: wave(1600, Int(phase % 1600)), y: wave(1900, Int(mixed(phase) % 1900)))
    }

    /// 작은 각도 범위에서 mm 오차를 1/100도 정수로 바꾼다. 거리가 세 배여도 과녁 위 오차는 같다.
    public static func angularOffset(_ offset: Impact, distance: Int) -> Jitter {
        let denominator = max(1, distance) * 100
        func angle(_ value: Int) -> Int {
            (value * 572_958 + (value >= 0 ? denominator / 2 : -denominator / 2)) / denominator
        }
        return Jitter(yaw: angle(offset.x), pitch: angle(offset.y))
    }

    public static func jitter(seed: UInt32, turn: Int, holdMillis: Int, distance: Int) -> Jitter {
        let hold = min(60_000, max(0, holdMillis))
        let drift = sway(seed: seed, turn: turn, holdMillis: hold)
        let random = mixed(UInt64(seed) ^ (UInt64(clamping: turn) &* 0x9e3779b9) ^ (UInt64(hold) &* 0x85ebca6b))
        // 보이지 않는 손떨림은 축마다 80mm 이내이며 거리나 오래 당긴 시간으로 늘지 않는다.
        let offset = Impact(x: drift.x + Int(random % 161) - 80,
                            y: drift.y + Int(mixed(random) % 161) - 80)
        return angularOffset(offset, distance: distance)
    }

    public static func predictedImpact(_ shot: Shot, round: Int, wind: Wind) -> Impact? {
        simulate(shot, distance: distance(round: round), wind: wind, jitter: Jitter(yaw: 0, pitch: 0)).impact
    }

    static func resolve(_ shot: Shot, in state: State) -> (flight: Flight, points: Int, centerDistance: Int) {
        let seed = state.seed ?? 0
        let flight = simulate(shot, distance: distance(round: state.round),
                              wind: wind(seed: seed, round: state.round, turn: state.turnIndex),
                              jitter: jitter(seed: seed, turn: state.turnIndex, holdMillis: shot.holdMillis, distance: distance(round: state.round)))
        let scored = score(impact: flight.impact)
        return (flight, scored.points, scored.centerDistance)
    }
}
