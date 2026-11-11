import SwiftUI
import GameCore

/// 뱀주사위 메뉴의 앱 연결. 컴퓨터 수·맵으로 새 경기를 열고, 저장된 경기가 있으면 이어 하기 카드를 보인다.
struct SnakesMenuScreen: View {
    let container: AppContainer
    @State private var showingGuide = false

    private var resume: (subtitle: String, action: () -> Void)? {
        guard let saved = container.savedSnakes else { return nil }
        return (saved.subtitle, { container.resumeSnakes() })
    }

    var body: some View {
        SnakesMenu(onStart: { container.startSnakesBot(computers: $0, map: $1) }, onBack: { container.returnToHub() },
                   onGuide: { showingGuide = true }, resume: resume, onOnline: { container.showLobby(.snakes) })
            .sheet(isPresented: $showingGuide) { SnakesGuideView(map: nil) }
    }
}

/// 뱀주사위 판의 앱 연결. 새 경기는 가위바위보로 선을 정한 뒤 판이 열리고, 화면이 사건 재생을 마치면 판 세션에 알려 컴퓨터가 굴리며,
/// 나가면 지고 메뉴로 간다. 결과의 "한 판 더"는 같은 컴퓨터 수·같은 맵으로 새 경기를 연다.
struct SnakesPlayScreen: View {
    let match: SnakesLocalMatch
    let container: AppContainer

    var body: some View {
        ZStack {
            if let model = match.model {
                SnakesTableView(model: model, onAction: { action in
                    match.perform(action)
                    if case .leave = action { container.returnToMenu() }
                }, onPresented: { match.didFinishPresenting() }, onAgain: { container.snakesAgain() })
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

/// 온라인 뱀주사위 판의 앱 연결. 가위바위보(2좌석은 두 사람, 3–4좌석은 여럿)로 선이 정해지면 서버가 연 판을 그리고, 굴림은 서버로 보낸다.
/// 판 도중 나가면 서버 `leave_match`로 나가며(판돈을 잃는다) 판 화면에 남아 정산한 결과를 본 뒤 대기실로 간다.
struct SnakesOnlineScreen: View {
    let match: SnakesOnlineMatch
    let onReturn: () -> Void

    var body: some View {
        ZStack {
            if let model = match.model {
                SnakesTableView(model: model, onAction: { action in
                    if case .leave = action {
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
