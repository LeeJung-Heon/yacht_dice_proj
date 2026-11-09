import SwiftUI

/// 컴퓨터 대전의 하루 보상을 모두 받았을 때 합계와 다시 받을 시간을 알린다.
struct RewardLimitView: View {
    let limit: RewardLimit
    let ink: Color
    let tint: Color
    let accessibilityPrefix: String

    var body: some View {
        VStack(spacing: 6) {
            Text("오늘 받을 수 있는 보상을 다 받았다")
                .font(.callout.weight(.semibold))
                .accessibilityIdentifier(accessibilityPrefix + ".title")
            Text("오늘 받은 보상 \(Won.text(limit.today)) / \(Won.text(limit.cap))")
                .font(.caption.weight(.semibold)).monospacedDigit()
                .accessibilityIdentifier(accessibilityPrefix + ".amount")
            ProgressView(value: Double(min(limit.today, limit.cap)), total: Double(max(limit.cap, 1)))
                .tint(tint).accessibilityHidden(true)
            Text("내일 0시에 다시 채워진다")
                .font(.caption2.weight(.medium))
                .accessibilityIdentifier(accessibilityPrefix + ".reset")
        }
        .foregroundStyle(ink)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}
