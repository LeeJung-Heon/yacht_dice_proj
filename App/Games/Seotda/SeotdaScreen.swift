import SwiftUI
import GameCore
import YachtBot

/// 섯다 메뉴의 앱 연결. 컴퓨터 수·단계로 새 경기를 열고, 저장된 경기가 있으면 이어 하기 카드를 보인다.
struct SeotdaMenuScreen: View {
    let container: AppContainer
    @State private var showingCredits = false
    @State private var showingGuide = false

    private var resume: (subtitle: String, action: () -> Void)? {
        guard let saved = container.savedSeotda else { return nil }
        return (saved.subtitle, { container.resumeSeotda() })
    }

    var body: some View {
        SeotdaMenu(onStart: { container.startSeotdaBot(computers: $0, level: $1) }, onBack: { container.returnToHub() },
                   onGuide: { showingGuide = true }, onAttribution: { showingCredits = true }, resume: resume,
                   onOnline: { container.showLobby(.seotda) })
            .sheet(isPresented: $showingCredits) {
                NavigationStack { HwatuCreditsView() }.environment(\.theme, Theme.felt).preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showingGuide) { SeotdaGuideView(myHand: nil) }
    }
}

/// 섯다 판의 앱 연결. 새 경기는 가위바위보로 선을 정한 뒤 판이 열리고, 화면이 사건 재생을 마치면 판 세션에 알려 컴퓨터가 두며,
/// 나가면 지고 메뉴(방의 판이면 대기실)로 간다.
struct SeotdaPlayScreen: View {
    let match: SeotdaLocalMatch
    let container: AppContainer

    var body: some View {
        ZStack {
            if let model = match.model {
                SeotdaTableView(model: model, onAction: { action in
                    match.perform(action)
                    if case .leave = action { container.returnToMenu() }
                }, onPresented: { match.didFinishPresenting() }, onAgain: {
                    container.seotdaAgain(levels: match.levels.compactMap { $0 })
                })
            } else {
                FeltBackground().accessibilityHidden(true)
            }
        }
        // 컴퓨터가 하나면 두 사람 가위바위보(이긴 사람이 선·후), 둘·셋이면 여럿 가위바위보로 선과 방향을 정한다.
        .openingLayer(match.model == nil ? match.opening : nil, seatNames: match.players.map(\.name), firstLabels: ("선", "후"))
        .overlay {
            if match.model == nil, let multi = match.multiOpening {
                MultiOpeningView(presentation: multi.presentation,
                                 onThrow: { hand in Task { await match.throwHand(hand) } },
                                 onChoose: { clockwise in Task { await match.chooseDirection(clockwise: clockwise) } })
            }
        }
    }
}

/// 온라인 섯다 판의 앱 연결. 가위바위보(2좌석은 두 사람, 3–4좌석은 여럿)로 선이 정해지면 서버가 나눈 판을 그리고, 수는 서버로 보낸다.
/// 판 도중 나가면 그 판을 다이하고 일어나며(서버 `leave_match`), 끝났거나 일어났으면 결과에서 대기실로 돌아간다.
struct SeotdaOnlineScreen: View {
    let match: SeotdaOnlineMatch
    let onReturn: () -> Void

    var body: some View {
        ZStack {
            if let model = match.model {
                SeotdaTableView(model: model, onAction: { action in
                    if case .leave = action {
                        // 판 도중 스스로 나가면 그 판을 다이하고 일어나며, 판 화면에 남아 정산한 결과를 본 뒤 대기실로 간다.
                        if match.isFinished { onReturn() } else { Task { await match.perform(.leave) } }
                    } else {
                        Task { await match.perform(action) }
                    }
                }, onPresented: { match.didFinishPresenting() }, onAgain: onReturn, clock: match.clock)
            } else {
                FeltBackground().accessibilityHidden(true)
            }
        }
        // 표 화면이 보내기 단추와 명패 배지를 그릴 수 있게 반응을 환경값으로 내려 준다(`@Environment(\.tableReactions)`).
        .environment(\.tableReactions, match.reactions.map { board in TableReactions(board: board, send: { match.sendReaction($0) }) })
        .openingLayer(match.opening, seatNames: match.players.map(\.name), firstLabels: ("선", "후"))
        .overlay {
            if let multi = match.multiOpening {
                MultiOpeningView(presentation: multi.presentation,
                                 onThrow: { hand in Task { await multi.throwHand(hand) } },
                                 onChoose: { clockwise in Task { await multi.choose(clockwise: clockwise) } })
            }
        }
        .overlay { if let reactions = match.reactions { ReactionOverlay(board: reactions) } }
        .clockScreenPresence(match.setOnScreen)
    }
}
