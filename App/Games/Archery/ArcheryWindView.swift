import SwiftUI
import GameCore

/// 바람이 있을 때만 작은 Canvas를 30Hz로 갱신한다. 동작 줄이기에는 시간축이 없다.
struct ArcheryWindView: View {
    let wind: Archery.Wind
    let target: CGRect
    let reduceMotion: Bool
    var active = true
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let visual = ArcheryWindVisual(wind: wind, reduceMotion: reduceMotion)
        Group {
            if visual.animates && active {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    drawing(visual, time: timeline.date.timeIntervalSinceReferenceDate)
                }
            } else {
                drawing(visual, time: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("바람 깃발")
        .accessibilityValue(visual.animates ? "펄럭임" : "정지")
        .accessibilityIdentifier("archery.wind.flag")
    }

    private func drawing(_ visual: ArcheryWindVisual, time: TimeInterval) -> some View {
        Canvas { context, size in
            for streak in visual.streaks(in: size, time: time) {
                var path = Path(); path.move(to: streak.start); path.addLine(to: streak.end)
                context.stroke(path, with: .color(theme.ivory.opacity(0.12 + Double(visual.strength) * 0.08)),
                               style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }
            // 멀어진 과녁 옆에서도 깃발은 읽을 수 있는 화면 크기를 유지한다.
            let base = ArcheryWindVisual.flagBase(target: target, in: size, largeType: typeSize.isAccessibilitySize)
            let top = CGPoint(x: base.x, y: base.y - 58)
            var pole = Path(); pole.move(to: base); pole.addLine(to: CGPoint(x: top.x, y: top.y - 3))
            context.stroke(pole, with: .color(theme.brassDeep), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            let points = visual.flag(time: time).map { CGPoint(x: top.x + $0.x, y: top.y + $0.y) }
            var cloth = Path(); cloth.addLines(points); cloth.closeSubpath()
            context.fill(cloth, with: .color(theme.brass))
            context.stroke(cloth, with: .color(theme.ivory.opacity(0.55)), lineWidth: 1)
        }
    }
}
