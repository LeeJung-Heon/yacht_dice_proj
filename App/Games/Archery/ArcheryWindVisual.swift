import Foundation
import GameCore

/// 3D 효과 없이 깃발과 몇 개의 선에 같은 화면 바람을 적용한다.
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
    var flutterFrequency: CGFloat { 0.7 + 2.4 * strength }
    var flagTip: CGPoint {
        magnitude == 0 ? CGPoint(x: 0, y: 27) : CGPoint(x: direction.dx * (16 + 32 * strength), y: direction.dy * (16 + 32 * strength))
    }

    static func flagBase(target: CGRect, in size: CGSize, largeType: Bool) -> CGPoint {
        CGPoint(x: largeType ? size.width - 60 : min(size.width - 60, target.maxX + 42), y: target.maxY + 8)
    }

    /// 깃대의 꼭대기를 원점으로 한 천의 둘레다. 무풍에는 옆으로 펴지지 않는다.
    func flag(time: TimeInterval) -> [CGPoint] {
        guard magnitude > 0 else { return [.zero, CGPoint(x: 6, y: 8), CGPoint(x: 5, y: 27), CGPoint(x: 0, y: 22)] }
        let wave = animates ? sin(time * Double(flutterFrequency) * 2 * .pi) * Double(1 + 3 * strength) : 0
        let tip = flagTip
        let sign: CGFloat = direction.dx < 0 ? -1 : 1
        let side = CGVector(dx: -direction.dy * sign, dy: direction.dx * sign)
        func point(_ fraction: CGFloat, _ width: CGFloat) -> CGPoint {
            CGPoint(x: tip.x * fraction + side.dx * width, y: tip.y * fraction + side.dy * width)
        }
        return [.zero, point(0.5, CGFloat(wave)), point(1, CGFloat(-wave)),
                point(1, 12 + CGFloat(-wave)), point(0.5, 14 + CGFloat(wave)), point(0, 14)]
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
