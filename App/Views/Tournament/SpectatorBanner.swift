import SwiftUI

/// 결승 위에 얹는 관전 띠. 반응을 고르는 입력은 기존 게임과 같다.
struct SpectatorBanner: View {
    var canSend = true
    var secondsRemaining = 0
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
            HStack(spacing: 6) {
                if secondsRemaining > 0 {
                    Text("\(secondsRemaining)초")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(theme.inkSecondary)
                        .accessibilityLabel("\(secondsRemaining)초 뒤에 다시 보낼 수 있다")
                        .accessibilityIdentifier("spectator.cooldown")
                }
                ReactionButton(canSend: canSend, send: onReact)
                    .accessibilityValue(secondsRemaining > 0 ? "\(secondsRemaining)초 뒤에 다시 보낼 수 있다" : "")
                    .accessibilityIdentifier("spectator.react")
            }
        }
        .padding(8)
        .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: ConcentricCard(innerRadius: 12, inset: 8).outerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("spectator.banner")
        .accessibilityLabel("관전 중 · 결승")
    }
}
