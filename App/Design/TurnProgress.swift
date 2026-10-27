import SwiftUI

/// 지난 턴은 강조색, 남은 턴은 보조 면으로 표시한다.
struct TurnProgress: View {
    @Environment(\.theme) private var theme
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<total, id: \.self) { index in
                Capsule()
                    .fill(index < current ? theme.brass : theme.raised)
                    .frame(height: 4)
            }
        }
        .accessibilityHidden(true)
    }
}
