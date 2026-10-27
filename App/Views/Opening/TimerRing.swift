import SwiftUI

/// 글자 없이 남은 비율을 그린다. 접근성 값만 남겨 매초 알리지 않는다.
struct TimerRing: View {
    let countdown: OpeningSession.Countdown?
    @Environment(\.theme) private var theme

    var body: some View {
        if let countdown {
            TimelineView(.animation(minimumInterval: 0.1)) { _ in
                let remaining = max(0, ContinuousClock.now.duration(to: countdown.deadline).seconds)
                let fraction = min(1, remaining / max(0.001, countdown.total.seconds))
                ZStack {
                    Circle().stroke(theme.brass.opacity(0.2), lineWidth: 4)
                    Circle().trim(from: 0, to: fraction).stroke(theme.brass, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 26, height: 26)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("남은 시간")
                .accessibilityValue("\(Int(ceil(remaining)))초")
            }
        }
    }
}

private extension Duration {
    var seconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
