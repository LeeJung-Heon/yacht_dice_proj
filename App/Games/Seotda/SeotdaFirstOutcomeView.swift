import SwiftUI
import GameCore

struct SeotdaFirstOutcomeBadge: View {
    let first: HwatuCard
    let outcomes: [SeotdaOutcome]
    let onOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    private let theme = SeotdaStyle.theme

    private var modes: [SeotdaOutcome] {
        let count = outcomes.map(\.count).max()
        return outcomes.filter { $0.count == count }
    }

    private var modeName: String {
        guard let mode = modes.first else { return "" }
        return mode.name + (modes.count > 1 ? " 외 \(modes.count - 1)" : "")
    }

    var spoken: String {
        guard let highest = outcomes.first else { return first.spokenName }
        return "\(first.spokenName). 될 수 있는 족보 \(outcomes.count)가지, 가장 높은 \(highest.name) \(highest.step)단계, 가장 흔한 \(modeName)가지"
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: typeSize.isAccessibilitySize ? 14 : 8) {
                SeotdaOutcomeLadder(steps: Set(outcomes.map(\.step)))
                VStack(alignment: .leading, spacing: 4) {
                    if let highest = outcomes.first {
                        Text(highest.name + (highest.special == nil ? "" : " ※"))
                            .font(.headline.bold()).foregroundStyle(theme.brass)
                        Text("\(highest.step)/\(SeotdaGuide.ladder.count)").font(.headline.monospacedDigit())
                    }
                    if let mode = modes.first {
                        Text("\(modeName) · \(mode.count)장")
                            .font(.caption).foregroundStyle(theme.inkSecondary)
                    }
                    HStack(spacing: 4) {
                        Text("\(outcomes.count) · \(outcomes.map(\.count).reduce(0, +))")
                        Image(systemName: "chevron.down")
                    }.font(.caption).foregroundStyle(theme.brass)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxWidth: .infinity, minHeight: 114)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityHint("가능한 족보 목록을 연다")
        .accessibilityIdentifier("seotda.firstOutcome.badge")
    }
}

struct SeotdaOutcomeLadder: View {
    let steps: Set<Int>
    var confirmed = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private let theme = SeotdaStyle.theme

    var body: some View {
        let large = typeSize.isAccessibilitySize
        VStack(spacing: large ? 3 : 1) {
            Text("\(SeotdaGuide.ladder.first?.step ?? 1)").font(.caption2)
            ForEach(SeotdaGuide.ladder) { row in
                Capsule().fill(steps.contains(row.step) ? theme.brass : theme.raised)
                    .frame(width: steps.contains(row.step) ? (large ? 28 : 20) : (large ? 18 : 12))
                    .frame(height: confirmed && steps.contains(row.step) ? (large ? 10 : 5) : nil)
            }
            Text("\(SeotdaGuide.ladder.count)").font(.caption2)
        }
        .foregroundStyle(theme.inkSecondary)
        .frame(width: large ? 36 : 24, height: large ? 256 : 114)
        .accessibilityHidden(true)
    }
}
