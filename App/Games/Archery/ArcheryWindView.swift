import SwiftUI
import GameCore

/// 바람이 있을 때만 작은 Canvas를 30Hz로 갱신한다. 동작 줄이기에는 시간축이 없다.
struct ArcheryWindView: View {
    let wind: Archery.Wind
    let reduceMotion: Bool
    var active = true
    @Environment(\.theme) private var theme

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
        .accessibilityHidden(true)
    }

    private func drawing(_ visual: ArcheryWindVisual, time: TimeInterval) -> some View {
        Canvas { context, size in
            for streak in visual.streaks(in: size, time: time) {
                var path = Path(); path.move(to: streak.start); path.addLine(to: streak.end)
                context.stroke(path, with: .color(theme.ivory.opacity(0.12 + Double(visual.strength) * 0.08)),
                               style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }
        }
    }
}
