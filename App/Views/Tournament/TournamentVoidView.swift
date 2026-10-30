import SwiftUI

/// 무효 사유와 실제 반환 상태를 읽고 대기실로 돌아가는 카드다.
struct TournamentVoidView: View {
    let presentation: TournamentPresentation
    let onDone: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var reason: String {
        let names = presentation.absentPlayers.compactMap { presentation.player($0)?.name }
        guard !names.isEmpty else { return "경기를 끝내지 못해 무효가 되었다" }
        return "불참한 참가자\n" + names.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 10) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "flag.slash.fill").accessibilityHidden(true)
                }
                Text("토너먼트가 무효가 되었다")
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("tournament.void")
            }
            .font(.system(.title3, design: .rounded, weight: .heavy))
            .foregroundStyle(theme.ink)
            Text(reason)
                .font(.callout.weight(.semibold))
                .foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tournament.void.reason")
            if presentation.moneyState != .none {
                VStack(alignment: .leading, spacing: 8) {
                    if case .refunded(_, let amount) = presentation.moneyState {
                        Text("내 판돈을 돌려받았다")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(theme.inkSecondary)
                            .accessibilityIdentifier("tournament.money.note")
                        Text("🪙 \(Won.text(amount))")
                            .font(.system(.title2, design: .rounded, weight: .heavy).monospacedDigit())
                            .foregroundStyle(theme.brass)
                            .accessibilityLabel(Won.text(amount))
                            .accessibilityIdentifier("tournament.pot")
                    } else {
                        Text("판돈 반환을 확인하고 있다")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(theme.inkSecondary)
                            .accessibilityIdentifier("tournament.money.note")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: ConcentricCards.buttonRadius))
            }
            Button(action: onDone) {
                Text("대기실로").frame(maxWidth: .infinity).brassButton()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tournament.void.leave")
        }
        .padding(16)
        .background(LobbyPalette.card, in: RoundedRectangle(cornerRadius: ConcentricCards.button(inset: 16).outerRadius))
        .environment(\.theme, Theme.felt)
    }
}
