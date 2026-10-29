import SwiftUI

@main
struct YachtDiceApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var container = AppContainer()

    var body: some Scene {
        WindowGroup {
            AppRootContent(container: container)
                .environment(container.profiles)
        }
    }
}

/// 컨테이너의 현재 판을 화면에 연결한다. 같은 종류의 새 판으로도 바로 바뀔 수 있다.
struct AppRootContent: View {
    let container: AppContainer
    @Environment(\.scenePhase) private var scenePhase
    @State private var narrowScreen = false

    var body: some View {
        ThemedRoot {
            if let presentation = FakeGroupResultScreen.presentation() {
                FakeGroupResultScreen(presentation: presentation)
            } else if let count = FakeGroupStripScreen.countArgument {
                FakeGroupStripScreen(count: count)
            } else if let presentation = FakeMultiOpeningScreen.presentation() {
                FakeMultiOpeningScreen(presentation: presentation)
            } else if let scenario = GroupOverlayFixture.requested(in: ProcessInfo.processInfo.arguments) {
                GroupOverlayFixture(scenario: scenario)
            } else {
                switch container.status {
                case .hub:
                    HubScreen(container: container)
                case .lobby(let game):
                    LobbyScreen(container: container, game: game)
                case .room(let game):
                    RoomScreen(container: container, game: game)
                case .codeMenu(let game):
                    NavigationStack {
                        OnlineMenu(container: container, game: game)
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button { container.showLobby(game) } label: { Image(systemName: "chevron.left") }
                                        .accessibilityLabel("로비로")
                                }
                            }
                            .navigationDestination(for: WalletRoute.self) { _ in WalletScreen(wallet: container.wallet) }
                    }
                    .environment(\.theme, Theme.felt).tint(Theme.felt.brass)
                case .menu(.yacht):
                    MenuScreen(container: container)
                case .menu(.omok):
                    OmokMenu(container: container)
                case .menu(.cuppong):
                    CupPongMenu(container: container)
                case .menu(.alkkagi):
                    AlkkagiMenu(container: container)
                case .menu(.archery):
                    ArcheryMenu(container: container)
                case .playingArchery(let match):
                    ArcheryScreen(match: match, onReturn: { container.returnToMenu() }, onAgain: {
                        switch match.mode {
                        case .versusBot(let difficulty): container.startArcheryBot(difficulty)
                        case .passAndPlay(let names): container.startArcheryLocal(names: names)
                        default: container.returnToMenu()
                        }
                    })
                        .onlineSafetyHint(active: match.mode.isOnline && match.opening == nil)
                        .id(ObjectIdentifier(match))
                case .playingOmok(let match):
                    OmokScreen(match: match, onReturn: { container.returnToMenu() })
                        .onlineSafetyHint(active: match.mode.isOnline && match.opening == nil)
                        .id(ObjectIdentifier(match))
                case .playingCupPong(let match):
                    CupPongScreen(match: match, service: container.supabase, onReturn: { container.returnToMenu() })
                        .onlineSafetyHint(active: match.mode.isOnline && match.opening == nil)
                        .id(ObjectIdentifier(match))
                case .playingAlkkagi(let match):
                    AlkkagiScreen(match: match, onReturn: { container.returnToMenu() })
                        .onlineSafetyHint(active: match.mode.isOnline && match.opening == nil)
                        .id(ObjectIdentifier(match))
                case .playing(let session):
                    if let stage = container.currentStage {
                        GameScreen(session: session, stage: stage, onReturnToMenu: { container.returnToMenu() },
                                   groupMatchInProgress: container.groupMatchInProgress, groupStake: container.rooms.room?.stake ?? 0)
                            .id(ObjectIdentifier(session))
                    }
                case .failed(let message):
                    ContentUnavailableView("시작할 수 없습니다", systemImage: "exclamationmark.triangle",
                                           description: Text(message))
                }
            }
        }
        // 받은 초대의 수락·거절 팝업은 하던 화면을 끊지 않고 그 위에 뜬다.
        .accessibilityHidden(container.showingInvites)
        .overlay {
            if container.showingInvites {
                InvitePopup(container: container).environment(\.theme, Theme.felt).tint(Theme.felt.brass)
            }
        }
        // 다섯 게임의 결과 카드가 판돈 결과를 읽는다.
        .environment(container.wallet)
        .environment(\.isNarrowScreen, narrowScreen)
        .onGeometryChange(for: Bool.self) { $0.size.width < 400 } action: { narrowScreen = $0 }
        // 앉아 있는 대기실의 접속 소식은 앱이 앞에 있는 동안만 보낸다.
        .onChange(of: scenePhase) { _, phase in container.rooms.foreground = phase == .active }
    }
}
