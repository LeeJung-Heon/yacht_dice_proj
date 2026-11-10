import SwiftUI
import GameCore

/// 오목 한 판. 교차점을 탭해 자리를 고르고 "놓기"로 확정한다 — 로컬 2인은 한 기기에서 좌석이 번갈아 넘어간다.
struct OmokScreen: View {
    let match: OnlineMatch<Omok>
    var onReturn: () -> Void = {}
    var tournament: TournamentMatchContext? = nil
    var tournamentMatchInProgress = false
    @State private var showingTournamentLeave = false
    private func requestReturn() {
        if tournamentMatchInProgress { showingTournamentLeave = true }
        else { onReturn() }
    }

    private var spectating: Bool { tournament?.spectating == true }
    private var returnLabel: String { spectating ? "대기실로" : tournament != nil ? "대진표로" : "메뉴로" }
    @Environment(\.theme) private var inheritedTheme
    private var theme: Theme { inheritedTheme.accented(for: .omok) }
    @State private var preview: Omok.Move?
    @State private var animating: Omok.Move?
    @State private var turnBanner: String?
    @State private var moveToast: String?
    /// 채널이 3초 넘게 끊겨 있을 때만 띠를 보인다. 짧은 재접속은 조용히 지나간다.
    @State private var showDisconnected = false
    @State private var disconnectTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase

    private var seatNames: [String] { match.participants.map(\.displayName) }

    // 이모지 키보드가 열려도 판이 줄어들지 않는다 — 판 크기는 던지는 힘(컵퐁)과 터치 좌표가 기대는 값이다.
    var body: some View {
        layout.ignoresSafeArea(.keyboard)
            // 반응의 물결은 판만이 아니라 화면 전체를 덮는다.
            .overlay { if !spectating, let reactions = match.reactions { ReactionOverlay(board: reactions) } }
            .clockScreenPresence(match.setOnScreen)
            .openingLayer(spectating ? nil : match.opening, seatNames: seatNames, firstLabels: ("흑돌", "백돌"))
            .environment(\.theme, theme)
            .tournamentMatchTypeSize(tournament)
            .tournamentLeaveConfirmation(isPresented: $showingTournamentLeave, onLeave: onReturn)
    }

    private var layout: some View {
        ZStack {
            FeltBackground()
            VStack(spacing: 8) {
                if let tournament {
                    TournamentMatchHeader(context: tournament) { match.sendReaction($0) }
                }
                header
                seats.zIndex(1)
                OmokBoardView(state: match.state, preview: boardPreview.move, previewSeat: boardPreview.seat, animating: animating) { move in
                    guard !spectating, match.isLocalTurn, Omok.canApply(move, to: match.state) else { return }
                    preview = move
                    match.publishLive(move)
                    Haptics.shared.play(.selection)
                }
                .allowsHitTesting(!spectating)
                .padding(.horizontal, 4)
                HStack {
                    Text("19 × 19 · 다섯을 먼저 이으면 승리")
                    Spacer()
                    if let preview {
                        Text("\(preview.x + 1)열 · \(preview.y + 1)행").monospacedDigit()
                    }
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(theme.ivory.opacity(0.85))
                .padding(.horizontal, 12)
                actionBar
                Spacer(minLength: 0)
            }
            .overlay(alignment: .top) {
                if showDisconnected {
                    Label("연결 끊김 — 재연결 중", systemImage: "wifi.slash").font(.caption.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6).background(theme.ink.opacity(0.85), in: Capsule())
                        .foregroundStyle(theme.paper).padding(.top, 118).accessibilityIdentifier("online.connection")
                }
            }
            .overlay(alignment: .top) {
                if let error = match.lastTransportError {
                    Text(error).font(.caption.weight(.medium)).padding(8).background(.red.opacity(0.9), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.white).padding(.top, 48).accessibilityIdentifier("online.error")
                }
            }
            .overlay { if match.serverEnd == nil, let turnBanner { TurnBanner(text: turnBanner).transition(.scale(scale: 0.9).combined(with: .opacity)) } }
            .overlay(alignment: .top) {
                if match.serverEnd == nil, let moveToast { ScoreToast(text: moveToast).padding(.top, 118).transition(.move(edge: .top).combined(with: .opacity)) }
            }
        }
        .task { [animating = $animating] in
            match.onRemoteMove = { move, _ in await Self.replayRemote(move, into: animating) }
        }
        // 훅을 남겨 두면 match가 클로저를, 클로저가 화면 상태를 붙잡은 채 판이 접히지 않는다.
        .onDisappear { match.onRemoteMove = nil; match.publishLive(Omok.Move?.none) }
        .onChange(of: match.log.moves.count) { _, _ in preview = nil }
        .onChange(of: match.currentSeat, initial: true) { _, _ in
            if !spectating, match.outcome == nil, let seat = match.currentSeat {
                // 로컬 2인은 두 좌석 다 내 것이라 "내 차례"가 아무것도 알려주지 않는다. 이름을 부른다.
                showBanner(match.mode.facesOpponent && match.isLocalTurn ? "내 차례" : "\(seatNames[seat]) 차례")
            }
        }
        .onChange(of: match.lastRemoteMove?.id) { _, _ in
            guard let remote = match.lastRemoteMove else { return }
            showToast("\(seatNames[remote.seat]): \(remote.move.x + 1)열 \(remote.move.y + 1)행")
        }
        .onChange(of: match.isConnected, initial: true) { _, connected in
            disconnectTask?.cancel()
            if connected { withAnimation { showDisconnected = false } }
            else { disconnectTask = Task { try? await Task.sleep(for: .seconds(3)); guard !Task.isCancelled else { return }; withAnimation { showDisconnected = true } } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await match.resync() } }
            // 골라 둔 자리가 앱을 떠난 뒤에도 상대 화면에 남지 않게 거둔다.
            else { match.publishLive(Omok.Move?.none) }
        }
    }

    /// 판에 반투명하게 그릴 자리와 그 색. 내 차례면 내가 고른 자리, 아니면 상대가 지금 고른 자리다.
    private var boardPreview: (move: Omok.Move?, seat: Int) {
        if match.isLocalTurn { return (preview, match.localSeat ?? 0) }
        return (OmokLive.remotePreview(match.remoteLive(as: Omok.Move.self), in: match.state), Omok.currentSeat(match.state) ?? 0)
    }

    private var header: some View {
        VStack(spacing: 4) {
            HStack {
                Button(action: requestReturn) {
                    Image(systemName: "chevron.left").foregroundStyle(theme.ivory).frame(width: 44, height: 44)
                }
                    .accessibilityIdentifier(spectating ? "tournament.match.leave" : "header.menu").accessibilityLabel(returnLabel)
                Spacer()
                Text("오목").font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(theme.ivory)
                Spacer()
                Text("\(match.log.moves.count)수").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(theme.brass).accessibilityIdentifier("header.status")
                if !spectating, let reactions = match.reactions {
                    ReactionButton(canSend: reactions.canSend) { match.sendReaction($0) }
                }
            }
            MatchStakeChip(game: .omok, stake: tournament == nil ? match.stake : nil)
        }
        .padding(.leading, 4).padding(.trailing, 16)
    }

    /// 명패 둘이다. 현재 차례는 게임 강조색이며 원격 상대는 접속 점을 표시한다.
    private var seats: some View {
        HStack(spacing: 8) {
            ForEach(0..<2, id: \.self) { seat in
                let current = match.currentSeat == seat
                let highlighted = current || match.opening?.winningSeat == seat
                HStack(spacing: 6) {
                    Circle().fill(match.state.stone(forSeat: seat) == 1 ? .black : .white).frame(width: 12, height: 12).overlay(Circle().stroke(.black.opacity(0.4)))
                    if case .remote = match.participants[seat] {
                        Circle().fill((match.clock?.present[seat] ?? match.opponentPresent) ? Color.green : theme.inkSecondary.opacity(0.5)).frame(width: 7, height: 7)
                            .overlay(Circle().strokeBorder(highlighted ? theme.brassInk : .clear, lineWidth: 1.5))
                            .accessibilityIdentifier("players.presence.\(seat)")
                            .awayBadge(match.awayCountdown(for: seat), seat: seat)
                    }
                    SeatAvatar(participant: match.participants[seat], online: match.mode.isOnline)
                    SeatNameMoney(name: seatNames[seat], money: match.seatMoney[seat], seat: seat).font(.caption.weight(.semibold)).lineLimit(1)
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(highlighted ? theme.brassInk : theme.ink)
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .paperCard(padding: 0, cornerRadius: 18,
                           fill: highlighted ? theme.brass : theme.leather,
                           bottom: highlighted ? theme.brassDeep : theme.cardBottom)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("players.seat.\(seat)")
                .safetyMenu(match.participants[seat], online: match.mode.isOnline)
                .accessibilityLabel("\(seatNames[seat])\(current ? ", 현재 차례" : "")\(SeatMoneyText.reading(match.seatMoney[seat]))")
                .clockRing(match.turnCountdown(for: seat), seat: seat, ink: highlighted ? theme.brassInk : theme.ink)
                .reactionBadge(match.reactions?.badge(for: seat)?.emoji, seat: seat)
                .openingBubble(match.opening, seat: seat)
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder private var actionBar: some View {
        if let outcome = match.outcome {
            VStack(spacing: 10) {
                Text(resultText(outcome)).font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("omok.result")
                ServerEndReason(end: match.serverEnd, localSeat: match.localSeat)
                MoneyResultView(mode: match.mode)
                Button(action: onReturn) { Label(returnLabel, systemImage: "chevron.left").frame(maxWidth: .infinity).brassButton(prominent: true) }
                    .buttonStyle(.plain).accessibilityIdentifier("omok.back")
            }
            .paperCard(ConcentricCards.button(inset: 14)).padding(.horizontal, 16)
        } else if spectating {
            EmptyView()
        } else if match.isComputerThinking {
            Text("컴퓨터가 생각 중").font(.callout.weight(.medium)).foregroundStyle(theme.ivory)
                .frame(maxWidth: .infinity, minHeight: 44).accessibilityIdentifier("computer.thinking")
        } else {
            Button {
                guard !spectating, let move = preview else { return }
                Task {
                    if await match.play(move) {
                        SoundPlayer.shared.play(SoundSynth.stamp(), key: "stamp")
                        Haptics.shared.play(.impactRigid)
                    }
                }
            } label: {
                Text(preview == nil ? "교차점을 탭해 자리를 고른다" : "놓기").frame(maxWidth: .infinity)
                    .brassButton(prominent: preview != nil,
                                 foreground: preview == nil ? theme.brass : nil,
                                 disabledOpacity: preview == nil && match.isLocalTurn ? 1 : 0.45)
            }
            .buttonStyle(OmokPlaceButtonStyle())
            .disabled(preview == nil || !match.isLocalTurn)
            .accessibilityIdentifier("omok.place")
            .padding(.horizontal, 16)
        }
    }

    private func resultText(_ outcome: Outcome) -> String {
        if let end = match.serverEnd { return end.title(localSeat: match.localSeat) }
        switch outcome {
        case .draw: return "무승부"
        case .win(let seat):
            if match.mode.facesOpponent { return match.localSeat == seat ? "승리!" : "패배" } else { return "\(seatNames[seat]) 승리" }
        }
    }

    /// 상대 수를 잠깐 크게 그렸다 돌려놓는다. 이 함수가 끝난 뒤에야 로그에 더해진다.
    ///
    /// 화면 상태 바인딩만 받는 정적 함수다. 훅이 뷰 값을 담으면 그 안의 `match`까지 함께 잡혀
    /// `match → onRemoteMove → match` 고리가 되고, 판을 떠나도 세션이 살아남는다.
    private static func replayRemote(_ move: Omok.Move, into animating: Binding<Omok.Move?>) async {
        withAnimation(.easeOut(duration: 0.25)) { animating.wrappedValue = move }
        SoundPlayer.shared.play(SoundSynth.stamp(), key: "stamp")
        try? await Task.sleep(for: .milliseconds(250))
        animating.wrappedValue = nil
    }

    private func showBanner(_ text: String) {
        withAnimation(.spring(duration: 0.3)) { turnBanner = text }
        Task { try? await Task.sleep(for: .seconds(1.2)); withAnimation(.easeOut(duration: 0.3)) { if turnBanner == text { turnBanner = nil } } }
    }

    private func showToast(_ text: String) {
        withAnimation { moveToast = text }
        Task { try? await Task.sleep(for: .seconds(2)); withAnimation { if moveToast == text { moveToast = nil } } }
    }
}

/// 비활성 안내의 색은 BrassButton에서 정하며 기본 단추 스타일의 추가 흐림은 적용하지 않는다.
private struct OmokPlaceButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
