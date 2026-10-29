import SwiftUI

/// 결승 위에 얹는 관전 띠. 반응을 고르는 입력은 기존 게임과 같다.
struct SpectatorBanner: View {
    let onReact: (String) -> Void
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .caption) private var labelSize: CGFloat = 13

    var body: some View {
        HStack(spacing: 10) {
            Text("관전 중 · 결승")
                .font(.system(size: min(labelSize, 24), weight: .heavy, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(theme.ink)
            Spacer(minLength: 0)
            ReactionButton(canSend: true, send: onReact)
                .accessibilityIdentifier("spectator.react")
        }
        .padding(8)
        .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: ConcentricCard(innerRadius: 12, inset: 8).outerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("spectator.banner")
        .accessibilityLabel("관전 중 · 결승")
    }
}
