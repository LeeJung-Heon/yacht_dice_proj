import Foundation
import GameCore

/// 3D 깃발과 같은 방향으로 화면의 바람 줄을 흘린다.
struct ArcheryWindVisual {
    struct Streak {
        let start: CGPoint
        let end: CGPoint
    }
    let direction: CGVector
    let strength: CGFloat
    let reduceMotion: Bool
    private let magnitude: CGFloat

    init(wind: Archery.Wind, reduceMotion: Bool) {
        let x = CGFloat(wind.x), y = -CGFloat(wind.z)
        magnitude = hypot(x, y) / 1000
        direction = magnitude > 0 ? CGVector(dx: x / (magnitude * 1000), dy: y / (magnitude * 1000)) : .zero
        strength = min(1, magnitude / 4)
        self.reduceMotion = reduceMotion
    }
    var animates: Bool { magnitude > 0 && !reduceMotion }
    var streakCount: Int { magnitude == 0 ? 0 : 4 + Int((strength * 4).rounded()) }
    var speed: CGFloat { 18 + 54 * strength }
    var length: CGFloat { 16 + 50 * strength }
    static func description(wind: Archery.Wind) -> String {
        let speed = hypot(Double(wind.x), Double(wind.z)) / 1000
        guard speed > 0 else { return "무풍" }
        let horizontal = wind.x == 0 ? "" : wind.x > 0 ? "오른쪽" : "왼쪽"
        let depth = wind.z == 0 ? "" : wind.z > 0 ? "앞쪽" : "뒤쪽"
        let direction = [horizontal, depth].filter { !$0.isEmpty }.joined(separator: " ")
        return String(format: "%@, 초속 %.1f미터", direction, speed)
    }

    func streaks(in size: CGSize, time: TimeInterval) -> [Streak] {
        guard animates, size.width > 0, size.height > 0 else { return [] }
        let drawLength = min(length, max(1, min(size.width - 32, size.height * 0.45)))
        let dx = direction.dx * drawLength, dy = direction.dy * drawLength
        let left = 16 + max(0, -dx), right = size.width - 16 - max(0, dx)
        let top = size.height * 0.47 + max(0, -dy), bottom = size.height * 0.94 - max(0, dy)
        func wrap(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
            let span = max(1, upper - lower)
            let offset = value.truncatingRemainder(dividingBy: span)
            return lower + (offset < 0 ? offset + span : offset)
        }
        return (0..<streakCount).map { index in
            let x = CGFloat((index * 73 + 29) % 97) / 97 * (right - left)
            let y = (CGFloat(index) + 0.35) / CGFloat(streakCount) * (bottom - top)
            let start = CGPoint(x: wrap(x + CGFloat(time) * speed * direction.dx, lower: left, upper: right),
                                y: wrap(y + CGFloat(time) * speed * direction.dy, lower: top, upper: bottom))
            return Streak(start: start, end: CGPoint(x: start.x + dx, y: start.y + dy))
        }
    }
}
