import SwiftUI
import GameCore

/// 목록과 여덟 메뉴가 같은 단계·보상·완료 상태를 읽힌다.
struct MissionRow: View {
    let mission: Mission
    let done: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    private let theme = Theme.felt

    private var tier: String {
        switch mission.tier { case .easy: "쉬움"; case .medium: "보통"; case .hard: "어려움" }
    }
    private var tierIcon: String {
        switch mission.tier { case .easy: "1.circle.fill"; case .medium: "2.circle.fill"; case .hard: "3.circle.fill" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    Label(tier, systemImage: tierIcon)
                        .font(.caption.weight(.heavy)).foregroundStyle(done ? theme.inkSecondary : theme.brass)
                    Text(mission.title).font(.subheadline.weight(.heavy))
                        .foregroundStyle(done ? theme.inkSecondary : theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 6) {
                    Text("🪙 \(Won.text(mission.reward))")
                        .font(.subheadline.weight(.heavy).monospacedDigit())
                        .foregroundStyle(done ? theme.inkSecondary : theme.brass)
                        .fixedSize(horizontal: true, vertical: false)
                    if done {
                        Label("받음", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                    }
                }
            }
            Text(mission.detail).font(.caption).foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(done ? theme.plate : theme.raised, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(mission.game == .yacht ? "요트" : mission.game.title), \(tier), \(mission.title), 보상 \(Won.text(mission.reward))")
        .accessibilityValue(done ? "받음" : "받지 않음")
        .accessibilityHint(mission.detail)
        .accessibilityIdentifier("mission.\(mission.id)")
    }
}
