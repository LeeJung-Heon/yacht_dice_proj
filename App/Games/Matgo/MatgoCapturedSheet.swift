import SwiftUI
import GameCore

enum MatgoCapturedOwner: String, Identifiable {
    case me, opponent
    var id: String { rawValue }
}

/// 두 좌석 모두 공개된 먹은 패만 같은 팝업으로 보여 준다.
struct MatgoCapturedSheet: View {
    let player: MatgoTableModel.Player
    let opponentCaptured: MatgoTableModel.Captured
    let owner: MatgoCapturedOwner
    let online: Bool
    let secondsLeft: (() -> OpeningSession.Countdown?)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    private let theme = Theme.felt
    private let metrics = ConcentricCard(innerRadius: 12, inset: 12)

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(player.name) 먹은 패").font(.title3.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("matgo.capturedSheet.\(owner.rawValue)")
                    Text("\(player.score)점").font(.headline).foregroundStyle(theme.brass)
                        .accessibilityIdentifier("matgo.capturedSheet.score")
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
            .padding(.horizontal, 16)
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(MatgoCapturedSummary(player.captured, opponent: opponentCaptured).sections) { section in
                        sectionView(section)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
        }
        .padding(.top, 24).foregroundStyle(theme.ink).background(theme.table)
        .environment(\.theme, theme).preferredColorScheme(.dark)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(theme.table)
        .presentationContentInteraction(.scrolls)
    }

    private func sectionView(_ section: MatgoCapturedSummary.Section) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(section.group.title).font(.headline.bold()).accessibilityAddTraits(.isHeader)
            Text("\(section.cards.count)장" + (section.group == .pi ? " · \(section.piCount)피" : "") + " · \(section.points)점")
                .font(.subheadline.bold()).foregroundStyle(theme.brass)
                .accessibilityIdentifier("matgo.capturedSheet.\(owner.rawValue).\(section.id).count")
            if let remaining = section.remaining {
                Text("다음 점수까지 \(remaining)\(section.group == .pi ? "피" : "장") 더")
                    .font(.subheadline).foregroundStyle(theme.inkSecondary)
                    .accessibilityIdentifier("matgo.capturedSheet.\(owner.rawValue).\(section.id).next")
            } else {
                Text("모두 모았다").font(.subheadline).foregroundStyle(theme.inkSecondary)
            }
            if !section.sets.isEmpty {
                Text(section.sets.map(\.title).joined(separator: " · "))
                    .font(.subheadline.bold()).padding(8)
                    .background(theme.raised, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("matgo.capturedSheet.\(owner.rawValue).\(section.id).sets")
            }
            if section.cards.isEmpty {
                Text("아직 먹은 패가 없다").font(.body).foregroundStyle(theme.inkSecondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 104 : 64), spacing: 12)], spacing: 16) {
                    ForEach(section.cards) { card in
                        let asPi = card.isGukjin && player.captured.gukjinAsPi
                        VStack(spacing: 6) {
                            HwatuCardView(card: card, badge: asPi ? .ssangpi : nil)
                                .aspectRatio(92.0 / 144, contentMode: .fit).frame(maxWidth: 80)
                            Text(asPi ? "국진 · 쌍피" : card.spokenName).font(.caption)
                                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(card.spokenName + (asPi ? ", 쌍피로 씀" : ""))
                        .accessibilityIdentifier("matgo.capturedSheet.\(owner.rawValue).card.\(card.id)")
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading).padding(metrics.inset)
        .background(theme.paper, in: RoundedRectangle(cornerRadius: metrics.outerRadius))
    }
}
