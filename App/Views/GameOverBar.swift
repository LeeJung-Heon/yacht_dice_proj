import SwiftUI
import YachtCore

/// 12턴이 끝난 뒤의 결과 카드. 순위를 보여주고 새 판 또는 메뉴로 간다.
struct GameOverBar: View {
    let session: GameSession
    var onReturnToMenu: () -> Void = {}

    @Environment(\.theme) private var theme
    @Environment(WalletStore.self) private var wallet: WalletStore?
    @Environment(\.isNarrowScreen) private var narrowScreen
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingGroupResult = false

    /// 여럿이 한 판의 결과를 전용 화면으로 연다. 작은 판에서는 주사위 무대와 결과가 세로 공간을 다투고, 가장 큰 글자에서는
    /// 판 안의 결과 영역(288pt)이 반환 단추를 빼면 결과 한 줄보다 낮아 한 사람의 점수와 돈을 한 번에 읽을 수 없다.
    private var dedicatedGroupResult: Bool { narrowScreen || typeSize.isAccessibilitySize }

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

    /// 3–4인 온라인 판은 순위대로, 빠진 사람은 "빠짐"과 함께 아래에 둔다.
    private var groupRows: [GroupStanding] {
        GroupStanding.rows(state: session.visibleState, participants: session.participants, end: session.serverEnd,
                           localSeat: session.localSeat)
    }

    /// 여럿이 한 판은 순위 줄이 카드를 화면 너비로 넓히므로 단추도 너비를 채워 아래 두 모서리를 차지하게 한다.
    /// 혼자 한 판은 카드가 단추 줄 너비로 줄어 단추가 이미 모서리를 차지한다.
    private var buttonWidth: CGFloat? { session.participants.count == 1 ? nil : .infinity }

    var body: some View {
        if session.participants.count > 2 {
            Group {
                if dedicatedGroupResult {
                    Color.clear
                } else {
                    GroupResultView(presentation: groupPresentation, onReturn: onReturnToMenu)
                }
            }
                // 큰 글자(접근성 크기 전)의 결과 한 줄과 반환 단추가 함께 들어가는 높이다.
                .frame(minHeight: 288)
                .onChange(of: dedicatedGroupResult, initial: true) { _, dedicated in
                    if dedicated { showingGroupResult = true }
                }
                .fullScreenCover(isPresented: $showingGroupResult) {
                    GroupResultView(presentation: groupPresentation) {
                        showingGroupResult = false
                        onReturnToMenu()
                    }
                    .interactiveDismissDisabled()
                }
        } else {
            classicResult
        }
    }

    private var groupPresentation: GroupResultPresentation {
        let money: MatchMoney?
        if case .online(let id) = session.record.mode, let match = UUID(uuidString: id) {
            money = wallet?.money(for: match)
        } else {
            money = nil
        }
        let avatars = Dictionary(uniqueKeysWithValues: session.groupSeats.compactMap { seat in
            seat.avatarStyle.map { (seat.seat, $0) }
        })
        return .standings(groupRows, avatarStyles: avatars, money: money, isOnline: session.record.mode.isOnline)
    }

    private var classicResult: some View {
        VStack(spacing: 12) {
            if let end = session.serverEnd {
                Text(end.title(localSeat: session.participants.firstIndex(where: \.isHuman)))
                    .font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("result.title")
                    .accessibilityAddTraits(.isHeader)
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
                                Image(systemName: "trophy.fill").foregroundStyle(theme.brass).accessibilityHidden(true)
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
                    Label("메뉴로", systemImage: "list.bullet").frame(maxWidth: buttonWidth).brassButton(prominent: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("result.menu")
                .accessibilityLabel("메뉴로")
                .accessibilityHint("결과를 닫고 게임 메뉴로 돌아간다")

                if !session.record.mode.isOnline {
                    Button {
                        session.startNewGame()
                    } label: {
                        Label("새 게임", systemImage: "arrow.clockwise").frame(maxWidth: buttonWidth).brassButton(prominent: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isBusy)
                    .accessibilityIdentifier("action.newGame")
                    .accessibilityLabel("새 게임 시작")
                    .accessibilityHint("같은 방식으로 새 판을 시작한다")
                }
            }
        }
        .paperCard(ConcentricCards.button(inset: 14))
        .padding(.horizontal, 16)
    }
}
