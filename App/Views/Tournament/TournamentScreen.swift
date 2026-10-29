import SwiftUI

/// 토너먼트 세션의 단계마다 디자이너의 화면을 고른다. 배치는 `TournamentPreviewScreen`을 따르고, 대진 판은 단계가
/// `.play`·`.watching`이 되면 컨테이너가 연다. 화면 그리기는 디자이너 파일에 있고 여기서는 고르고 잇기만 한다.
struct TournamentScreen: View {
    let container: AppContainer
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private static let reduceMotionArgument = ProcessInfo.processInfo.arguments.contains("-tournamentReduceMotion")
    private var reduceMotion: Bool { systemReduceMotion || Self.reduceMotionArgument }

    var body: some View {
        Group {
            if let session = container.tournament, let presentation = session.presentation {
                content(session, presentation)
            } else {
                ZStack {
                    FeltBackground().accessibilityIdentifier("tournament.screen")
                    ProgressView().tint(theme.brass)
                }
            }
        }
        .environment(\.tournamentReduceMotionOverride, Self.reduceMotionArgument)
    }

    private func content(_ session: TournamentSession, _ presentation: TournamentPresentation) -> some View {
        let eliminated: Int? = if case .eliminated(let winner) = session.step { winner } else { nil }
        return ZStack {
            FeltBackground().accessibilityIdentifier("tournament.screen")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch session.step {
                    case .waiting:
                        TournamentWaitingView(presentation: presentation)
                    case .finished:
                        TournamentChampionView(presentation: presentation) { container.leaveTournament() }
                    case .void:
                        voidNotice(presentation)
                    default:
                        Text(title(session.step))
                            .font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(theme.ivory)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("🪙 \(Won.text(presentation.pot))")
                            .font(.system(.subheadline, design: .rounded, weight: .bold)).foregroundStyle(theme.brass)
                        if session.step == .drawing {
                            TournamentDrawView(presentation: presentation) { session.finishDraw() }
                        } else {
                            TournamentBracketView(presentation: presentation)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityHidden(eliminated != nil)
            .allowsHitTesting(eliminated == nil)
            if let eliminated {
                TournamentEliminatedPopup(winnerName: presentation.player(eliminated)?.name ?? "상대",
                                          onWatch: { session.watchFinal() },
                                          onLeave: { session.watchFinal(); container.leaveTournament() })
            }
        }
        .task(id: session.step) { await follow(session.step, session) }
    }

    private func title(_ step: TournamentSession.Step) -> String {
        switch step {
        case .drawing: "대진을 뽑는다"
        case .advancing: "결승으로 올라간다"
        default: "네 명, 한 명의 우승자"
        }
    }

    private func voidNotice(_ presentation: TournamentPresentation) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("토너먼트가 무효가 되어 판돈을 돌려받았다")
                .font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(theme.ivory)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tournament.void")
            TournamentBracketView(presentation: presentation)
            Button { container.leaveTournament() } label: {
                Text("대기실로").frame(maxWidth: .infinity).brassButton()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tournament.void.leave")
        }
    }

    /// 단계가 바뀌면 대진 판을 열거나 진출 연출을 마친다.
    private func follow(_ step: TournamentSession.Step, _ session: TournamentSession) async {
        switch step {
        case .play(let id):
            _ = await container.openTournamentMatch(id, spectating: false)
        case .watching(let id?):
            _ = await container.openTournamentMatch(id, spectating: true)
        case .advancing:
            // 대진표의 진출 연출을 보인 뒤 결승을 연다. 동작 줄이기면 바로 연다.
            if !reduceMotion { try? await Task.sleep(for: .seconds(2)) }
            guard !Task.isCancelled else { return }
            session.finishAdvance()
        case .finished:
            await container.wallet.refresh()
        default:
            break
        }
    }
}
