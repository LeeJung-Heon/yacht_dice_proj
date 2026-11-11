import SwiftUI
import GameCore

enum MatgoCapturedOwner: String, Identifiable {
    case me, opponent
    var id: String { rawValue }
}

/// 누른 묶음만 가로로 펼치고, 같은 창에서 다른 묶음으로 바꾼다.
struct MatgoCapturedSheet: View {
    let player: MatgoTableModel.Player
    let opponentCaptured: MatgoTableModel.Captured
    let owner: MatgoCapturedOwner
    @Binding var group: MatgoCapturedGroup
    let online: Bool
    let secondsLeft: (() -> OpeningSession.Countdown?)?
    @Environment(\.dismiss) private var dismiss
    @State private var contentHeight: CGFloat = 360
    private let theme = Theme.felt
    private let metrics = ConcentricCard(innerRadius: 12, inset: 12)
    private let tabMetrics = ConcentricCard(innerRadius: 10, inset: 4)
    private let cardWidth: CGFloat = 64

    var body: some View {
        let summary = MatgoCapturedSummary(player.captured, opponent: opponentCaptured)
        ScrollView {
            VStack(spacing: 12) {
                header
                tabs(summary.sections)
                sectionView(summary.sections[group.rawValue])
            }
            .padding(.horizontal, 16).padding(.top, 24).padding(.bottom, 16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(theme.ink).background(theme.table)
        .environment(\.theme, theme).preferredColorScheme(.dark)
        // 실제 글자 높이로 낮은 멈춤을 정하고 큰 글자에서는 내용에 맞춰 늘린다.
        .presentationDetents([.height(contentHeight)])
        .presentationDragIndicator(.visible)
        .presentationBackground(theme.table)
        .presentationContentInteraction(.scrolls)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(player.name) 먹은 패").font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("matgo.capturedSheet.\(owner.rawValue)")
                if online, let secondsLeft {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        if let countdown = secondsLeft() {
                            let seconds = ClockBadgeState(countdown: countdown).remainingSeconds
                            Text("\(seconds)초").font(.headline.monospacedDigit()).foregroundStyle(theme.brass)
                                .accessibilityLabel("내 차례 \(seconds)초 남음")
                                .accessibilityIdentifier("matgo.capturedSheet.seconds")
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 18, weight: .bold))
                    .frame(width: 44, height: 44).background(theme.raised, in: Circle())
            }
            .buttonStyle(.plain).accessibilityLabel("먹은 패 닫기")
            .accessibilityIdentifier("matgo.capturedSheet.close")
        }
    }

    private func tabs(_ sections: [MatgoCapturedSummary.Section]) -> some View {
        HStack(spacing: 4) {
            ForEach(sections) { section in
                let selected = group == section.group
                Button { group = section.group } label: {
                    VStack(spacing: 4) {
                        Text(section.group.title).font(.subheadline.weight(selected ? .heavy : .regular))
                        Text("\(section.cards.count)장").font(.caption.weight(selected ? .bold : .regular))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44).padding(.vertical, 6)
                    .foregroundStyle(selected ? theme.brassInk : theme.ink)
                    .background(selected ? theme.brass : theme.paper, in: RoundedRectangle(cornerRadius: tabMetrics.innerRadius))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(section.group.title) \(section.cards.count)장")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("matgo.capturedSheet.tab.\(section.id)")
            }
        }
        .padding(tabMetrics.inset)
        .background(theme.paper, in: RoundedRectangle(cornerRadius: tabMetrics.outerRadius))
    }

    private func sectionView(_ section: MatgoCapturedSummary.Section) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(section.cards.count)장" + (section.group == .pi ? " · \(section.piCount)피" : "") + " · \(section.points)점")
                .font(.subheadline.bold()).foregroundStyle(theme.brass)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("matgo.capturedSheet.\(owner.rawValue).\(section.id).count")
            if let remaining = section.remaining {
                Text("\(remaining)\(section.group == .pi ? "피" : "장") 더")
                    .font(.subheadline).foregroundStyle(theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("다음 점수까지 \(remaining)\(section.group == .pi ? "피" : "장") 더")
                    .accessibilityIdentifier("matgo.capturedSheet.\(owner.rawValue).\(section.id).next")
            }
            if !section.sets.isEmpty {
                Text(section.sets.map(\.title).joined(separator: " · "))
                    .font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true).padding(8)
                    .background(theme.raised, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("matgo.capturedSheet.\(owner.rawValue).\(section.id).sets")
            }
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    if section.cards.isEmpty {
                        RoundedRectangle(cornerRadius: metrics.innerRadius).fill(theme.table)
                            .frame(width: cardWidth, height: cardWidth * 144 / 92).accessibilityHidden(true)
                    }
                    ForEach(section.cards) { card in
                        let asPi = card.isGukjin && player.captured.gukjinAsPi
                        HwatuCardView(card: card, badge: asPi ? .ssangpi : nil)
                            .frame(width: cardWidth, height: cardWidth * 144 / 92)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(card.spokenName + (asPi ? ", 쌍피로 씀" : ""))
                            .accessibilityIdentifier("matgo.capturedSheet.\(owner.rawValue).card.\(card.id)")
                    }
                }
                .padding(.bottom, 4)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .id(section.group)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(metrics.inset)
        .background(theme.paper, in: RoundedRectangle(cornerRadius: metrics.outerRadius))
    }
}
