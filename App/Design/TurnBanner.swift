import SwiftUI

/// 턴이 바뀔 때 화면 가운데에 잠깐 뜨는 카드다.
struct TurnBanner: View {
    @Environment(\.theme) private var theme
    let text: String
    var identifier = "turn.banner"

    var body: some View {
        Text(text)
            .font(.system(.title, design: .rounded, weight: .heavy))
            .foregroundStyle(theme.ivory)
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
            .paperCard(padding: 0)
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(theme.brass, lineWidth: 2))
            .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
            .allowsHitTesting(false)
            .accessibilityIdentifier(identifier)
            .accessibilityLabel(text)
    }
}
