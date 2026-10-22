import Testing
import Foundation
import GameCore
@testable import YachtDice

@Suite("컵퐁 - 아까운 슛")
@MainActor
struct CupPongNearMissTests {
    private let full = Array(repeating: true, count: CupPong.cupCount)

    /// 조건에 맞는 던지기를 격자에서 찾는다. 규칙이 정한 물리라 결과가 늘 같다.
    private func findShot(_ matches: (CupPong.Simulation) -> Bool) -> CupPong.Simulation? {
        for power in stride(from: 300, through: 800, by: 10) {
            for dx in stride(from: -500, through: 500, by: 20) {
                let simulation = CupPong.simulate(CupPong.Shot(dx: dx, power: power), against: full)
                if matches(simulation) { return simulation }
            }
        }
        return nil
    }

    private func contacts(_ simulation: CupPong.Simulation) -> [(step: Int, cup: Int)] {
        simulation.events.compactMap { event in
            switch event.kind {
            case .rim(let cup), .cupWall(let cup): (event.step, cup)
            default: nil
            }
        }
    }

    private func firstBounce(_ simulation: CupPong.Simulation) -> CupPong.Frame? {
        guard let bounce = simulation.events.first(where: { $0.kind == .tableBounce }) else { return nil }
        return simulation.frames.last { $0.step <= bounce.step }
    }

    private func distanceToNearestCup(_ frame: CupPong.Frame) -> (cup: Int, distance: Double) {
        CupPong.cupCenters.indices.map { cup in
            let center = CupPong.cupCenters[cup]
            return (cup, hypot(Double(frame.x - center.x), Double(frame.y - center.y)))
        }.min { $0.distance < $1.distance }!
    }

    @Test("넣은 공은 아까운 슛이 아니다")
    func 넣은_공() {
        let sunk = CupPong.simulate(CupPongMatchTests.winningShots[0], against: full)
        #expect(sunk.landing.cup != nil)
        #expect(CupPongNearMiss.detect(sunk, cups: full) == nil)
    }

    @Test("테두리나 컵 벽에 맞고 빗나가면 첫 접촉 컵으로 다가가고 접촉 앞뒤 0.25초를 느리게 보인다")
    func 테두리() throws {
        let simulation = try #require(findShot { $0.landing.cup == nil && !contacts($0).isEmpty }, "테두리에 맞고 빗나가는 던지기를 찾지 못했다")
        let touched = contacts(simulation)
        let nearMiss = try #require(CupPongNearMiss.detect(simulation, cups: full))
        #expect(nearMiss.cup == touched.first!.cup)
        #expect(nearMiss.startStep == max(0, touched.first!.step - CupPong.stepsPerSecond / 4))
        #expect(nearMiss.endStep == min(simulation.steps, touched.last!.step + CupPong.stepsPerSecond / 4))
    }

    @Test("테두리에 닿지 않고 남은 컵 바로 옆에 떨어지면 가장 가까운 컵으로 다가간다")
    func 바로_옆() throws {
        let simulation = try #require(findShot { simulation in
            guard simulation.landing.cup == nil, contacts(simulation).isEmpty, let frame = firstBounce(simulation) else { return false }
            return distanceToNearestCup(frame).distance <= Double(2 * CupPong.cupRadius)
        }, "컵 옆에 떨어지는 던지기를 찾지 못했다")
        let frame = try #require(firstBounce(simulation))
        let nearMiss = try #require(CupPongNearMiss.detect(simulation, cups: full))
        #expect(nearMiss.cup == distanceToNearestCup(frame).cup)
        let bounce = simulation.events.first { $0.kind == .tableBounce }!.step
        #expect(nearMiss.startStep == max(0, bounce - CupPong.stepsPerSecond / 4))
        #expect(nearMiss.endStep == min(simulation.steps, bounce + CupPong.stepsPerSecond / 4))
    }

    @Test("컵에서 멀리 떨어지면 아까운 슛이 아니다")
    func 멀리() throws {
        let simulation = try #require(findShot { simulation in
            guard simulation.landing.cup == nil, contacts(simulation).isEmpty, let frame = firstBounce(simulation) else { return false }
            return distanceToNearestCup(frame).distance > Double(4 * CupPong.cupRadius)
        })
        #expect(CupPongNearMiss.detect(simulation, cups: full) == nil)
    }

    @Test("이미 빈 컵 옆에 떨어진 것은 아깝지 않다")
    func 빈_컵_옆() throws {
        let simulation = try #require(findShot { simulation in
            guard simulation.landing.cup == nil, contacts(simulation).isEmpty, let frame = firstBounce(simulation) else { return false }
            return distanceToNearestCup(frame).distance <= Double(2 * CupPong.cupRadius)
        })
        let frame = try #require(firstBounce(simulation))
        var cups = full
        // 착지점에서 반지름 둘 안의 컵을 모두 비우면 남은 컵은 모두 기준 밖이다.
        for cup in CupPong.cupCenters.indices {
            let center = CupPong.cupCenters[cup]
            if hypot(Double(frame.x - center.x), Double(frame.y - center.y)) <= Double(2 * CupPong.cupRadius) { cups[cup] = false }
        }
        #expect(CupPongNearMiss.detect(simulation, cups: cups) == nil)
    }

    @Test("느린 구간은 네 배로 늘어나고 그 앞뒤는 그대로 흐른다")
    func 시간_늘이기() {
        // 1초~2초 구간(스텝 240~480)을 1/4로 늦춘다. 전체 3초짜리 던지기.
        let nearMiss = CupPongNearMiss(cup: 0, startStep: 240, endStep: 480)
        #expect(nearMiss.simulationSeconds(atWall: 0.5) == 0.5)
        #expect(nearMiss.simulationSeconds(atWall: 1) == 1)
        #expect(nearMiss.simulationSeconds(atWall: 3) == 1.5)
        #expect(nearMiss.simulationSeconds(atWall: 5) == 2)
        #expect(nearMiss.simulationSeconds(atWall: 6) == 3)
        #expect(nearMiss.wallDuration(totalSteps: 720) == 6)
        #expect(!nearMiss.isSlow(atWall: 0.99) && nearMiss.isSlow(atWall: 1) && nearMiss.isSlow(atWall: 4.99) && !nearMiss.isSlow(atWall: 5))
    }
}
