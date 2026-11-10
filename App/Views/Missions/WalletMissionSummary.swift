import SwiftUI

/// 기존 잔액 배치를 유지하며 같은 요약 카드 아래에 미션 링크를 더한다.
private struct WalletMissionSummary: ViewModifier {
    @Environment(AppContainer.self) private var container: AppContainer?
    @Environment(\.dynamicTypeSize) private var typeSize
    private let theme = Theme.felt

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            content
            if let container {
                let store = container.missions
                let earned = store.missions.filter { store.isDone($0.id) }.reduce(0) { $0 + $1.reward }
                NavigationLink { MissionsScreen(container: container) } label: {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        Text("오늘의 미션 \(store.doneCount)/\(store.totalCount)")
                            .font(.caption.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        Text("🪙 \(Won.text(earned)) ›")
                            .font(.subheadline.weight(.heavy).monospacedDigit()).foregroundStyle(theme.brass)
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("오늘의 미션, \(store.doneCount)/\(store.totalCount), 받은 돈 \(Won.text(earned))")
                .accessibilityIdentifier("wallet.missions")
            }
        }
    }
}

extension View {
    func walletMissionSummary() -> some View { modifier(WalletMissionSummary()) }
}
