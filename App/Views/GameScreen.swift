import SwiftUI
import YachtCore
import DiceTrajectory

struct GameScreen: View {
    let session: GameSession
    let stage: DiceStage
    var onReturnToMenu: () -> Void = {}
    var groupMatchInProgress = false
    var groupStake = 0

    @Environment(\.theme) private var inheritedTheme
    private var theme: Theme { inheritedTheme.accented(for: .yacht) }
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool {
        systemReduceMotion || ProcessInfo.processInfo.arguments.contains("-fakeGroupReduceMotion")
    }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// 채널이 3초 넘게 끊겨 있을 때만 띠를 보인다. 짧은 재접속은 조용히 지나간다.
    @State private var showDisconnected = false
    @State private var disconnectTask: Task<Void, Never>?
    @State private var feedback = FeedbackCoordinator()
    /// 점수판에 펼친 좌석. nil이면 현재 차례를 따라간다.
    @State private var viewedSeat: Int?
    /// 턴이 바뀔 때 잠깐 보이는 배너.
    @State private var turnBanner: Int?
    @State private var bannerTask: Task<Void, Never>?
    /// 상대가 방금 기록한 칸과 점수. 헤더 아래에 잠깐 뜬다.
    @State private var scoreToast: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var showingLeave = false
    @State private var dropToast: GameSession.SeatDrop?
    @State private var dropTask: Task<Void, Never>?

    // 이모지 키보드가 열려도 판이 줄어들지 않는다 — 판 크기는 던지는 힘(컵퐁)과 터치 좌표가 기대는 값이다.
    var body: some View {
        layout.ignoresSafeArea(.keyboard)
            // 반응의 물결은 판만이 아니라 화면 전체를 덮는다.
            .overlay { if let reactions = session.reactions { ReactionOverlay(board: reactions) } }
            .clockScreenPresence(session.setOnScreen)
            .openingLayer(session.opening, seatNames: session.participants.map(\.displayName))
            // 3–4인 판의 선공은 모두가 함께 내는 가위바위보로 정한다. 정해질 때까지 판을 덮는다.
            .overlay {
                if let multi = session.multiOpening {
                    MultiOpeningView(presentation: multi.presentation,
                                     onThrow: { hand in Task { await multi.throwHand(hand) } },
                                     onChoose: { clockwise in Task { await multi.choose(clockwise: clockwise) } })
                }
            }
            .onlineSafetyHint(active: session.record.mode.isOnline && session.opening == nil && session.multiOpening == nil
                              && session.serverEnd == nil && session.visibleState.phase != .finished
                              && turnBanner == nil && dropToast == nil && !showingLeave)
            // 판 전체를 덮어 머리말과 주사위에도 입력이 가지 않게 한다.
            .accessibilityHidden(showingLeave)
            .overlay {
                if showingLeave {
                    LeaveGroupMatchPopup(stake: groupStake, started: session.groupMatchStarted,
                                         onLeave: { showingLeave = false; onReturnToMenu() },
                                         onStay: { showingLeave = false })
                }
            }
            .environment(\.theme, theme)
            .transaction { transaction in
                if reduceMotion && session.participants.count > 2 {
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
            }
            .onDisappear {
                bannerTask?.cancel(); toastTask?.cancel(); dropTask?.cancel(); disconnectTask?.cancel()
            }
    }

    /// 주사위 무대가 차지하는 화면 높이 비율. 큰 글자에서 판이 끝나면 결과 카드(판돈 줄 포함)가 들어가도록 무대를 줄인다.
    private var stageFraction: CGFloat {
        if scrollsGroup { return 0.22 }
        if dynamicTypeSize.isAccessibilitySize, session.visibleState.phase == .finished || session.serverEnd != nil { return 0.18 }
        return session.participants.count > 2 ? 0.33 : (session.participants.count > 1 ? 0.37 : 0.41)
    }

    private var scrollsGroup: Bool { session.participants.count > 2 && dynamicTypeSize.isAccessibilitySize }
    private var scrollsMatch: Bool {
        scrollsGroup || (dynamicTypeSize.isAccessibilitySize && session.record.mode.isOnline)
    }
    private var groupFinished: Bool {
        session.participants.count > 2 && (session.visibleState.phase == .finished || session.serverEnd != nil)
    }
    private var showsClassicOnlineResult: Bool {
        dynamicTypeSize.isAccessibilitySize && session.participants.count <= 2 && session.record.mode.isOnline
            && (session.visibleState.phase == .finished || session.serverEnd != nil)
    }

    private var layout: some View {
        GeometryReader { geometry in
            ZStack {
                FeltBackground().accessibilityHidden(true)
                if groupFinished {
                    GameOverBar(session: session, onReturnToMenu: onReturnToMenu)
                } else {
                    VStack(spacing: 0) {
                        header
                        if showsClassicOnlineResult {
                            // 끝난 판에서는 결과를 먼저 읽고 넘긴다. 진행 중 주사위 무대의 크기는 그대로 둔다.
                            ScrollView {
                                GameOverBar(session: session, onReturnToMenu: onReturnToMenu)
                                    .padding(.vertical, 12)
                            }
                        } else if scrollsMatch {
                            // 큰 글자에서는 머리말을 남기고 명패부터 점수판까지 이어서 넘겨 모든 조작에 닿게 한다.
                            ScrollView {
                                matchContents(height: geometry.size.height)
                            }
                        } else {
                            matchContents(height: geometry.size.height)
                        }
                    }
                }
            }
            .overlay(alignment: .top) {
                if showDisconnected {
                    Label("연결 끊김 — 재연결 중", systemImage: "wifi.slash")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(theme.ink.opacity(0.85), in: Capsule())
                        .foregroundStyle(theme.paper)
                        .padding(.top, session.participants.count > 1 ? 118 : 60)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .accessibilityIdentifier("online.connection")
                }
            }
            .overlay(alignment: .top) {
                if let error = session.lastTransportError {
                    Text(error)
                        .font(.caption)
                        .padding(8)
                        .background(.red.opacity(0.9), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.white)
                        .padding(.top, 48)
                        .accessibilityIdentifier("online.error")
                }
            }
            .overlay {
                if session.opening == nil && session.pendingHandoff {
                    HandoffOverlay(playerName: session.currentParticipant.displayName) {
                        session.acknowledgeHandoff()
                    }
                }
            }
            .overlay(alignment: session.participants.count > 2 ? .top : .center) {
                if session.serverEnd == nil, dropToast == nil, let seat = turnBanner {
                    let participant = session.participants[seat]
                    if session.participants.count > 2 {
                        GroupTurnBanner(name: participant.displayName, isBot: participant.isBot,
                                        isMe: participant.isHuman && session.isLocalTurn)
                            .padding(.top, 16)
                            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    } else {
                        TurnBanner(text: participant.isHuman && session.isLocalTurn ? "내 차례" : "\(participant.displayName)의 차례")
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                    }
                }
            }
            .overlay(alignment: .top) {
                if let dropToast {
                    GroupDropToast(name: session.participants[dropToast.seat].displayName,
                                   reason: .init(rawValue: dropToast.reason ?? "left") ?? .left)
                        .padding(.top, 118)
                } else if session.serverEnd == nil, let scoreToast {
                    ScoreToast(text: scoreToast)
                        .padding(.top, session.participants.count > 1 ? 118 : 60)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .onChange(of: session.currentSeat, initial: true) { _, seat in
            viewedSeat = nil
            if let seat { showTurnBanner(for: seat) }
        }
        .onChange(of: session.isConnected, initial: true) { _, connected in
            disconnectTask?.cancel()
            if connected {
                withAnimation { showDisconnected = false }
            } else {
                disconnectTask = Task {
                    try? await Task.sleep(for: .seconds(3))
                    guard !Task.isCancelled else { return }
                    withAnimation { showDisconnected = true }
                }
            }
        }
        .onChange(of: session.lastOpponentCommit?.id) { _, _ in
            guard let commit = session.lastOpponentCommit else { return }
            let name = session.participants[commit.seat].displayName
            showScoreToast("\(name): \(commit.category.displayName) \(commit.points)점 기록")
        }
        .onChange(of: session.lastDrop) { old, drop in
            guard let drop, session.isGroup, session.participants.indices.contains(drop.seat) else { return }
            // 시계가 로그보다 늦으면 같은 알림의 이유만 바꾸고 수명을 다시 시작하지 않는다.
            if old?.id == drop.id {
                if dropToast?.id == drop.id { dropToast = drop }
                return
            }
            showDropToast(drop)
        }
        .onChange(of: reduceMotion, initial: true) { _, newValue in
            session.reduceMotion = newValue
        }
        .task { feedback.attach(session) }
        // 앱이 뒤로 갔다 오면 Realtime이 끊겨 있을 수 있으니 서버를 바로 다시 읽는다
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await session.resync() } }
        }
    }

    /// 명패부터 점수판까지. 머리말은 넘기지 않고 위에 남는다.
    private func matchContents(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            if session.participants.count > 1 {
                PlayerStrip(session: session, viewedSeat: viewedSeat) { seat in
                    viewedSeat = seat == session.visibleState.currentPlayer ? nil : seat
                }
                .padding(.vertical, 8).zIndex(1)
            }
            if session.participants.count > 2, session.currentSeat != nil {
                Text("\(session.currentParticipant.displayName) 차례")
                    .font(.caption.weight(.heavy)).foregroundStyle(theme.brass)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("group.turn.current")
            }
            DiceStageView(stage: stage) { slot in
                Task { await session.send(.toggleHold(slot)) }
            }
            .frame(height: height * stageFraction)
            .contentShape(Rectangle())
            // 큰 글자의 세로 넘김이 던지기로 해석되지 않게 한다. 굴리기 단추는 그대로 쓴다.
            .gesture(throwGesture, including: scrollsMatch ? .subviews : .all)
            Group {
                if session.visibleState.phase == .finished || session.serverEnd != nil {
                    GameOverBar(session: session, onReturnToMenu: onReturnToMenu)
                } else {
                    ActionBarView(session: session)
                }
            }
            .padding(.vertical, 12)
            if scrollsMatch {
                ScoreboardView(session: session, seat: viewedSeat)
            } else {
                ScrollView { ScoreboardView(session: session, seat: viewedSeat) }
            }
        }
    }

    /// 2인 이상일 때 턴이 바뀌면 누구 차례인지 1.6초 동안 크게 보여준다. 패스앤플레이는 핸드오프가 대신한다.
    private func showTurnBanner(for seat: Int) {
        guard session.currentSeat != nil, session.participants.count > 1, session.visibleState.phase != .finished,
              !session.pendingHandoff else { return }
        bannerTask?.cancel()
        let animation: Animation? = reduceMotion ? (session.participants.count > 2 ? .easeOut(duration: 0.2) : nil) : .spring(duration: 0.3)
        withAnimation(animation) { turnBanner = seat }
        bannerTask = Task {
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion && session.participants.count <= 2 ? nil : .easeOut(duration: 0.25)) { turnBanner = nil }
        }
    }

    private func showDropToast(_ drop: GameSession.SeatDrop) {
        dropTask?.cancel()
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.3)) { dropToast = drop }
        dropTask = Task {
            do { try await Task.sleep(for: .milliseconds(2200)) } catch { return }
            withAnimation(.easeOut(duration: 0.25)) { dropToast = nil }
        }
    }

    /// 상대나 봇이 기록한 칸과 점수를 2초 동안 보여준다.
    private func showScoreToast(_ text: String) {
        toastTask?.cancel()
        withAnimation(reduceMotion ? nil : .spring(duration: 0.3)) { scoreToast = text }
        toastTask = Task {
            try? await Task.sleep(for: .milliseconds(2200))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { scoreToast = nil }
        }
    }

    private var stackedHeader: Bool { dynamicTypeSize.isAccessibilitySize }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            headerRow.dynamicTypeSize(...DynamicTypeSize.accessibility1)
            MatchStakeChip(game: .yacht, stake: session.stake)
            if stackedHeader {
                headerStatus.frame(maxWidth: .infinity, alignment: .trailing)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            Button {
                if groupMatchInProgress { showingLeave = true } else { onReturnToMenu() }
            } label: {
                Image(systemName: "chevron.left").font(.headline).foregroundStyle(theme.ivory)
                    .frame(width: 32, height: 32)
            }
            .accessibilityIdentifier("header.menu")
            .accessibilityLabel("메뉴로")
            VStack(alignment: .leading, spacing: 4) {
                // combine을 이 Group에만 걸어서 header.turn의 label이 항상 턴
                // 텍스트가 되게 한다. 바깥 HStack 전체에 걸면 "게임 종료"까지
                // 합쳐져서 두 상태를 구분할 라벨도, 별도로 찾을 static text도
                // 없어진다.
                Group {
                    Text("Turn \(session.visibleState.turnIndex)/\(YachtCore.turnCount)")
                        .font(.system(.headline, design: .rounded, weight: .heavy))
                        .foregroundStyle(theme.ivory)
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("header.turn")
                .accessibilityRemoveTraits(.isStaticText)
                TurnProgress(current: session.visibleState.turnIndex - (session.visibleState.phase == .finished ? 0 : 1),
                             total: YachtCore.turnCount)
                    .frame(width: 120)
            }
            Spacer()
            if !stackedHeader { headerStatus }
            if let reactions = session.reactions {
                ReactionButton(canSend: reactions.canSend) { session.sendReaction($0) }
            }
        }
    }

    /// 큰 글자에서는 상태를 다음 줄에 두어 턴과 반응 단추가 서로 밀지 않게 한다.
    /// 3인 이상은 명패 아래 차례 줄(`group.turn.current`)이 누구 차례인지 말하므로 여기서는 끝남만 보인다.
    @ViewBuilder private var headerStatus: some View {
        if session.visibleState.phase == .finished || session.serverEnd != nil {
            Text("게임 종료").font(.headline).foregroundStyle(theme.brass)
        } else if session.participants.count <= 2, session.currentSeat != nil, case .bot = session.currentParticipant {
            Text("컴퓨터가 생각 중").font(.subheadline).foregroundStyle(theme.ivory.opacity(0.8))
                .accessibilityIdentifier("header.status")
        } else if session.participants.count <= 2, session.currentSeat != nil, case .remote = session.currentParticipant {
            Text("상대 차례").font(.subheadline).foregroundStyle(theme.ivory.opacity(0.8))
                .lineLimit(1).minimumScaleFactor(0.8)
                .accessibilityIdentifier("header.status")
        }
    }

    /// 위로 쓸어올리면 던진다. 좌우 성분으로 궤적 그룹을 고른다.
    private var throwGesture: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                // 아래로 쓸어내린 것은 던지기가 아니다
                guard value.translation.height < -20 else { return }
                let horizontal = value.translation.width
                session.nextThrowDirection = if horizontal < -40 {
                    .left
                } else if horizontal > 40 {
                    .right
                } else {
                    .center
                }
                Task { await session.send(.roll) }
            }
    }
}
