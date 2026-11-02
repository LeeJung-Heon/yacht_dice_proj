import SwiftUI

/// 판과 메뉴가 같은 자료를 읽고, 절을 펼쳐 보는 안내 시트다.
struct MatgoGuideView: View {
    private enum Tab: String, CaseIterable {
        case jokbo, rules
        var title: String { self == .jokbo ? "족보" : "규칙" }
    }

    private let online: Bool
    private let secondsLeft: (() -> OpeningSession.Countdown?)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab: Tab = .jokbo
    @State private var expanded: Set<String>
    private let theme = Theme.felt
    private let sectionMetrics = ConcentricCard(innerRadius: 12, inset: 12)

    init(online: Bool, secondsLeft: (() -> OpeningSession.Countdown?)? = nil) {
        self.online = online
        self.secondsLeft = secondsLeft
        _expanded = State(initialValue: Set([MatgoGuide.jokbo.first?.id, MatgoGuide.rules(online: online).first?.id].compactMap { $0 }))
    }

    private var sections: [MatgoGuide.Section] {
        tab == .jokbo ? MatgoGuide.jokbo : MatgoGuide.rules(online: online)
    }

    var body: some View {
        VStack(spacing: 12) {
            header
            tabs
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(sections) { section in
                            sectionView(section).id(section.id)
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: tab) { _, _ in
                    if let first = sections.first { reader.scrollTo(first.id, anchor: .top) }
                }
            }
        }
        .padding(.top, 24)
        .background(theme.table)
        .environment(\.theme, theme)
        .tint(theme.brass).preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(theme.table)
        .presentationContentInteraction(.scrolls)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("족보와 규칙").font(.title3.weight(.heavy))
                    .foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                if online, let secondsLeft {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        if let countdown = secondsLeft() {
                            let seconds = ClockBadgeState(countdown: countdown).remainingSeconds
                            Text("\(seconds)초").font(.headline.monospacedDigit()).foregroundStyle(theme.brass)
                                .accessibilityLabel("내 차례 \(seconds)초 남음")
                                .accessibilityIdentifier("matgo.guide.seconds")
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 18, weight: .bold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(theme.ink).background(theme.raised, in: Circle())
            }
            .buttonStyle(.plain).accessibilityLabel("안내 닫기").accessibilityIdentifier("matgo.guide.close")
        }
        .padding(.horizontal, 16)
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases, id: \.self) { candidate in
                Button { tab = candidate } label: {
                    HStack(spacing: 6) {
                        if tab == candidate { Image(systemName: "checkmark").accessibilityHidden(true) }
                        Text(candidate.title)
                    }
                    .font(.headline.weight(.heavy)).frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, 4)
                    .foregroundStyle(tab == candidate ? theme.brassInk : theme.ink)
                    .background(tab == candidate ? theme.brass : .clear, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain).accessibilityLabel(candidate.title)
                .accessibilityAddTraits(tab == candidate ? .isSelected : [])
                .accessibilityIdentifier("matgo.guide.tab.\(candidate.rawValue)")
            }
        }
        .padding(4).background(theme.plate, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 16)
    }

    private func sectionView(_ section: MatgoGuide.Section) -> some View {
        let open = expanded.contains(section.id)
        return VStack(spacing: 12) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    if open { expanded.remove(section.id) } else { expanded.insert(section.id) }
                }
            } label: {
                HStack(spacing: 10) {
                    Text(section.title).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: open ? "chevron.up" : "chevron.down").accessibilityHidden(true)
                }
                .font(.headline.weight(.heavy)).foregroundStyle(theme.ink)
                .padding(12).frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .background(theme.raised, in: RoundedRectangle(cornerRadius: sectionMetrics.innerRadius))
            }
            .buttonStyle(.plain).accessibilityValue(open ? "펼침" : "접힘")
            .accessibilityHint("설명을 펼치거나 접는다")
            .accessibilityIdentifier("matgo.guide.section.\(section.id)")
            if open {
                ForEach(section.items) { item in
                    itemView(item)
                    if item.id == "goAdd" { goExamples }
                }
            }
        }
        .padding(sectionMetrics.inset)
        .background(theme.paper, in: RoundedRectangle(cornerRadius: sectionMetrics.outerRadius))
    }

    private func itemView(_ item: MatgoGuide.Item) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.title).font(.headline.weight(.heavy)).foregroundStyle(theme.ink)
            Text(item.value).font(.subheadline.weight(.heavy)).foregroundStyle(theme.brass)
            Text(item.detail).font(.body).foregroundStyle(theme.inkSecondary)
            if !item.cards.isEmpty {
                HStack(spacing: -12) {
                    ForEach(item.cards) { card in HwatuCardView(card: card).frame(width: 35) }
                }
                .padding(.vertical, 4).accessibilityHidden(true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(theme.plate, in: RoundedRectangle(cornerRadius: sectionMetrics.innerRadius))
        .accessibilityRepresentation {
            Text("\(item.title), \(item.value), \(item.detail)")
                .accessibilityIdentifier("matgo.guide.item.\(item.id)")
        }
    }

    private var goExamples: some View {
        VStack(spacing: 6) {
            ForEach(MatgoGuide.goExamples, id: \.count) { example in
                HStack(spacing: 8) {
                    Text("\(example.count)고").frame(maxWidth: .infinity, alignment: .leading)
                    Text("+\(example.add)").frame(maxWidth: .infinity)
                    Text(example.multiplier > 1 ? "×\(example.multiplier)" : "")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(theme.ink)
                .padding(12).background(theme.plate, in: RoundedRectangle(cornerRadius: sectionMetrics.innerRadius))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(example.count)고, +\(example.add)" + (example.multiplier > 1 ? ", ×\(example.multiplier)" : ""))
                .accessibilityIdentifier("matgo.guide.go.\(example.count)")
            }
        }
    }
}
