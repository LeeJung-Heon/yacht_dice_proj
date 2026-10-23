import Foundation
import CoreGraphics

/// 아이메시지 화면 효과처럼 고른 이모지 여러 개가 화면 아래에서 위로 물밀듯이 올라오는 물결.
/// 입자의 자리·늦춤·크기는 반응마다 정해진 씨앗에서 나오고, 그 시각의 자리는 흐른 시간만으로 정한다. 순수 계산이라 테스트한다.
enum ReactionFlood {
    struct Particle: Equatable {
        /// 화면 폭에서의 가로 위치(0…1).
        let x: Double
        /// 물결이 시작된 뒤 이 입자가 출발하기까지(초).
        let delay: Double
        /// 화면 아래에서 위까지 오르는 데 걸리는 시간(초).
        let duration: Double
        /// 글자 크기(pt).
        let size: Double
        /// 오르며 좌우로 흔들리는 폭(pt)과 위상.
        let sway: Double
        let phase: Double
    }

    struct Placement: Equatable {
        let point: CGPoint
        let size: Double
        let opacity: Double
    }

    /// 코어 애니메이션에 넘길 한 입자의 키프레임. `times`는 오르는 동안을 0…1로 나눈 시각이고, `scales`는 입자 글자 크기에 곱한다.
    struct Keyframes: Equatable {
        let times: [Double]
        let points: [CGPoint]
        let opacities: [Double]
        let scales: [Double]
    }

    static let count = 28
    /// 마지막 입자가 화면 위로 사라지기까지. 늦춤의 최댓값과 오르는 시간의 최댓값을 더한 것이다.
    static let totalDuration: Double = 3.2
    private static let maxDelay = 0.9
    private static let shortest = 1.6, longest = 2.3

    static func particles(seed: UInt64) -> [Particle] {
        var random = SplitMix64(state: seed)
        return (0..<count).map { index in
            // 폭을 입자 수만큼 칸으로 나눠 칸마다 하나씩 두어 한쪽에 몰리지 않고 화면 전체에 퍼진다.
            Particle(x: (Double(index) + random.unit()) / Double(count),
                     delay: random.unit() * maxDelay,
                     duration: shortest + random.unit() * (longest - shortest),
                     size: 34 + random.unit() * 40,
                     sway: 8 + random.unit() * 18,
                     phase: random.unit() * 2 * .pi)
        }
    }

    /// 반응마다 다른 물결이 되도록 식별자에서 씨앗을 뽑는다.
    static func seed(_ id: UUID) -> UInt64 {
        withUnsafeBytes(of: id.uuid) { bytes in
            bytes.enumerated().reduce(UInt64(0)) { $0 ^ (UInt64($1.element) << (8 * UInt64($1.offset % 8))) }
        }
    }

    /// 물결이 시작된 뒤 `time`초에 입자를 그릴 자리. 아직 출발하지 않았거나 화면 위로 사라졌으면 nil.
    /// 화면 아래 가장자리 바로 밑에서 출발해 위 가장자리 너머로 사라지고, 처음과 끝에서 흐려진다.
    static func placement(of particle: Particle, at time: Double, in size: CGSize) -> Placement? {
        let t = (time - particle.delay) / particle.duration
        // 끝 시각을 늦춤과 오르는 시간의 합으로 다시 나누면 1을 아주 조금 넘을 수 있어 그만큼은 끝으로 본다.
        guard t >= 0, t <= 1 + 1e-9 else { return nil }
        return place(particle, at: min(t, 1), in: size)
    }

    /// 오르는 동안을 `steps`칸으로 고르게 나눈 키프레임. 칸 사이는 코어 애니메이션이 이어 그린다.
    static func keyframes(of particle: Particle, in size: CGSize, steps: Int) -> Keyframes {
        let times = (0...steps).map { Double($0) / Double(steps) }
        let places = times.map { place(particle, at: $0, in: size) }
        return Keyframes(times: times, points: places.map(\.point), opacities: places.map(\.opacity),
                         scales: places.map { $0.size / particle.size })
    }

    /// 오르는 동안의 비율 `t`(0…1)에서의 자리.
    private static func place(_ particle: Particle, at t: Double, in size: CGSize) -> Placement {
        let travel = Double(size.height) + 2 * particle.size
        let y = Double(size.height) + particle.size - t * travel
        let x = particle.x * Double(size.width) + sin(particle.phase + t * 3 * .pi) * particle.sway
        let opacity = t < 0.1 ? t / 0.1 : (t > 0.85 ? (1 - t) / 0.15 : 1)
        return Placement(point: CGPoint(x: x, y: y), size: particle.size * (0.9 + 0.2 * t), opacity: min(1, max(0, opacity)))
    }
}

/// 씨앗 하나로 늘 같은 수열을 내는 작은 난수기.
private struct SplitMix64 {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 이상 1 미만.
    mutating func unit() -> Double { Double(next() >> 11) / Double(UInt64(1) << 53) }
}
