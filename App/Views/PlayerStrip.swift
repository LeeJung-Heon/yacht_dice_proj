import SwiftUI
import YachtCore

/// 좌석별 명패. 현재 차례는 게임 강조색 배경이다. 2인 이상일 때만 보인다.
struct PlayerStrip: View {
    let session: GameSession
    /// 점수판에 보이는 좌석. nil이면 현재 차례.
    var viewedSeat: Int? = nil
    var onSelect: (Int) -> Void = { _ in }

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            ForEach(session.participants.indices, id: \.self) { index in
                let participant = session.participants[index]
                let total = session.visibleState.scorecards[index].total
                let isCurrent = session.currentSeat == index
                    && session.visibleState.phase != .finished
                let highlighted = isCurrent || session.opening?.winningSeat == index
                let isViewed = session.currentSeat != nil && (viewedSeat ?? session.visibleState.currentPlayer) == index
                let dropped = session.visibleState.dropped.contains(index)
                Button {
                    onSelect(index)
                } label: {
                VStack(spacing: 2) {
                    HStack(spacing: 4) {
                        if case .bot = participant { Image(systemName: "cpu.fill").font(.caption2) }
                        if case .remote = participant {
                            // 같은 채널에 있으면 초록, 없으면 회색
                            Circle()
                                .fill((session.clock?.present[index] ?? session.opponentPresent) ? Color.green : theme.inkSecondary.opacity(0.5))
                                .frame(width: 7, height: 7)
                                .overlay(Circle().strokeBorder(isCurrent ? theme.brassInk : .clear, lineWidth: 1.5))
                                .accessibilityIdentifier("players.presence.\(index)")
                                .accessibilityLabel((session.clock?.present[index] ?? session.opponentPresent) ? "접속 중" : "자리 비움")
                                .awayBadge(session.awayCountdown(for: index), seat: index)
                        }
                        SeatAvatar(participant: participant, online: session.record.mode.isOnline)
                        Text(participant.displayName).font(.caption.weight(.semibold)).lineLimit(1)
                    }
                    Text("\(total)")
                        .font(.system(.subheadline, design: .rounded).weight(.heavy))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .foregroundStyle(highlighted ? theme.brassInk : theme.ink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .paperCard(padding: 0, cornerRadius: 18,
                           fill: highlighted ? theme.brass : theme.leather,
                           bottom: highlighted ? theme.brassDeep : theme.cardBottom)
                // 점수판에 펼쳐 놓은 좌석은 테두리를 두껍게
                .overlay(RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(isViewed ? theme.brass : theme.paperLine, lineWidth: isViewed ? 2.5 : 2))
                // 3–4인 판에서 빠진 사람의 명패는 흐리게 둔다.
                .opacity(dropped ? 0.5 : 1)
                .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("players.seat.\(index)")
                .safetyMenu(participant, online: session.record.mode.isOnline)
                .accessibilityLabel("\(participant.displayName), 총점 \(total)점\(isCurrent ? ", 현재 차례" : "")\(dropped ? ", 빠짐" : presenceLabel(for: participant, seat: index))")
                .accessibilityHint("탭하면 이 사람의 점수판을 본다")
                .clockRing(session.turnCountdown(for: index), seat: index, ink: highlighted ? theme.brassInk : theme.ink)
                .reactionBadge(session.reactions?.badge(for: index)?.emoji, seat: index)
                .openingBubble(session.opening, seat: index)
            }
        }
        .padding(.horizontal, 16)
    }

    private func presenceLabel(for participant: Participant, seat: Int) -> String {
        guard case .remote = participant else { return "" }
        return (session.clock?.present[seat] ?? session.opponentPresent) ? ", 접속 중" : ", 자리 비움"
    }
}
