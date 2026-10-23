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

    @Test("물결은 화면 폭 전체에 퍼진다")
    func 퍼짐() {
        let xs = ReactionFlood.particles(seed: 11).map(\.x)
        #expect(xs.min()! < 0.2 && xs.max()! > 0.8)
    }
}
