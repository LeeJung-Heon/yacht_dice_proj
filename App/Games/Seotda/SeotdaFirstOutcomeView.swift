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
        guard let highest = outcomes.first else { return "내 패 " + first.spokenName }
        return "내 패 \(first.spokenName). 될 수 있는 족보 \(outcomes.count)가지, 가장 높은 \(highest.name) \(highest.step)단계, 가장 흔한 \(modeName)가지"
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
            Text("\(SeotdaGuide.ladder.first?.step ?? 1)").font(.caption2).fixedSize()
            ForEach(SeotdaGuide.ladder) { row in
                Capsule().fill(steps.contains(row.step) ? theme.brass : theme.raised)
                    .frame(width: steps.contains(row.step) ? (large ? 28 : 20) : (large ? 18 : 12))
                    .frame(height: confirmed && steps.contains(row.step) ? (large ? 10 : 5) : nil)
            }
            Text("\(SeotdaGuide.ladder.count)").font(.caption2).fixedSize()
        }
        .foregroundStyle(theme.inkSecondary)
        .frame(width: large ? 48 : 24, height: large ? 256 : 114)
        .accessibilityHidden(true)
    }
}

struct SeotdaFirstOutcomeList: View {
    let outcomes: [SeotdaOutcome]
    let onClose: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var titleFocused: Bool
    private let theme = SeotdaStyle.theme

    var body: some View {
        VStack(spacing: typeSize.isAccessibilitySize ? 4 : 0) {
            HStack {
                Text("\(outcomes.count) · \(outcomes.map(\.count).reduce(0, +))")
                    .font(.subheadline.bold())
                    .accessibilityLabel("가능한 족보 \(outcomes.count)가지, 남은 패 \(outcomes.map(\.count).reduce(0, +))장")
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "chevron.down").font(.headline)
                        .frame(width: 44, height: 44)
                        .background(theme.paper, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain).accessibilityLabel("닫기")
                .accessibilityIdentifier("seotda.firstOutcome.close")
                .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(spacing: typeSize.isAccessibilitySize ? 10 : 4) {
                    ForEach(outcomes.indices, id: \.self) { index in
                        row(outcomes[index], ordinal: outcomes[...index].filter { $0.step == outcomes[index].step }.count)
                    }
                }
            }
            .accessibilityIdentifier("seotda.firstOutcome.list")
        }
        .padding(typeSize.isAccessibilitySize ? 8 : 4)
        .background(theme.raised, in: RoundedRectangle(cornerRadius: typeSize.isAccessibilitySize ? 22 : 18))
        .accessibilityAction(.escape, onClose)
        .onAppear { titleFocused = true }
    }

    private func row(_ outcome: SeotdaOutcome, ordinal: Int) -> some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        let detail = SeotdaGuide.specials.first { $0.special == outcome.special }?.detail
        return layout {
            Text("\(outcome.step)/\(SeotdaGuide.ladder.count)")
                .font(.caption.monospacedDigit()).foregroundStyle(theme.brass)
                .frame(minWidth: large ? 0 : 42, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(outcome.name + (outcome.special == nil ? "" : " ※"))
                    .font(.subheadline.bold()).frame(maxWidth: .infinity, alignment: .leading)
                Text("\(outcome.count)장").font(.caption.monospacedDigit())
                    .foregroundStyle(theme.inkSecondary).fixedSize()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, large ? 12 : 2)
        .background(theme.plate, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(outcome.name), \(SeotdaGuide.ladder.count)단계 가운데 \(outcome.step)단계, 남은 패 \(outcome.count)장" + (detail.map { ". \($0)" } ?? ""))
        .accessibilityIdentifier("seotda.firstOutcome.row.\(outcome.step)-\(ordinal)")
    }
}
