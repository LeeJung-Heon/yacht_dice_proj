import SwiftUI

/// 온라인 판의 기준 금액을 머리에 보인다. 판 안에서 모인 칩과 구별한다.
struct MatchStakeChip: View {
    let game: GameID
    let stake: Int?
    @Environment(\.theme) private var theme

    var body: some View {
        if let stake {
            let label = StakeRules.label(for: game, stake: stake)
            Text(label)
                .font(.caption2.weight(.semibold)).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .foregroundStyle(theme.ink)
                .background(theme.plate, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel(label.replacingOccurrences(of: " · ", with: ", "))
                .accessibilityIdentifier("match.stake")
        }
    }
}
