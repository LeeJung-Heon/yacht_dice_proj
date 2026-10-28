import SwiftUI
import YachtCore

/// 12턴이 끝난 뒤의 결과 카드. 순위를 보여주고 새 판 또는 메뉴로 간다.
struct GameOverBar: View {
    let session: GameSession
    var onReturnToMenu: () -> Void = {}

    @Environment(\.theme) private var theme

    /// 무효나 서버가 끝낸 동점은 순위 없이 점수만 보인다.
    private var unranked: Bool { session.serverEnd.map { $0.reason == .void || $0.isDraw } ?? false }

    private var ranking: [(index: Int, total: Int)] {
        session.visibleState.scorecards.enumerated()
            .map { (index: $0.offset, total: $0.element.total) }
            .sorted {
                if let end = session.serverEnd {
                    if unranked { return $0.index < $1.index }
                    return $0.index == end.winnerSeat && $1.index != end.winnerSeat
                }
                return $0.total > $1.total
            }
    }

    var body: some View {
        VStack(spacing: 12) {
            if let end = session.serverEnd {
                Text(end.title(localSeat: session.participants.firstIndex(where: \.isHuman)))
                    .font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("result.title")
                ServerEndReason(end: end, localSeat: session.participants.firstIndex(where: \.isHuman))
            }
            MoneyResultView(mode: session.record.mode)
            if session.participants.count == 1 {
                VStack(spacing: 2) {
                    Text("최종 점수").font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                    Text("\(ranking[0].total)점")
                        .font(.system(.title, design: .rounded, weight: .heavy))
                        .foregroundStyle(theme.ink)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("result.total")
                .accessibilityLabel("최종 점수 \(ranking[0].total)점")
            } else {
                VStack(spacing: 6) {
                    ForEach(Array(ranking.enumerated()), id: \.offset) { place, entry in
                        HStack(spacing: 8) {
                            if unranked {
                                EmptyView()
                            } else if place == 0 {
                                Image(systemName: "trophy.fill").foregroundStyle(theme.brass)
                            } else {
                                Text("\(place + 1)위").foregroundStyle(theme.inkSecondary)
                            }
                            Text(session.participants[entry.index].displayName).foregroundStyle(theme.ink)
                            Spacer()
                            Text("\(entry.total)점").monospacedDigit().foregroundStyle(theme.ink)
                                .fontWeight(.heavy)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(unranked ? "result.score.\(entry.index)" : "result.rank.\(place)")
                        .accessibilityLabel("\(unranked ? "" : "\(place + 1)위 ")\(session.participants[entry.index].displayName) \(entry.total)점")
                    }
                }
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
            }

            HStack(spacing: 12) {
                Button(action: onReturnToMenu) {
                    Label("메뉴로", systemImage: "list.bullet").brassButton(prominent: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("result.menu")

                if !session.record.mode.isOnline {
                    Button {
                        session.startNewGame()
                    } label: {
                        Label("새 게임", systemImage: "arrow.clockwise").brassButton(prominent: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isBusy)
                    .accessibilityIdentifier("action.newGame")
                    .accessibilityLabel("새 게임 시작")
                }
            }
        }
        .paperCard(padding: 14)
        .padding(.horizontal, 16)
    }
}
