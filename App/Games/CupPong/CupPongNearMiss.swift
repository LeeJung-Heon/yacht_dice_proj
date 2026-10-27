import Foundation
import GameCore

/// 아깝게 빗나간 슛. 공이 컵 테두리나 벽에 맞고 튕겨 나갔거나 남은 컵 바로 옆에 떨어진 경우다.
/// 손을 놓는 순간 공의 전체 궤적이 계산되어 있으므로 던지기 시작 전에 알고, 두 화면이 같은 구간을 느리게 보인다.
/// 순수 계산이라 테스트한다.
struct CupPongNearMiss: Equatable {
    /// 카메라가 다가갈 컵.
    let cup: Int
    /// 느리게 보일 구간(시뮬레이션 스텝).
    let startStep: Int
    let endStep: Int

    /// 느린 구간은 이 배수로 늘인다.
    static let slowFactor = 4
    /// 접촉이나 착지 앞뒤로 함께 늦추는 여유. 0.25초.
    static let margin = CupPong.stepsPerSecond / 4

    /// 아까운 슛이면 다가갈 컵과 늦출 구간을 준다. 넣은 공이거나 컵에서 먼 슛이면 nil.
    /// "바로 옆"은 공이 테이블에 처음 떨어진 자리가 남은 컵 테두리에서 컵 반지름 하나 이내인 것이다.
    static func detect(_ simulation: CupPong.Simulation, cups: [Bool]) -> CupPongNearMiss? {
        guard simulation.landing.cup == nil else { return nil }
        let contacts = simulation.events.compactMap { event -> (step: Int, cup: Int)? in
            switch event.kind {
            case .rim(let cup), .cupWall(let cup): (event.step, cup)
            default: nil
            }
        }
        if let first = contacts.first, let last = contacts.last {
            return window(cup: first.cup, from: first.step, to: last.step, total: simulation.steps)
        }
        guard let bounce = simulation.events.first(where: { $0.kind == .tableBounce }),
              let frame = simulation.frames.last(where: { $0.step <= bounce.step }) else { return nil }
        let nearest = CupPong.cupCenters.indices
            .filter { cups.indices.contains($0) && cups[$0] }
            .map { cup -> (cup: Int, distance: Double) in
                let center = CupPong.cupCenters[cup]
                return (cup, hypot(Double(frame.x - center.x), Double(frame.y - center.y)))
            }
            .min { $0.distance < $1.distance }
        guard let nearest, nearest.distance <= Double(2 * CupPong.cupRadius) else { return nil }
        return window(cup: nearest.cup, from: bounce.step, to: bounce.step, total: simulation.steps)
    }

    private static func window(cup: Int, from first: Int, to last: Int, total: Int) -> CupPongNearMiss {
        CupPongNearMiss(cup: cup, startStep: max(0, first - margin), endStep: min(total, last + margin))
    }

    private var start: Double { Double(startStep) / Double(CupPong.stepsPerSecond) }
    private var length: Double { Double(endStep - startStep) / Double(CupPong.stepsPerSecond) }
    private var slowLength: Double { length * Double(Self.slowFactor) }

    /// 벽시계로 흐른 초에 그릴 시뮬레이션 초. 느린 구간 안에서는 1/4로 흐르고 그 뒤는 늘어난 만큼 밀린다.
    func simulationSeconds(atWall seconds: Double) -> Double {
        if seconds < start { return seconds }
        if seconds < start + slowLength { return start + (seconds - start) / Double(Self.slowFactor) }
        return seconds - slowLength + length
    }

    /// 느린 구간을 포함한 전체 재생 길이(초).
    func wallDuration(totalSteps: Int) -> Double {
        Double(totalSteps) / Double(CupPong.stepsPerSecond) + slowLength - length
    }

    /// 벽시계 초가 느린 구간 안인가.
    func isSlow(atWall seconds: Double) -> Bool {
        seconds >= start && seconds < start + slowLength
    }
}
