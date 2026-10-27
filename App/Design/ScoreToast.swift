import SwiftUI

/// 상대가 기록한 칸과 점수를 작은 카드로 알린다.
struct ScoreToast: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "pencil.and.list.clipboard").symbolVariant(.fill).foregroundStyle(theme.brass)
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink).monospacedDigit()
        }
        .paperCard(padding: 12)
        .padding(.horizontal, 24)
        .allowsHitTesting(false)
        .accessibilityIdentifier("score.toast")
        .accessibilityLabel(text)
    }
}
