import SwiftUI

/// 정산 안내 없이 결승 관전과 대기실 복귀 중 하나를 고른다.
struct TournamentEliminatedPopup: View {
    let winnerName: String
    let onWatch: () -> Void
    let onLeave: () -> Void
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .title3) private var titleSize: CGFloat = 20
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 17

    private var message: String {
        "\(winnerName)이 결승에 올라간다. 결승을 지켜보며 반응을 보낼 수 있다."
    }

    var body: some View {
        DimmedPopup(onDismiss: onLeave) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("준결승에서 졌다")
                        .font(.system(size: min(titleSize, 36), weight: .heavy, design: .rounded))
                        .foregroundStyle(theme.ivory)
                    Text(message)
                        .font(.system(size: min(bodySize, 32), weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.inkSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("tournament.eliminated")
                .accessibilityLabel("준결승에서 졌다. \(message)")
                VStack(spacing: 12) {
                    Button(action: onWatch) {
                        Text("결승 보기").frame(maxWidth: .infinity).brassButton(prominent: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tournament.watch")
                    Button(action: onLeave) {
                        Text("대기실로").frame(maxWidth: .infinity).brassButton(prominent: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tournament.leave")
                }
            }
        }
    }
}
