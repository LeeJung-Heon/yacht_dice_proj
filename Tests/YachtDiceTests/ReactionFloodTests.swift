import Testing
import Foundation
@testable import YachtDice

@Suite("이모지 물결")
struct ReactionFloodTests {
    private let screen = CGSize(width: 390, height: 844)

    @Test("같은 씨앗이면 같은 입자이고 입자는 화면 폭 안에서 시작한다")
    func 입자() {
        let a = ReactionFlood.particles(seed: 42), b = ReactionFlood.particles(seed: 42), c = ReactionFlood.particles(seed: 7)
        #expect(a == b && a != c)
        #expect(a.count == ReactionFlood.count)
        #expect(a.allSatisfy { (0...1).contains($0.x) && $0.delay + $0.duration <= ReactionFlood.totalDuration })
    }

    @Test("처음에는 모두 화면 아래에 있고 끝나면 모두 화면 위로 사라진다")
    func 오르기() {
        for particle in ReactionFlood.particles(seed: 3) {
            if let start = ReactionFlood.placement(of: particle, at: particle.delay, in: screen) {
                #expect(start.point.y >= screen.height, "시작할 때 화면 안에 있다: \(start.point)")
            }
            #expect(ReactionFlood.placement(of: particle, at: particle.delay - 0.01, in: screen) == nil)
            #expect(ReactionFlood.placement(of: particle, at: particle.delay + particle.duration + 0.01, in: screen) == nil)
            let middle = ReactionFlood.placement(of: particle, at: particle.delay + particle.duration / 2, in: screen)
            #expect(middle.map { (0...screen.height).contains($0.point.y) } == true, "가운데쯤 화면 안을 지나지 않는다")
        }
    }

    @Test("코어 애니메이션 키프레임은 입자의 오르는 동안을 고르게 나눈 자리와 같다")
    func 키프레임() {
        for particle in ReactionFlood.particles(seed: 5) {
            let frames = ReactionFlood.keyframes(of: particle, in: screen, steps: 24)
            #expect(frames.times.count == 25 && frames.points.count == 25 && frames.opacities.count == 25 && frames.scales.count == 25)
            #expect(frames.times.first == 0 && frames.times.last == 1)
            #expect(zip(frames.times, frames.times.dropFirst()).allSatisfy { $0 < $1 })
            // 시작과 끝은 보이지 않아 나타나고 사라지는 자리에서 툭 튀지 않는다.
            #expect(frames.opacities.first == 0 && frames.opacities.last == 0)
            for (index, time) in frames.times.enumerated() {
                let place = ReactionFlood.placement(of: particle, at: particle.delay + time * particle.duration, in: screen)!
                #expect(abs(frames.points[index].x - place.point.x) < 0.001 && abs(frames.points[index].y - place.point.y) < 0.001)
                #expect(abs(frames.opacities[index] - place.opacity) < 0.001)
                #expect(abs(frames.scales[index] * particle.size - place.size) < 0.001)
            }
        }
    }

    @Test("물결은 화면 폭 전체에 퍼진다")
    func 퍼짐() {
        let xs = ReactionFlood.particles(seed: 11).map(\.x)
        #expect(xs.min()! < 0.2 && xs.max()! > 0.8)
    }
}
