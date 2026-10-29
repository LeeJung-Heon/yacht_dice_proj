import SwiftUI

/// 허브 프로필 단추 아래의 잔액 칩. 누르면 지갑 내역이 열린다.
struct BalanceChip: View {
    let balance: Int
    @Environment(\.theme) private var theme
    @Environment(\.isNarrowScreen) private var narrowScreen
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationLink(value: WalletRoute.wallet) {
            HStack(spacing: 5) {
                Text("🪙").accessibilityHidden(true)
                Text(Won.text(balance)).monospacedDigit()
                    .minimumScaleFactor(narrowScreen && typeSize.isAccessibilitySize ? 0.5 : 1)
            }
            .font(.caption.weight(.heavy))
            .foregroundStyle(theme.brass)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(theme.plate, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.brass, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("잔액 \(Won.text(balance))")
        .accessibilityHint("누르면 지갑 내역을 연다")
        .accessibilityIdentifier("hub.balance")
    }
}

/// 허브와 프로필이 미는 지갑 화면.
enum WalletRoute: Hashable { case wallet }
