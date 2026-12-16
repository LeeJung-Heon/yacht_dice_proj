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
    @State private var tournamentPreviewDismissed = false
    @State private var narrowScreen = false

    var body: some View {
        ThemedRoot {
            if ProcessInfo.processInfo.arguments.contains("-walletEntryFixture") {
                WalletEntryFixtureScreen()
            } else if ProcessInfo.processInfo.arguments.contains("-fakeHwatuGallery") {
                HwatuGalleryScreen()
            } else if let scene = SnakesFixtureScreen.requested(ProcessInfo.processInfo.arguments) { SnakesFixtureScreen(scene: scene)
            } else if let scene = SeotdaFixtureScreen.requested(ProcessInfo.processInfo.arguments) {
                SeotdaFixtureScreen(scene: scene)
            } else if let scene = MatgoFixtureScreen.requested(ProcessInfo.processInfo.arguments) {
                MatgoFixtureScreen(scene: scene)
            } else if !tournamentPreviewDismissed, let configuration = TournamentMatchPreviewScreen.configuration(from: ProcessInfo.processInfo.arguments) {
                TournamentMatchPreviewScreen(configuration: configuration) { tournamentPreviewDismissed = true }
            } else if !tournamentPreviewDismissed, let mode = TournamentPreviewScreen.mode(from: ProcessInfo.processInfo.arguments) {
                TournamentPreviewScreen(mode: mode) { tournamentPreviewDismissed = true }
            } else if let presentation = FakeGroupResultScreen.presentation() {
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
                case .menu(.matgo):
                    MatgoMenuScreen(container: container)
                case .menu(.seotda):
                    SeotdaMenuScreen(container: container)
                case .menu(.snakes):
                    SnakesMenuScreen(container: container)
                case .menu(.apple):
                    AppleMenu(onStart: { container.startApple(computers: $0) }, onBack: { container.returnToHub() },
                              best: container.appleSoloBest, onOnline: { container.showLobby(.apple) })
                case .tournament:
                    TournamentScreen(container: container)
                case .playingArchery(let match):
                    // 토너먼트 판의 "한 판 더"는 온라인 판처럼 메뉴로(토너먼트 화면으로) 간다.
                    ArcheryScreen(match: match, onReturn: { container.returnToMenu() }, onAgain: {
                        container.archeryAgain()
                    }, tournament: tournamentContext(match.mode),
                                  tournamentMatchInProgress: container.tournamentMatchInProgress)
                        .environment(\.tournamentSpectators, container.tournament?.spectators)
                        .onlineSafetyHint(active: match.mode.isOnline && match.opening == nil)
                        .id(ObjectIdentifier(match))
                case .playingOmok(let match):
                    OmokScreen(match: match, onReturn: { container.returnToMenu() }, tournament: tournamentContext(match.mode),
                                  tournamentMatchInProgress: container.tournamentMatchInProgress)
                        .environment(\.tournamentSpectators, container.tournament?.spectators)
                        .onlineSafetyHint(active: match.mode.isOnline && match.opening == nil)
                        .id(ObjectIdentifier(match))
                case .playingMatgo(let match):
                    MatgoScreen(match: match, onReturn: { container.returnToMenu() }, onAgain: {
                        if case .versusBot(let difficulty) = match.mode { container.startMatgoBot(difficulty) } else { container.returnToMenu() }
                    })
                    .id(ObjectIdentifier(match))
                case .playingSeotda(let match):
                    SeotdaPlayScreen(match: match, container: container)
                        .id(ObjectIdentifier(match))
                case .playingSnakes(let match):
                    SnakesPlayScreen(match: match, container: container)
                        .id(ObjectIdentifier(match))
                case .playingApple(let match):
                    AppleScreen(match: match, onAgain: { container.appleAgain() }, onReturn: { container.returnToMenu() })
                        .id(ObjectIdentifier(match))
                case .playingSnakesOnline(let match):
                    SnakesOnlineScreen(match: match, onReturn: { container.returnToMenu() })
                        .id(ObjectIdentifier(match))
                case .playingAppleOnline(let match):
                    AppleOnlineScreen(match: match, onReturn: { container.returnToMenu() })
                        .id(ObjectIdentifier(match))
                case .playingMatgoOnline(let match):
                    MatgoOnlineScreen(match: match, onReturn: { container.returnToMenu() })
                        .id(ObjectIdentifier(match))
                case .playingSeotdaOnline(let match):
                    SeotdaOnlineScreen(match: match, onReturn: { container.returnToMenu() })
                        .id(ObjectIdentifier(match))
                case .playingCupPong(let match):
                    CupPongScreen(match: match, service: container.supabase, onReturn: { container.returnToMenu() })
                        .onlineSafetyHint(active: match.mode.isOnline && match.opening == nil)
                        .id(ObjectIdentifier(match))
                case .playingAlkkagi(let match):
                    AlkkagiScreen(match: match, onReturn: { container.returnToMenu() }, tournament: tournamentContext(match.mode),
                                  tournamentMatchInProgress: container.tournamentMatchInProgress)
                        .environment(\.tournamentSpectators, container.tournament?.spectators)
                        .onlineSafetyHint(active: match.mode.isOnline && match.opening == nil)
                        .id(ObjectIdentifier(match))
                case .playing(let session):
                    if let stage = container.currentStage {
                        GameScreen(session: session, stage: stage, onReturnToMenu: { container.returnToMenu() },
                                   groupMatchInProgress: container.groupMatchInProgress,
                                   groupStake: session.stake ?? container.rooms.room?.stake ?? 0)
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
        // 서버가 나를 대기실에서 뺀 까닭은 로비로 돌아간 뒤에도 보이도록 화면들의 공통 부모에 붙인다.
        .accessibilityHidden(container.rooms.notice != nil)
        .overlay {
            if let notice = container.rooms.notice {
                RoomNoticePopup(notice: notice) { container.rooms.dismissNotice() }
                    .environment(\.theme, Theme.felt)
            }
        }
        // 다섯 게임의 결과 카드가 판돈 결과를 읽는다.
        .environment(container.wallet)
        .missionAwards(container)
        .environment(\.isNarrowScreen, narrowScreen)
#if DEBUG
        // 지정 시뮬레이터에서 맞고 로비도 375pt 너비로 점검한다.
        .frame(maxWidth: ProcessInfo.processInfo.arguments.contains("-matgoOnlineNarrow") ? 375 : .infinity)
#endif
        .onGeometryChange(for: Bool.self) { $0.size.width < 400 } action: { narrowScreen = $0 }
#if DEBUG
        .modifier(MatgoPhone17eViewport())
        .frame(maxWidth: .infinity)
#endif
        // 앉아 있는 대기실의 접속 소식은 앱이 앞에 있는 동안만 보낸다.
        .onChange(of: scenePhase) { _, phase in container.rooms.foreground = phase == .active }
    }

    /// 토너먼트 대진 판이면 머리띠 문맥. 로컬·컴퓨터 판과 일반 온라인 판은 nil이다.
    private func tournamentContext(_ mode: GameMode) -> TournamentMatchContext? {
        guard case .online(let id) = mode else { return nil }
        return container.tournamentContext(matchID: id)
    }
}

#if DEBUG
/// iPhone 17e는 1170×2532px를 3배율로 표시하므로 논리 해상도는 390×844pt다.
/// 시험에서는 지정 기기의 안전 영역을 유지하고 화면 크기만 재현한다.
private struct MatgoPhone17eViewport: ViewModifier {
    func body(content: Content) -> some View {
        if ProcessInfo.processInfo.arguments.contains("-matgo17e") {
            GeometryReader { geometry in
                content
                    .frame(width: 390, height: min(geometry.size.height, 844 - geometry.safeAreaInsets.top - geometry.safeAreaInsets.bottom))
                    .clipped()
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
        } else { content }
    }
}
#endif
