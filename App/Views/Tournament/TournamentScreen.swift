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
                // 상태를 아직 읽지 못했다. 세션이 2초마다 다시 읽고, 그동안 대기실로 나갈 길을 둔다.
                ZStack {
                    FeltBackground().accessibilityIdentifier("tournament.screen")
                    VStack(spacing: 24) {
                        ProgressView().tint(theme.brass)
                        toRoom
                    }
                    .padding(16)
                    .frame(maxWidth: 560)
                }
            }
        }
        .environment(\.tournamentReduceMotionOverride, Self.reduceMotionArgument)
    }

    private func content(_ session: TournamentSession, _ presentation: TournamentPresentation) -> some View {
        // 탈락 안내를 보이는가와 이긴 사람(둘 다 떨어졌으면 nil).
        let eliminated: (winner: Int?, shown: Bool) = if case .eliminated(let winner) = session.step { (winner, true) } else { (nil, false) }
        return ZStack {
            FeltBackground().accessibilityIdentifier("tournament.screen")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch session.step {
                    case .waiting:
                        TournamentWaitingView(presentation: presentation)
                        toRoom
                    case .finished:
                        TournamentChampionView(presentation: presentation) { container.leaveTournament() }
                    case .void:
                        voidNotice(presentation)
                    default:
                        Text(title(session.step))
                            .font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(theme.ivory)
                            .fixedSize(horizontal: false, vertical: true)
                        // 사람이 하나뿐인 토너먼트는 판돈이 없다.
                        if presentation.pot > 0 {
                            Text("🪙 \(Won.text(presentation.pot))")
                                .font(.system(.subheadline, design: .rounded, weight: .bold)).foregroundStyle(theme.brass)
                        }
                        if let match = unavailableMatch(session.step) { retry(match) }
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
                // 스크롤 뷰에만 숨김을 걸면 안의 대진표가 팝업 뒤에서 그대로 읽히므로 내용에도 건다.
                .accessibilityHidden(eliminated.shown)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityHidden(eliminated.shown)
            .allowsHitTesting(!eliminated.shown)
            if eliminated.shown {
                TournamentEliminatedPopup(winnerName: eliminated.winner.map { presentation.player($0)?.name ?? "상대" },
                                          onWatch: { session.watchFinal() },
                                          onLeave: { session.watchFinal(); container.leaveTournament() })
            }
        }
        .task(id: session.step) { await follow(session.step, session) }
    }

    /// 대기실로 나가는 길. 나가도 토너먼트는 이어지고, 대기실의 단추로 이 화면에 다시 들어온다.
    private var toRoom: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { container.leaveTournament() } label: {
                Text("대기실로").frame(maxWidth: .infinity).brassButton(prominent: false)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tournament.toRoom")
            Text("나가도 토너먼트는 이어진다. 대기실의 ‘토너먼트로 돌아가기’로 다시 들어올 수 있다.")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tournament.toRoom.note")
        }
    }

    /// 지금 단계가 열려는 판인데 몇 번 다시 읽어도 열지 못했으면 그 판.
    private func unavailableMatch(_ step: TournamentSession.Step) -> (id: UUID, spectating: Bool)? {
        switch step {
        case .play(let id) where container.tournamentMatchUnavailable == id: (id, false)
        case .watching(let id?) where container.tournamentMatchUnavailable == id: (id, true)
        default: nil
        }
    }

    /// 판을 열지 못했다는 안내와 다시 여는 단추.
    private func retry(_ match: (id: UUID, spectating: Bool)) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("판을 열지 못했다. 연결을 확인한 뒤 ‘판으로’를 눌러 다시 열 수 있다.")
                .font(.callout.weight(.semibold))
                .foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { Task { _ = await container.openTournamentMatch(match.id, spectating: match.spectating) } } label: {
                Text("판으로").frame(maxWidth: .infinity).brassButton()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tournament.match.retry")
        }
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
            // 사람이 하나뿐인 토너먼트는 판돈이 없어 돌려받을 것도 없다.
            Text(presentation.pot > 0 ? "토너먼트가 무효가 되어 판돈을 돌려받았다" : "토너먼트가 무효가 되었다")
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
