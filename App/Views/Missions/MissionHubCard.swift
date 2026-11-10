import SwiftUI

struct MissionsRoute: Hashable {}

/// 출석 카드보다 높아지지 않게 두 줄과 얇은 진행 막대로 요약한다.
struct MissionHubCard: View {
    let store: MissionStore
    @Environment(\.dynamicTypeSize) private var typeSize
    private let theme = Theme.felt
    private var remaining: Int { store.missions.filter { !store.isDone($0.id) }.reduce(0) { $0 + $1.reward } }

    var body: some View {
        NavigationLink(value: MissionsRoute()) {
            VStack(alignment: .leading, spacing: 2) {
                if typeSize.isAccessibilitySize {
                    Text("오늘의 미션").font(.headline.weight(.heavy)).foregroundStyle(theme.ink)
                    HStack(spacing: 8) {
                        Text("\(store.doneCount)/\(store.totalCount)")
                        Spacer(minLength: 0)
                        Text("🪙 \(Won.text(remaining))")
                    }
                    .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(theme.brass)
                    if store.doneCount == store.totalCount {
                        Text("내일 0시에 다시 열린다").font(.caption).foregroundStyle(theme.inkSecondary)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("오늘의 미션").font(.headline.weight(.heavy)).foregroundStyle(theme.ink)
                        Spacer(minLength: 0)
                        Text("\(store.doneCount)/\(store.totalCount)")
                            .font(.caption.weight(.heavy).monospacedDigit()).foregroundStyle(theme.brass)
                    }
                    Text(store.doneCount == store.totalCount ? "내일 0시에 다시 열린다" : "더 받을 돈 🪙 \(Won.text(remaining))")
                        .font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ProgressView(value: Double(store.doneCount), total: Double(max(store.totalCount, 1)))
                    .tint(theme.brass).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .paperCard(ConcentricCard(innerRadius: 14, inset: 11))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("오늘의 미션, \(store.totalCount)개 중 \(store.doneCount)개 받음")
        .accessibilityValue("\(store.doneCount)/\(store.totalCount), " + (store.doneCount == store.totalCount ? "내일 0시에 다시 열린다" : "더 받을 돈 \(Won.text(remaining))"))
        .accessibilityIdentifier("hub.missions")
    }
}
