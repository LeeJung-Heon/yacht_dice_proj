import SwiftUI

/// 알림이 닫힌 뒤에도 이번 판에서 받은 미션을 결과 카드에 남긴다.
struct MissionResultAwards: View {
    @Environment(\.missionResultAwards) private var awards
    private let theme = Theme.felt

    var body: some View {
        if !awards.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(awards) { award in
                    Text("미션 달성 · \(award.mission?.title ?? "미션") · +\(Won.text(award.reward))")
                        .font(.caption.weight(.semibold)).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("result.mission.\(award.id)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .paperCard(ConcentricCard(innerRadius: 8, inset: 10), fill: theme.plate)
            .environment(\.theme, theme)
        }
    }
}
