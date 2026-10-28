import SwiftUI

struct TournamentBracketView: View {
    let presentation: TournamentPresentation
    var revealedSlots = 4
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.tournamentReduceMotionOverride) private var previewReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || previewReduceMotion }
    @ScaledMetric(relativeTo: .headline) private var headingSize: CGFloat = 18
    @ScaledMetric(relativeTo: .caption) private var advanceSize: CGFloat = 13
    @Namespace private var advancing
    @State private var promotedCount = 0

    private var hasFinalists: Bool { presentation.stage == .final || presentation.stage == .champion }

    var body: some View {
        VStack(spacing: 16) {
            if presentation.stage != .draw { finalCard }
            HStack(alignment: .top, spacing: 12) {
                semifinal(0)
                semifinal(1)
            }
        }
        .task(id: presentation.stage) {
            promotedCount = 0
            guard presentation.stage == .advance else { return }
            do {
                try await Task.sleep(for: .milliseconds(450))
                for count in 1...2 {
                    try Task.checkCancellation()
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.3) : .smooth(duration: 0.85)) { promotedCount = count }
                    try await Task.sleep(for: .milliseconds(reduceMotion ? 350 : 950))
                }
            } catch { }
        }
    }

    private func winner(_ group: Int) -> TournamentPlayer? {
        presentation.semifinalWinners.indices.contains(group) ? presentation.player(presentation.semifinalWinners[group]) : nil
    }

    private func promoted(_ group: Int) -> Bool { hasFinalists || (presentation.stage == .advance && promotedCount > group) }

    private func semifinal(_ group: Int) -> some View {
        let title = group == 0 ? "준결승 A" : "준결승 B"
        let names = (0..<2).compactMap { presentation.player(in: group * 2 + $0)?.name }.joined(separator: " 대 ")
        let result = winner(group)
        let status = presentation.stage == .draw ? "추첨 중" : result == nil ? "진행 중" : "종료"
        let spokenStatus = result.map { "\($0.name) 이김" } ?? status
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: min(headingSize, 28), weight: .heavy, design: .rounded))
            Text(status).font(.system(size: 13, weight: .bold)).opacity(0.8)
            ForEach(group * 2..<group * 2 + 2, id: \.self) { slot in
                let player = presentation.player(in: slot)
                let isWinner = player?.id == winner(group)?.id
                ZStack {
                    if slot < revealedSlots, let player {
                        if isWinner && promoted(group) {
                            Text("결승 진출")
                                .font(.system(size: min(advanceSize, 24), weight: .bold, design: .rounded))
                                .frame(maxWidth: .infinity, minHeight: 58)
                                .foregroundStyle(theme.ivory.opacity(0.8))
                        } else {
                            TournamentPlayerLabel(player: player, isWinner: isWinner && presentation.stage == .semifinals)
                                .matchedGeometryEffect(id: player.id, in: advancing, properties: reduceMotion ? [] : .position, isSource: true)
                                .opacity(result != nil && !isWinner ? 0.42 : 1)
                        }
                    } else {
                        Text("\(slot + 1)")
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                            .foregroundStyle(theme.inkSecondary)
                            .frame(maxWidth: .infinity, minHeight: 58)
                            .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: TournamentStyle.slotRadius))
                    }
                }
                .anchorPreference(key: TournamentSlotAnchors.self, value: .bounds) { ["slot.\(slot)": $0] }
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("tournament.slot.\(slot)")
                .accessibilityLabel("칸 \(slot + 1), \(slot < revealedSlots ? player?.name ?? "빈자리" : "추첨 중")")
                .accessibilityValue(slot < revealedSlots && result != nil ? (isWinner ? "이김" : "짐") : "")
            }
        }
        .foregroundStyle(theme.ivory)
        .padding(TournamentStyle.card.inset)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(TournamentStyle.groupColor(group).opacity(0.65), in: RoundedRectangle(cornerRadius: TournamentStyle.card.outerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tournament.semi.\(group == 0 ? "A" : "B")")
        .accessibilityLabel("\(title), \(names), \(spokenStatus)")
    }

    private var finalCard: some View {
        let status = presentation.stage == .final ? "진행 중" : presentation.stage == .advance ? "결승으로 올라간다" : "승자를 기다린다"
        let names = (0..<2).compactMap { promoted($0) ? winner($0)?.name : nil }.joined(separator: " 대 ")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("결승").font(.system(size: min(headingSize + 4, 32), weight: .heavy, design: .rounded))
                Spacer(minLength: 6)
                Text(status).font(.system(size: 13, weight: .bold))
            }
            HStack(spacing: 10) {
                ForEach(0..<2, id: \.self) { group in
                    if promoted(group), let player = winner(group) {
                        TournamentPlayerLabel(player: player, tint: theme.table)
                            .matchedGeometryEffect(id: player.id, in: advancing, properties: reduceMotion ? [] : .position, isSource: true)
                            .transition(reduceMotion ? .opacity : .identity)
                    } else {
                        Text(group == 0 ? "A 승자" : "B 승자")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.inkSecondary)
                            .frame(maxWidth: .infinity, minHeight: 58)
                            .background(theme.table, in: RoundedRectangle(cornerRadius: TournamentStyle.slotRadius))
                    }
                }
            }
        }
        .foregroundStyle(theme.brass)
        .padding(TournamentStyle.card.inset)
        .background(LobbyPalette.fieldDeep, in: RoundedRectangle(cornerRadius: TournamentStyle.card.outerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tournament.final")
        .accessibilityLabel("결승, \(names.isEmpty ? "승자를 기다린다" : names), \(status)")
    }
}
