import Foundation
import GameCore

/// 고정된 당김점에서 한 발의 입력과 무풍 조준점을 구한다.
struct ArcheryAimSession {
    /// 상대에게는 조준 여부만 공유하고 조준점·각도·세기는 보내지 않는다.
    struct Live: Codable, Equatable { let aiming: Bool }
    var live: Live? { isDragging ? Live(aiming: true) : nil }

    struct Prediction {
        let impact: Archery.Impact?
        let ground: Archery.Frame?
    }

    let round: Int
    private(set) var canceled = false
    private(set) var isDragging = false
    private(set) var translation = CGSize.zero
    private(set) var origin = CGPoint.zero
    private(set) var elapsed: TimeInterval = 0
    private var scale: CGFloat = 1
    private var pullBeganAt: TimeInterval?
    private var calmFlight: Archery.Flight?

    init(round: Int) { self.round = round }
    var markerVisible: Bool { isDragging }

    var shot: Archery.Shot {
        let length = hypot(translation.width, translation.height)
        return .init(yaw: Int((-translation.width * 4).rounded()),
                     pitch: Int((translation.height * 4).rounded()),
                     power: min(1000, Int((length / 150 * 1000).rounded())),
                     holdMillis: min(60_000, Int((max(0, elapsed) * 1000).rounded())))
    }

    // 입력·타이머·발사에는 같은 단조 시계를 쓴다.
    mutating func begin(at point: CGPoint, anchor: CGPoint = .zero, scale: CGFloat = 1,
                        time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard !isDragging, point.x.isFinite, point.y.isFinite, anchor.x.isFinite, anchor.y.isFinite,
              scale.isFinite, scale > 0, time.isFinite else { return }
        origin = anchor; self.scale = scale; pullBeganAt = nil; elapsed = 0; translation = .zero
        calmFlight = nil; canceled = false; isDragging = true
        drag(to: point, time: time)
    }

    mutating func drag(to point: CGPoint, time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard isDragging, point.x.isFinite, point.y.isFinite, time.isFinite else { return }
        let dx = (point.x - origin.x) / scale, dy = (point.y - origin.y) / scale
        let length = hypot(dx, dy)
        guard length.isFinite else { return }
        let before = shot
        let clamp = length > 150 ? 150 / length : 1
        translation = CGSize(width: dx * clamp, height: dy * clamp)
        if pullBeganAt == nil && length >= 14 { pullBeganAt = time }
        tick(time: time)
        let after = shot
        if calmFlight == nil || before.yaw != after.yaw || before.pitch != after.pitch || before.power != after.power {
            // 손을 멈춘 동안에는 비행을 다시 적분하지 않고 흔들림만 더한다.
            calmFlight = Archery.simulate(after, distance: Archery.distance(round: round),
                                         wind: .init(x: 0, z: 0), jitter: .init(yaw: 0, pitch: 0))
        }
    }

    func prediction(seed: UInt32, turn: Int, time: TimeInterval? = nil) -> Prediction {
        if let time {
            var timed = self
            timed.tick(time: time)
            return timed.prediction(seed: seed, turn: turn)
        }
        guard isDragging, let calmFlight else { return Prediction(impact: nil, ground: nil) }
        let sway = Archery.sway(seed: seed, turn: turn, holdMillis: shot.holdMillis)
        if let point = calmFlight.impact {
            return Prediction(impact: .init(x: point.x + sway.x, y: point.y + sway.y), ground: nil)
        }
        // 과녁에 닿지 않는 짧은 발도 실제 무풍 낙하지점을 가리킨다.
        let ground = calmFlight.frames.last.map {
            Archery.Frame(step: $0.step, x: $0.x + sway.x, y: $0.y + sway.y, z: $0.z,
                          dx: $0.dx, dy: $0.dy, dz: $0.dz)
        }
        return Prediction(impact: nil, ground: ground)
    }

    mutating func tick(time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard isDragging, time.isFinite else { return }
        elapsed = pullBeganAt.map { min(60, max(0, time - $0)) } ?? 0
    }

    mutating func end(time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Archery.Shot? {
        guard isDragging else { return nil }
        tick(time: time)
        isDragging = false
        canceled = hypot(translation.width, translation.height) < 14
        return canceled ? nil : shot
    }

    mutating func cancel() {
        isDragging = false; canceled = true; translation = .zero; calmFlight = nil
    }
}
