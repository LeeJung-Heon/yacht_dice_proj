import Foundation
import SwiftUI
import UIKit
import GameCore

/// 알까기 한 판. 판이 열리면 먼저 제 진영에 돌 다섯을 놓고, 그다음부터는
/// 내 돌을 잡아 당겼다 놓으면 새총처럼 반대로 튕겨 나가고,
/// 시뮬레이션이 만든 프레임을 흐른 시간으로 이어 화면 주사율로 재생한다 — 로컬 2인은 한 기기에서 좌석이 번갈아 넘어간다.
struct AlkkagiScreen: View {
    let match: OnlineMatch<Alkkagi>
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
    private var theme: Theme { inheritedTheme.accented(for: .alkkagi) }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    /// 잡은 돌과 손가락의 격자 위치. 배치 중에는 초안의 돌을, 튕길 때는 판 위의 돌을 가리킨다.
    @State private var grabbed: Int?
    @State private var finger: Alkkagi.Point?
    /// 배치 좌석이나 단계가 바뀌면 이전 단계에서 시작한 모든 접촉을 무효로 한다.
    @State private var inputGeneration = 0
    /// 회전은 이 화면에만 남는다. 연속 각도로 그려 360도를 넘어도 스냅이 거꾸로 돌지 않는다.
    @State private var rotationDegrees = 0.0
    @State private var rotationStart: Double?
    @State private var snappedTurns = 0
    @State private var isSnapping = false
    /// 확정하기 전의 배치와 그 임자. 좌석을 함께 들어 앞 좌석의 초안이 다음 좌석의 돌로 보이지 않는다.
    @State private var draft: (seat: Int, points: [Alkkagi.Point])?
    /// 한 기기에서 좌석이 넘어간 직후에는 "배치 완료"를 잠근다. 두 번 두드린 손가락이 다음 사람 몫까지 놓아 버린다.
    @State private var placeLocked = false
    @State private var advancingRound = false
    @State private var placeLockTask: Task<Void, Never>?
    /// 재생 중인 한 수. 시작 시각을 함께 들어 화면이 흐른 시간만으로 어느 프레임 사이인지 셈한다.
    struct Replay: Sendable {
        let sim: Alkkagi.Simulation
        let seat: Int
        let start: Date
    }
    /// 지금 흐르는 재생. nil이면 시계가 멎고 판은 상태의 배치를 그린다.
    @State private var replay: Replay?
    /// 재생 중인 프레임의 배치. nil이면 상태의 배치를 그린다.
    @State private var playing: [[Alkkagi.Point?]]?
    /// 재생 중인 수를 둔 좌석. 수는 먼저 판에 들어가므로 머리글은 상태가 아니라 이 좌석을 따라간다.
    @State private var replayingSeat: Int?
    @State private var isPlaying = false
    @State private var turnBanner: String?
    @State private var toast: String?
    /// 상대가 끌고 있는 돌과 그 손끝을 잇는 트랙. 받은 값 사이를 100ms씩 이어 그린다.
    struct RemoteTrack {
        let stone: Int
        var track: AlkkagiLiveTrack
    }
    @State private var remoteTrack: RemoteTrack?
    /// 받은 순간 상태를 한 번만 풀어 둔다. 판은 재생·보간 중 프레임마다 그려지므로 그때마다 JSON을 읽지 않는다.
    @State private var remoteState: AlkkagiLive?
    /// 채널이 3초 넘게 끊겨 있을 때만 띠를 보인다. 짧은 재접속은 조용히 지나간다.
    @State private var showDisconnected = false
    @State private var disconnectTask: Task<Void, Never>?

    private var seatNames: [String] { match.participants.map(\.displayName) }
    /// 화면이 그리는 배치. 재생 중이면 프레임, 배치 중이면 아직 확정하지 않은 내 초안을 얹은 상태,
    /// 아니면 상태의 것이다. 머리글과 명패의 숫자도 모두 여기서 센다.
    private var displayedStones: [[Alkkagi.Point?]] {
        if let playing { return playing }
        var stones = match.state.stones
        // 초안은 내가 놓을 차례에만 얹는다 — 상대가 놓는 동안 내 자리는 비어 있고 명패도 0을 든다.
        if !spectating, placingSeat == mySeat { stones[mySeat] = myDraft.map { Optional($0) } }
        // 상대가 놓는 중이면 상대가 지금 보고 있는 초안을 그 자리에 얹는다.
        else if let placingSeat, let draft = remoteLive?.draft() { stones[placingSeat] = draft.points.map { Optional($0) } }
        return stones
    }
    /// 그 시각에 그릴 배치. 재생 중이면 흐른 시간으로 프레임 사이를 이어 내고, 아니면 늘 그리던 것이다.
    private func renderedStones(at date: Date) -> [[Alkkagi.Point?]] {
        guard let replay else { return displayedStones }
        let elapsed = date.timeIntervalSince(replay.start) * Double(Alkkagi.stepsPerSecond)
        return Self.interpolated(replay.sim, elapsedSteps: elapsed)
    }
    /// 지금 놓아야 하는 좌석. 배치가 끝났으면 nil이다.
    private var placingSeat: Int? { match.state.phase == .setup ? match.currentSeat : nil }
    /// 내가 놓을 차례인가.
    private var isMyPlacement: Bool { !spectating && placingSeat == mySeat && match.isLocalTurn }
    /// 그릴 내 배치. 초안이 내 것이 아니면(아직 없거나 앞 좌석의 것이면) 기본 배치가 보인다.
    private var myDraft: [Alkkagi.Point] {
        guard let draft, draft.seat == mySeat else { return Alkkagi.defaultPlacement(seat: mySeat) }
        return draft.points
    }
    /// 배치 중에 끌고 있는 내 돌. 놓기 전까지는 초안이 아니라 손끝에 그린다.
    private var draggingDraft: (seat: Int, stone: Int, at: Alkkagi.Point)? {
        guard match.state.phase == .setup, isMyPlacement, let grabbed, let finger else { return nil }
        return (mySeat, grabbed, finger)
    }
    /// 상대가 지금 하는 것. 온라인에서 상대 차례이고 재생 중이 아닐 때만 있다.
    private var remoteLive: AlkkagiLive? {
        guard match.mode.isOnline, !match.isLocalTurn, !isPlaying else { return nil }
        return remoteState
    }
    /// 그 시각의 상대 손끝. 같은 돌의 트랙이 있으면 이어 그린 자리, 없으면 받은 자리다.
    private func remotePoint(stone: Int, received: Alkkagi.Point, at date: Date) -> Alkkagi.Point {
        guard let remoteTrack, remoteTrack.stone == stone else { return received }
        return remoteTrack.track.point(at: date)
    }
    /// 상대의 당김. 보내는 쪽 화면과 같은 당김선·조준선·하이라이트를 그린다.
    private func remoteAim(at date: Date) -> (stone: Int, from: Alkkagi.Point, to: Alkkagi.Point)? {
        guard let aim = remoteLive?.aim(in: match.state) else { return nil }
        return (aim.stone, aim.from, remotePoint(stone: aim.stone, received: aim.to, at: date))
    }
    /// 상대가 배치 중에 끌고 있는 돌.
    private func remoteDragging(at date: Date) -> (seat: Int, stone: Int, at: Alkkagi.Point)? {
        guard let placingSeat, placingSeat != mySeat, let dragging = remoteLive?.draft()?.dragging else { return nil }
        return (placingSeat, dragging.stone, remotePoint(stone: dragging.stone, received: dragging.at, at: date))
    }
    private func boardPull(at date: Date) -> (from: Alkkagi.Point, to: Alkkagi.Point, clamped: Bool)? {
        if let drawnPull { return drawnPull }
        guard let aim = remoteAim(at: date) else { return nil }
        let to = AlkkagiGeometry.clampPull(from: aim.from, to: aim.to)
        return (aim.from, to, to != aim.to)
    }
    private func boardPreview(at date: Date) -> [Alkkagi.Point] {
        guard pull == nil, let aim = remoteAim(at: date) else { return previewPath }
        guard let flick = AlkkagiGeometry.flick(stone: aim.stone, from: aim.from, to: aim.to) else { return [] }
        return AlkkagiGeometry.preview(state: match.state, flick: flick)
    }

    /// 화면이 보이는 차례. 수는 재생을 기다리지 않고 먼저 들어가므로, 재생 중에는 튕긴 좌석을 그대로 든다.
    private var displayedSeat: Int? { playing != nil ? replayingSeat : match.currentSeat }
    private func displayedRemaining(seat: Int) -> Int { displayedStones[seat].compactMap { $0 }.count }
    /// 판이 끝나면 차례가 없어 좌석을 잃는다. 로컬은 보이는 좌석을, 끝난 뒤에는 이긴 좌석을 시점으로 삼아 "내 돌"이 뒤바뀌지 않게 한다.
    private var mySeat: Int {
        if match.mode.facesOpponent { return match.localSeat ?? 0 }
        if let seat = displayedSeat { return seat }
        if case .win(let seat)? = match.outcome { return seat }
        return 0
    }
    /// 온라인의 좌석 1은 내 돌이 아래에 오게 판을 돌린다.
    private var baseQuarterTurns: Int {
        AlkkagiGeometry.baseQuarterTurns(isOnline: match.mode.isOnline, localSeat: match.localSeat)
    }
    private var quarterTurns: Int { ((baseQuarterTurns - snappedTurns) % 4 + 4) % 4 }
    /// 띠와 토스트가 뜨는 높이. 머리글 한 줄(8 + 22)과 명패(28), 그 사이 간격 둘(10)을 더한 값이라 명패 바로 아래다.
    private let topStripInset: CGFloat = 78

    /// 잡은 돌에서 손가락까지가 당김이다. 놓으면 반대 방향으로 날아간다.
    private var pull: (from: Alkkagi.Point, to: Alkkagi.Point)? {
        guard match.state.phase == .play, let grabbed, let finger,
              let seat = match.currentSeat, let from = match.state.stones[seat][grabbed] else { return nil }
        return (from, finger)
    }
    /// 화면에 그리는 당김. 최대를 넘긴 만큼은 잘라 내 힘이 1000에 묶인 뒤로는 선도 자라지 않는다.
    private var drawnPull: (from: Alkkagi.Point, to: Alkkagi.Point, clamped: Bool)? {
        guard let pull else { return nil }
        let to = AlkkagiGeometry.clampPull(from: pull.from, to: pull.to)
        return (pull.from, to, to != pull.to)
    }
    /// 당기는 동안에만 출발 방향·세기를 짧게 보인다. 충돌 뒤 경로나 정지점은 드러내지 않는다.
    private var previewPath: [Alkkagi.Point] {
        guard let pull, let grabbed,
              let flick = AlkkagiGeometry.flick(stone: grabbed, from: pull.from, to: pull.to) else { return [] }
        return AlkkagiGeometry.preview(state: match.state, flick: flick)
    }

    // 이모지 키보드가 열려도 판이 줄어들지 않는다 — 판 크기는 던지는 힘(컵퐁)과 터치 좌표가 기대는 값이다.
    var body: some View {
        layout.ignoresSafeArea(.keyboard)
            // 반응의 물결은 판만이 아니라 화면 전체를 덮는다.
            .overlay { if !spectating, let reactions = match.reactions { ReactionOverlay(board: reactions) } }
            .clockScreenPresence(match.setOnScreen)
            .openingLayer(spectating ? nil : match.opening, seatNames: seatNames)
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
                GeometryReader { proxy in
                    ZStack {
                        // 재생 시계 밖의 받침에 그림자를 둔다. 사용자 회전 뒤에도 그림자는 화면 아래로 드리운다.
                        AlkkagiBoardShape(map: match.state.map)
                            .fill(Color(red: 0.33, green: 0.20, blue: 0.10))
                            .rotationEffect(.degrees(rotationDegrees))
                            .shadow(color: .black.opacity(0.45), radius: 8, y: 5)
                            .accessibilityHidden(true)
                        // 시계는 재생 중에만 돈다 — 그동안은 화면 주사율마다 불려 프레임 사이를 이어 그리고,
                        // 멎으면 여느 뷰처럼 상태가 바뀔 때만 다시 그린다.
                        // 상대가 끄는 손끝을 잇는 동안에도 돈다.
                        TimelineView(.animation(paused: replay == nil && remoteTrack == nil)) { context in
                            AlkkagiBoardView(stones: renderedStones(at: context.date), flipped: baseQuarterTurns == 2,
                                             pull: boardPull(at: context.date),
                                             preview: boardPreview(at: context.date), highlight: grabbed ?? remoteAim(at: context.date)?.stone,
                                             highlightSeat: displayedSeat ?? 0,
                                             homeShade: placingSeat.map { Alkkagi.homeRange(seat: $0) },
                                             dragging: draggingDraft ?? remoteDragging(at: context.date),
                                             map: match.state.map)
                                // 기본 방향은 좌표로 뒤집고 사용자 회전만 그림에 적용한다. 입력면은 고정한다.
                                .rotationEffect(.degrees(rotationDegrees))
                                .accessibilityValue("회전 \(quarterTurns * 90)°")
                                .overlay {
                                    AlkkagiBoardInput(
                                        enabled: !spectating && !isSnapping && scenePhase == .active,
                                        generation: inputGeneration,
                                        onChanged: { dragChanged($0, size: proxy.size) },
                                        onEnded: { dragEnded($0, size: proxy.size) },
                                        onCancelled: cancelDrag,
                                        onRotationChanged: rotateBoard,
                                        onRotationEnded: snapRotation
                                    )
                                    .accessibilityHidden(true)
                                }
                        }
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .padding(.horizontal, 4)
                actionBar
                Spacer(minLength: 0)
            }
            .overlay(alignment: .top) {
                if showDisconnected {
                    Label("연결 끊김 — 재연결 중", systemImage: "wifi.slash").font(.caption.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6).background(theme.ink.opacity(0.85), in: Capsule())
                        .foregroundStyle(theme.paper).padding(.top, topStripInset).accessibilityIdentifier("online.connection")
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
                if match.serverEnd == nil, let toast { ScoreToast(text: toast).padding(.top, topStripInset).transition(.move(edge: .top).combined(with: .opacity)) }
            }
        }
        // 훅이 match를 강하게 담으면 match → onRemoteMove → match 고리가 되어, 판을 떠나도 세션이 살아남는다.
        .onAppear { match.presentsLocalMoves = true }
        .task { [weak match, replay = $replay, playing = $playing, isPlaying = $isPlaying, replayingSeat = $replayingSeat] in
            guard let match else { return }
            match.onRemoteMove = { [weak match] move, _ in
                guard let match else { return }
                if case .nextRound = move {
                    replay.wrappedValue = nil
                    playing.wrappedValue = nil
                    isPlaying.wrappedValue = false
                    replayingSeat.wrappedValue = nil
                    return
                }
                // 배치는 재생할 움직임이 없다.
                guard case .flick(let flick) = move else { return }
                // 훅은 수가 로그에 붙기 전에 불리므로 여기의 state는 수 전 배치다 — apply와 같은 재생이 나오고 좌석도 튕긴 쪽이다.
                let seat = match.currentSeat ?? 0
                let sim = Alkkagi.simulate(match.state, flick)
                await Self.replay(sim, seat: seat, from: .now, replay: replay, playing: playing,
                                  isPlaying: isPlaying, replayingSeat: replayingSeat)
            }
        }
        .onDisappear {
            match.onRemoteMove = nil
            match.publishLive(AlkkagiLive?.none)
            remoteTrack = nil
            remoteState = nil
            replay = nil
            placeLockTask?.cancel()
            disconnectTask?.cancel()
        }
        .onChange(of: match.log.moves.count, initial: true) { _, _ in
            // 재생 중에 뜨면 배너가 날아가는 돌을 덮는다. 내 튕김은 재생이 끝난 뒤 Task가 다시 부르고,
            // 상대 수는 훅의 재생이 끝난 다음에 로그가 붙어 여기서 그대로 불린다.
            guard !isPlaying else { return }
            announceTurn()
        }
        // 내 배치 차례가 열리면 기본 배치를 한 번 보인다. 상대 수의 재생이 끝나 차례가 실제로 열린 뒤라야 보내진다.
        .onChange(of: match.log.opening) { _, _ in announceTurn() }
        .onChange(of: isMyPlacement, initial: true) { _, mine in
            if mine { match.publishLive(AlkkagiLive.setup(draft: myDraft, dragging: nil)) }
        }
        .onChange(of: match.remoteLive, initial: true) { _, _ in followRemote() }
        .onChange(of: placingSeat, initial: true) { old, seat in
            // 내가 놓을 차례가 되면 기본 배치에서 시작한다 — 로컬 2인은 좌석이 넘어갈 때마다 다시 채운다.
            if let seat, seat == mySeat { draft = (seat, Alkkagi.defaultPlacement(seat: seat)) }
            if old != seat { invalidateBoardInput() }
            // 한 기기에서 좌석이 바뀐 순간에는 배너가 뜨는 동안 단추를 잠근다. 온라인은 손이 하나라 잠글 것이 없다.
            guard old != seat, seat != nil, !match.mode.facesOpponent else { return }
            placeLockTask?.cancel()
            placeLocked = true
            placeLockTask = Task {
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                placeLocked = false
            }
        }
        .onChange(of: match.state.phase) { _, _ in invalidateBoardInput() }
        .onChange(of: match.lastRemoteMove?.id) { _, _ in
            guard let remote = match.lastRemoteMove, let sim = match.state.lastSimulation else { return }
            // 튕긴 사람이 제 돌을 떨어뜨린 것은 세지 않는다 — 몇 개를 앗겼는지만 알린다.
            let dropped = sim.events.filter { if case .dropped(let ref) = $0.kind { ref.seat != remote.seat } else { false } }.count
            showToast(dropped == 0 ? "\(seatNames[remote.seat]): 빗나감" : "\(seatNames[remote.seat]): 돌 \(dropped)개 떨어뜨림")
        }
        .onChange(of: match.isConnected, initial: true) { _, connected in
            disconnectTask?.cancel()
            if connected { withAnimation { showDisconnected = false } }
            else { disconnectTask = Task { try? await Task.sleep(for: .seconds(3)); guard !Task.isCancelled else { return }; withAnimation { showDisconnected = true } } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await match.resync() } }
            // 끌던 손이 앱을 떠난 뒤에도 상대 화면에 멈춰 남지 않게 거둔다.
            else {
                cancelDrag()
                snapRotation()
                match.publishLive(AlkkagiLive?.none)
            }
        }
    }

    /// 상대의 새 순간 상태를 받으면 끄는 돌의 트랙을 잇는다. 다른 돌로 바뀌면 그 자리에서 새로 시작한다.
    private func followRemote() {
        let now = Date.now
        remoteState = match.remoteLive(as: AlkkagiLive.self)
        let target: (stone: Int, point: Alkkagi.Point)?
        // 검증을 통과한 값만 잇는다. 터무니없는 좌표를 트랙에 넣으면 보간의 뺄셈이 Int를 넘친다.
        switch remoteState {
        case .pull?: target = remoteState?.aim(in: match.state).map { ($0.stone, $0.to) }
        case .setup?: target = remoteState?.draft()?.dragging.map { ($0.stone, $0.at) }
        case nil: target = nil
        }
        guard let target else { remoteTrack = nil; return }
        if var current = remoteTrack, current.stone == target.stone {
            current.track.update(target.point, at: now)
            remoteTrack = current
        } else {
            remoteTrack = RemoteTrack(stone: target.stone, track: AlkkagiLiveTrack(target.point, at: now))
        }
    }

    /// 머리글은 한 줄이다 — 판이 화면 폭과 높이를 최대한 쓰게 남은 자리를 줄인다.
    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Button(action: requestReturn) { Image(systemName: "chevron.left").foregroundStyle(theme.ivory) }
                    .accessibilityIdentifier(spectating ? "tournament.match.leave" : "header.menu").accessibilityLabel(returnLabel)
                Text("알까기").font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ivory)
                Spacer(minLength: 4)
                if !typeSize.isAccessibilitySize {
                    Text(statusText)
                        .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(theme.brass).accessibilityIdentifier("header.status")
                    headerTurn
                }
                if !spectating, let reactions = match.reactions {
                    ReactionButton(canSend: reactions.canSend) { match.sendReaction($0) }
                }
            }
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            if typeSize.isAccessibilitySize {
                HStack(spacing: 8) {
                    Text(statusText)
                        .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(theme.brass).accessibilityIdentifier("header.status")
                    Spacer(minLength: 4)
                    headerTurn
                }
                .fixedSize(horizontal: false, vertical: true)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            MatchStakeChip(game: .alkkagi, stake: tournament == nil ? match.stake : nil)
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    private var headerTurn: some View {
        Text(turnText)
            .font(.caption.weight(.medium)).foregroundStyle(theme.ivory).minimumScaleFactor(0.8).accessibilityIdentifier("header.turn")
    }

    private var statusText: String {
        "\(match.state.roundNumber)R · \(match.state.map.title)"
    }

    private var turnText: String {
        if match.opening != nil { return "가위바위보" }
        if match.state.phase == .roundOver, !isPlaying { return match.outcome == nil ? "라운드 끝" : "경기 끝" }
        guard let seat = displayedSeat else { return "끝" }
        return match.state.phase == .setup ? "\(seatNames[seat]) 배치" : "\(seatNames[seat]) 차례"
    }

    /// 명패 둘은 한 줄 높이 28pt이다. 현재 차례는 게임 강조색이며 원격 상대는 접속 점을 표시한다. 숫자는 그 좌석에 남은 돌이다.
    private var seats: some View {
        HStack(spacing: 8) {
            ForEach(0..<2, id: \.self) { seat in
                let current = displayedSeat == seat
                let highlighted = current || match.opening?.winningSeat == seat
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    HStack(spacing: 6) {
                    if case .remote = match.participants[seat] {
                        Circle().fill((match.clock?.present[seat] ?? match.opponentPresent) ? Color.green : theme.inkSecondary.opacity(0.5)).frame(width: 7, height: 7)
                            .overlay(Circle().strokeBorder(current ? theme.brassInk : .clear, lineWidth: 1.5))
                            .accessibilityIdentifier("players.presence.\(seat)")
                            .awayBadge(match.awayCountdown(for: seat), seat: seat)
                    }
                    SeatAvatar(participant: match.participants[seat], online: match.mode.isOnline)
                    SeatNameMoney(name: seatNames[seat], money: match.seatMoney[seat], seat: seat).font(.caption.weight(.semibold)).lineLimit(1)
                    }
                    HStack(spacing: 3) {
                    Text("\(match.state.roundWins[seat])승").font(.caption.weight(.heavy)).monospacedDigit()
                        .accessibilityIdentifier("alkkagi.score.\(seat)")
                    Text("· 돌 \(displayedRemaining(seat: seat))").font(.caption2.weight(.heavy)).monospacedDigit()
                    }
                }
                // 오목·컵퐁 명패와 같은 위아래 여백이라 차례 고리가 아바타와 겹치지 않는다.
                .padding(.vertical, 8)
                .lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(highlighted ? theme.brassInk : theme.ink)
                .frame(maxWidth: .infinity, minHeight: 28)
                .paperCard(padding: 0, cornerRadius: 18,
                           fill: highlighted ? theme.brass : theme.leather,
                           bottom: highlighted ? theme.brassDeep : theme.cardBottom)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("players.seat.\(seat)")
                .safetyMenu(match.participants[seat], online: match.mode.isOnline)
                .accessibilityLabel("\(seatNames[seat]), \(match.state.roundWins[seat])승, 돌 \(displayedRemaining(seat: seat))개\(current ? ", 현재 차례" : "")\(SeatMoneyText.reading(match.seatMoney[seat]))")
                .clockRing(match.turnCountdown(for: seat), seat: seat, ink: highlighted ? theme.brassInk : theme.ink)
                .reactionBadge(match.reactions?.badge(for: seat)?.emoji, seat: seat)
                .openingBubble(match.opening, seat: seat)
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder private var actionBar: some View {
        // 결과 카드는 재생이 끝난 뒤에 올린다 — 마지막 돌이 아직 굴러가는데 승패부터 뜨면 김이 샌다.
        if let outcome = match.outcome, playing == nil || match.serverEnd != nil {
            VStack(spacing: 10) {
                Text("\(resultText(outcome)) · \(match.state.roundWins[0]):\(match.state.roundWins[1])")
                    .font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("alkkagi.result")
                ServerEndReason(end: match.serverEnd, localSeat: match.localSeat)
                MoneyResultView(mode: match.mode)
                Button(action: onReturn) { Label(returnLabel, systemImage: "chevron.left").frame(maxWidth: .infinity).brassButton(prominent: true) }
                    .buttonStyle(.plain).accessibilityIdentifier("alkkagi.back")
            }
            .paperCard(ConcentricCards.button(inset: 14)).padding(.horizontal, 16)
        } else if spectating {
            EmptyView()
        } else if let result = match.state.roundOutcome, playing == nil {
            VStack(spacing: 8) {
                Text(result == .draw ? "무승부 · 같은 맵에서 다시 시작" : "\(match.state.roundNumber)라운드 \(resultText(result))")
                    .font(.headline).foregroundStyle(theme.ink).accessibilityIdentifier("alkkagi.roundResult")
                Text("3판 2선승 · 먼저 2승을 얻으면 승리")
                    .font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                Button(action: advanceRound) {
                    Text(match.isLocalTurn ? (result == .draw ? "라운드 다시 시작" : "다음 라운드") : "상대가 다음 라운드를 준비하는 중")
                        .frame(maxWidth: .infinity).brassButton(prominent: true)
                }
                .buttonStyle(.plain).disabled(!match.isLocalTurn || advancingRound)
                .accessibilityIdentifier("alkkagi.nextRound")
            }
            .paperCard(ConcentricCards.button(inset: 12)).padding(.horizontal, 12)
        } else if let placingSeat {
            VStack(spacing: 8) {
                Text(match.state.map.guide).font(.caption2.weight(.medium)).foregroundStyle(theme.brass)
                Text(isMyPlacement ? "내 돌을 진영 안에 놓으세요 · 먼저 2승하면 승리" : "\(seatNames[placingSeat])이(가) 돌을 놓는 중")
                    .font(.caption.weight(.medium)).foregroundStyle(theme.ivory)
                Button(action: placeDraft) { Text("배치 완료").frame(maxWidth: .infinity).brassButton(prominent: true) }
                    .buttonStyle(.plain).disabled(!canPlace).accessibilityIdentifier("alkkagi.placeDone")
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
        } else {
            Text(match.isComputerThinking ? "컴퓨터가 생각 중"
                 : displayedSeat == mySeat ? "내 돌을 당겨 놓는다" : "\(seatNames[displayedSeat ?? 0])의 차례를 기다린다")
                .font(.caption.weight(.medium)).foregroundStyle(theme.ivory).padding(.bottom, 8)
                .accessibilityIdentifier(match.isComputerThinking ? "computer.thinking" : "alkkagi.hint")
        }
    }

    /// 내 차례이고 잠기지 않았고 초안이 규칙에 맞을 때만 확정할 수 있다.
    private var canPlace: Bool {
        isMyPlacement && !placeLocked && Alkkagi.placementIsValid(myDraft, seat: mySeat, map: match.state.map)
    }

    private func advanceRound() {
        guard !spectating, match.isLocalTurn, !isPlaying, !advancingRound else { return }
        advancingRound = true
        invalidateBoardInput()
        draft = nil
        turnBanner = nil; toast = nil
        Task {
            if await match.play(.nextRound) == false { showToast("다음 라운드를 시작할 수 없어요") }
            match.didFinishPresenting()
            advancingRound = false
        }
    }

    private func placeDraft() {
        guard !spectating, canPlace else { return }
        let points = myDraft
        // 판 밖의 단추를 누른 순간 잡던 돌을 놓아, 상태 갱신보다 늦게 온 손끝도 발사로 쓰지 않는다.
        invalidateBoardInput()
        // 좌석이 넘어간 뒤에 눌린 늦은 탭은 규칙이 거절한다 — 화면은 그 사실만 알린다.
        Task {
            if await match.play(.setup(points)) == false { showToast("지금은 놓을 수 없다") }
            match.didFinishPresenting()
        }
    }

    /// 손끝이 하는 일은 단계가 가른다 — 배치에서는 초안의 돌을 옮기고, 튕길 때는 새총을 당긴다.
    private func dragChanged(_ value: AlkkagiBoardDrag, size: CGSize) {
        guard !spectating, rotationStart == nil, !isSnapping else { return }
        guard match.state.phase == .play else { return setupDragChanged(value, size: size) }
        guard !spectating, match.isLocalTurn, !isPlaying, let seat = match.currentSeat else { return }
        if grabbed == nil {
            grabbed = AlkkagiGeometry.stone(at: value.startLocation, stones: match.state.stones[seat], in: size, quarterTurns: quarterTurns)
        }
        guard let grabbed else { return }
        let point = AlkkagiGeometry.point(at: value.location, in: size, quarterTurns: quarterTurns)
        finger = point
        match.publishLive(AlkkagiLive.pull(stone: grabbed, to: point))
    }

    private func dragEnded(_ value: AlkkagiBoardDrag, size: CGSize) {
        guard !spectating, rotationStart == nil, !isSnapping else { return cancelDrag() }
        guard match.state.phase == .play else { return setupDragEnded(value, size: size) }
        match.publishLive(AlkkagiLive?.none)
        defer { grabbed = nil; finger = nil }
        guard !spectating, match.isLocalTurn, !isPlaying, let grabbed, let seat = match.currentSeat,
              let from = match.state.stones[seat][grabbed] else { return }
        // 점선이 그리던 그 점에서 힘을 얻는다 — 마지막으로 본 손가락과 놓은 자리가 어긋나도 본 대로 날아간다.
        let to = finger ?? AlkkagiGeometry.point(at: value.location, in: size, quarterTurns: quarterTurns)
        guard let flick = AlkkagiGeometry.flick(stone: grabbed, from: from, to: to) else { return }
        let sim = Alkkagi.simulate(match.state, flick)
        // 잠금은 Task를 만들기 전에 건다. 그 사이에 두 번째 당김이 들어오면 돌이 두 번 날아간다.
        isPlaying = true
        replayingSeat = seat
        // 수는 재생을 기다리지 않고 먼저 판에 넣는다 — 상대가 내 애니메이션(길어야 1.5초)을 기다릴 일이 아니다.
        // 첫 프레임을 미리 그려 두었으니 play가 상태를 바꾸어도 튕기기 전 배치가 비치지 않는다.
        playing = sim.frames.first?.stones
        // 시계는 여기서 시작한다 — 소리를 내는 Task와 그림이 같은 시각을 셈해 둘이 어긋나지 않는다.
        let start = Date.now
        replay = Replay(sim: sim, seat: seat, start: start)
        Task {
            async let animation: Void = Self.replay(sim, seat: seat, from: start, replay: $replay,
                                                    playing: $playing, isPlaying: $isPlaying,
                                                    replayingSeat: $replayingSeat)
            let played = await match.play(.flick(flick))
            if !played { showToast("지금은 튕길 수 없다") }
            await animation
            // 돌이 멎은 뒤에 다음 차례를 알린다 — 로그가 붙던 때는 재생 중이라 배너를 미뤘다.
            announceTurn()
            // 컴퓨터는 내 돌이 멎은 뒤에 생각한다.
            match.didFinishPresenting()
        }
    }

    /// 둘째 손가락부터는 돌을 놓고, 온라인에도 확정하지 않은 조준을 거둔다.
    private func cancelDrag() {
        grabbed = nil
        finger = nil
        if isMyPlacement { match.publishLive(AlkkagiLive.setup(draft: myDraft, dragging: nil)) }
        else { match.publishLive(AlkkagiLive?.none) }
    }

    private func invalidateBoardInput() {
        cancelDrag()
        snapRotation()
        inputGeneration += 1
    }

    private func rotateBoard(_ degrees: Double) {
        guard !spectating, !isSnapping else { return }
        if rotationStart == nil { rotationStart = rotationDegrees }
        rotationDegrees = (rotationStart ?? rotationDegrees) + degrees
    }

    /// 화면의 연속 각도를 가까운 사분 방향에 맞춘 뒤에만 새 당김을 받는다.
    private func snapRotation() {
        guard rotationStart != nil else { return }
        rotationStart = nil
        let turns = Int((rotationDegrees / 90).rounded())
        isSnapping = true
        Haptics.shared.play(.selection)
        withAnimation(.easeOut(duration: 0.18), completionCriteria: .logicallyComplete) {
            rotationDegrees = Double(turns * 90)
        } completion: {
            snappedTurns = turns
            isSnapping = false
        }
    }

    /// 배치 중의 끌기. 내 초안의 돌을 잡아 손끝을 따라다니게 한다.
    private func setupDragChanged(_ value: AlkkagiBoardDrag, size: CGSize) {
        guard isMyPlacement else { return }
        if grabbed == nil {
            grabbed = AlkkagiGeometry.stone(at: value.startLocation, stones: myDraft.map { Optional($0) },
                                            in: size, quarterTurns: quarterTurns)
        }
        guard let grabbed else { return }
        let point = AlkkagiGeometry.point(at: value.location, in: size, quarterTurns: quarterTurns)
        finger = point
        match.publishLive(AlkkagiLive.setup(draft: myDraft, dragging: .init(stone: grabbed, at: point)))
    }

    /// 놓는 순간 가장 가까운 교차점에 붙인다. 진영을 벗어나거나 다른 돌에 닿는 자리면 그 돌만 있던 자리로 되돌아간다.
    private func setupDragEnded(_ value: AlkkagiBoardDrag, size: CGSize) {
        // 놓은 결과(받아들여졌든 되돌아갔든)를 마지막으로 보인다. defer라 초안을 바꾼 뒤에 보낸다.
        defer {
            grabbed = nil; finger = nil
            if isMyPlacement { match.publishLive(AlkkagiLive.setup(draft: myDraft, dragging: nil)) }
        }
        guard isMyPlacement, let grabbed else { return }
        let to = AlkkagiGeometry.snap(finger ?? AlkkagiGeometry.point(at: value.location, in: size, quarterTurns: quarterTurns))
        var next = myDraft
        next[grabbed] = to
        guard Alkkagi.placementIsValid(next, seat: mySeat, map: match.state.map) else { return }
        draft = (mySeat, next)
    }

    private func resultText(_ outcome: Outcome) -> String {
        if let end = match.serverEnd { return end.title(localSeat: match.localSeat) }
        guard case .win(let seat) = outcome else { return "무승부" }
        if match.mode.facesOpponent { return match.localSeat == seat ? "승리!" : "패배" }
        return "\(seatNames[seat]) 승리"
    }

    /// 재생을 열고, 프레임이 놓인 시각마다 그 사이에 난 충돌·낙하의 소리와 햅틱을 낸 다음, 마지막 프레임 시각에 거둔다.
    /// 그림은 시계가 화면 주사율로 그리므로 여기서는 프레임을 쓰지 않는다. 내 튕김과 상대 재생이 같은 길을 쓴다.
    ///
    /// 화면 상태 바인딩만 받는 정적 함수다. 훅이 뷰 값을 담으면 그 안의 `match`까지 함께 잡힌다.
    @MainActor
    private static func replay(_ sim: Alkkagi.Simulation, seat: Int, from start: Date, replay: Binding<Replay?>,
                               playing: Binding<[[Alkkagi.Point?]]?>, isPlaying: Binding<Bool>,
                               replayingSeat: Binding<Int?>) async {
        replay.wrappedValue = Replay(sim: sim, seat: seat, start: start)
        // 머리글과 명패는 여전히 첫 프레임의 배치를 센다 — 수가 먼저 들어가도 튕기기 전 숫자가 보인다.
        playing.wrappedValue = sim.frames.first?.stones
        isPlaying.wrappedValue = true
        replayingSeat.wrappedValue = seat
        var eventIndex = 0
        for i in sim.frames.indices {
            // 프레임이 놓인 스텝의 벽시계 시각까지 기다린다. 마지막 프레임만 frameEvery의 배수가 아닐 수 있다.
            let step = i == sim.frames.count - 1 ? sim.steps : i * Alkkagi.frameEvery
            let due = start.addingTimeInterval(Double(step) / Double(Alkkagi.stepsPerSecond)).timeIntervalSinceNow
            // 화면을 떠나 재생이 끊기면 남은 사건과 소리를 버린다. 배치는 아래에서 상태의 것으로 되돌린다.
            do {
                if due > 0 { try await Task.sleep(for: .seconds(due)) } else { try Task.checkCancellation() }
            } catch { break }
            // 다음 라운드나 새 재생이 시작됐으면 이전 Task가 돌·소리를 되살리지 않는다.
            guard replay.wrappedValue?.start == start else { return }
            // 머리글과 명패의 돌 수는 프레임마다 갱신해 떨어지는 순간에 줄어든다. 판은 시계가 그리므로 영향이 없다.
            playing.wrappedValue = sim.frames[i].stones
            for event in eventsToPlay(in: sim, frame: i, from: &eventIndex) {
                switch event.kind {
                case .collision, .bumper: SoundPlayer.shared.play(SoundSynth.clack(), key: "clack"); Haptics.shared.play(.impactMedium)
                case .dropped: SoundPlayer.shared.play(SoundSynth.drop(), key: "drop"); Haptics.shared.play(.impactHeavy)
                }
            }
        }
        // 다른 재생이 그 사이 시작됐으면 그쪽 상태를 지우지 않는다.
        guard replay.wrappedValue?.start == start else { return }
        replay.wrappedValue = nil
        playing.wrappedValue = nil
        isPlaying.wrappedValue = false
        replayingSeat.wrappedValue = nil
    }

    /// 흐른 스텝에 그릴 배치. 프레임 사이를 곧게 이어 30fps보다 촘촘한 화면에서도 그림이 끊기지 않는다.
    /// 마지막 칸만 스텝이 frameEvery의 배수가 아닐 수 있어 실제 길이로 나누고, 흐름이 다하면 끝 배치에 딱 앉는다.
    /// 다음 프레임에서 사라진 돌은 그 칸이 끝날 때까지 있던 자리에 둔다 — 떨어지는 돌이 사라지기 전에 미끄러지지 않는다.
    /// 순수 함수라 테스트한다.
    static func interpolated(_ sim: Alkkagi.Simulation, elapsedSteps: Double) -> [[Alkkagi.Point?]] {
        guard let first = sim.frames.first else { return sim.final }
        let steps = Double(sim.steps)
        let elapsed = min(max(elapsedSteps, 0), steps)
        guard sim.frames.count > 1, elapsed < steps else { return elapsed <= 0 ? first.stones : sim.final }
        let i = min(Int(elapsed) / Alkkagi.frameEvery, sim.frames.count - 2)
        let begin = Double(i * Alkkagi.frameEvery)
        let end = i == sim.frames.count - 2 ? steps : begin + Double(Alkkagi.frameEvery)
        let t = end > begin ? min(max((elapsed - begin) / (end - begin), 0), 1) : 0
        let next = sim.frames[i + 1].stones
        return sim.frames[i].stones.enumerated().map { seat, row in
            row.enumerated().map { stone, point -> Alkkagi.Point? in
                guard let point else { return nil }
                guard let to = next[seat][stone] else { return point }
                return Alkkagi.Point(x: point.x + Int((Double(to.x - point.x) * t).rounded()),
                                     y: point.y + Int((Double(to.y - point.y) * t).rounded()))
            }
        }
    }

    /// i번째 프레임에서 낼 사건들. 사건은 스텝으로 프레임에 짝지으며, 마지막 프레임은 스텝이
    /// frameEvery의 배수가 아닐 수 있어 남은 사건을 모두 가져간다. 순수 함수라 테스트한다.
    static func eventsToPlay(in sim: Alkkagi.Simulation, frame i: Int, from eventIndex: inout Int) -> [Alkkagi.Event] {
        let stepEnd = i == sim.frames.count - 1 ? sim.steps : i * Alkkagi.frameEvery
        var due: [Alkkagi.Event] = []
        while eventIndex < sim.events.count, sim.events[eventIndex].step <= stepEnd {
            due.append(sim.events[eventIndex])
            eventIndex += 1
        }
        return due
    }

    /// 지금 차례를 배너로 알린다. 판이 끝났으면 알릴 차례가 없다.
    private func announceTurn() {
        guard !spectating else { return }
        guard match.outcome == nil, match.state.phase != .roundOver,
              let seat = match.currentSeat else { return }
        // 배치는 누가 놓을 차례인지가 전부라 온라인에서도 이름을 부른다.
        guard match.state.phase == .play else { return showBanner("\(seatNames[seat]) 배치") }
        // 로컬 2인은 두 좌석 다 내 것이라 "내 차례"가 아무것도 알려주지 않는다. 이름을 부른다.
        showBanner(match.mode.facesOpponent && match.isLocalTurn ? "내 차례" : "\(seatNames[seat]) 차례")
    }

    private func showBanner(_ text: String) {
        withAnimation(.spring(duration: 0.3)) { turnBanner = text }
        Task { try? await Task.sleep(for: .seconds(1.2)); withAnimation(.easeOut(duration: 0.3)) { if turnBanner == text { turnBanner = nil } } }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        Task { try? await Task.sleep(for: .seconds(2)); withAnimation { if toast == text { toast = nil } } }
    }
}

/// 두 손가락·비활성화·단계 변경으로 취소한 접촉은 전부 끝나야 다시 돌을 잡을 수 있다.
struct AlkkagiTouchSession {
    private(set) var allowsDrag = false
    private(set) var allowsRotation = false
    private var hasTouches = false
    private var generation: Int?

    mutating func begin(touches: Int, enabled: Bool) {
        if !hasTouches {
            allowsDrag = enabled
            allowsRotation = enabled
        }
        hasTouches = touches > 0
        if touches > 1 { suppressDrag() }
    }

    mutating func suppressDrag() { allowsDrag = false }

    /// 단계가 달라진 뒤 남은 손가락은 모두 떼기 전까지 새 조준이나 회전으로 이어지지 않는다.
    mutating func update(enabled: Bool, generation: Int) {
        if let previous = self.generation, previous != generation { updateEnabled(false) }
        self.generation = generation
        updateEnabled(enabled)
    }

    mutating func updateEnabled(_ enabled: Bool) {
        guard !enabled else { return }
        allowsDrag = false
        allowsRotation = false
    }

    mutating func end(remaining: Int) {
        guard remaining == 0 else { return }
        hasTouches = false
        allowsDrag = false
        allowsRotation = false
    }
}

/// 고정된 입력면의 좌표다. 그리는 판만 돌려 손끝을 두 번 역회전하지 않는다.
private struct AlkkagiBoardDrag {
    let startLocation: CGPoint
    let location: CGPoint
}

/// 한 손가락은 돌을 당기고 둘은 판을 돌린다. 둘째 접촉부터 모든 손가락을 뗄 때까지 발사를 막는다.
private struct AlkkagiBoardInput: UIViewRepresentable {
    var enabled: Bool
    var generation: Int
    var onChanged: (AlkkagiBoardDrag) -> Void
    var onEnded: (AlkkagiBoardDrag) -> Void
    var onCancelled: () -> Void
    var onRotationChanged: (Double) -> Void
    var onRotationEnded: () -> Void

    func makeUIView(context: Context) -> InputView { InputView(input: self) }
    func updateUIView(_ view: InputView, context: Context) {
        view.input = self
        view.update(enabled: enabled, generation: generation)
    }

    final class InputView: UIView {
        var input: AlkkagiBoardInput
        private var activeTouches: Set<UITouch> = []
        private var primary: UITouch?
        private var startLocation: CGPoint = .zero
        private var session = AlkkagiTouchSession()
        private var rotating = false

        init(input: AlkkagiBoardInput) {
            self.input = input
            super.init(frame: .zero)
            session.update(enabled: input.enabled, generation: input.generation)
            isMultipleTouchEnabled = true
            let rotation = UIRotationGestureRecognizer(target: self, action: #selector(rotated))
            rotation.cancelsTouchesInView = false
            rotation.delaysTouchesBegan = false
            rotation.delaysTouchesEnded = false
            addGestureRecognizer(rotation)
        }

        required init?(coder: NSCoder) { fatalError("코드에서만 만드는 판 입력면이다") }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            activeTouches.formUnion(touches)
            // 돌을 잡던 세션이면 상태를 잠그기 전에 조준 취소를 알린다.
            if activeTouches.count > 1 { cancelDrag() }
            session.begin(touches: activeTouches.count, enabled: input.enabled)
            if session.allowsDrag, let touch = touches.first {
                primary = touch
                startLocation = touch.location(in: self)
                input.onChanged(.init(startLocation: startLocation, location: startLocation))
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard session.allowsDrag, let primary, touches.contains(primary) else { return }
            // 판 안에서 시작한 손가락은 판 밖까지 계속 받는다. 가장자리 돌을 아래 여유로 당길 수 있다.
            input.onChanged(.init(startLocation: startLocation, location: primary.location(in: self)))
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            if session.allowsDrag, let primary, touches.contains(primary) {
                input.onEnded(.init(startLocation: startLocation, location: primary.location(in: self)))
            }
            finish(touches)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            cancelDrag()
            session.updateEnabled(false)
            if rotating {
                rotating = false
                input.onRotationEnded()
            }
            finish(touches)
        }

        private func cancelDrag() {
            if session.allowsDrag { input.onCancelled() }
            session.suppressDrag()
            primary = nil
        }

        func update(enabled: Bool, generation: Int) {
            session.update(enabled: enabled, generation: generation)
            if !session.allowsDrag { primary = nil }
            if !session.allowsRotation { rotating = false }
        }

        private func finish(_ touches: Set<UITouch>) {
            activeTouches.subtract(touches)
            session.end(remaining: activeTouches.count)
            if activeTouches.isEmpty { primary = nil }
        }

        @objc private func rotated(_ recognizer: UIRotationGestureRecognizer) {
            switch recognizer.state {
            case .began, .changed:
                guard session.allowsRotation else { return }
                cancelDrag()
                rotating = true
                input.onRotationChanged(Double(recognizer.rotation) * 180 / .pi)
            case .ended, .cancelled, .failed:
                guard rotating else { return }
                rotating = false
                if recognizer.state == .ended {
                    input.onRotationChanged(Double(recognizer.rotation) * 180 / .pi)
                }
                input.onRotationEnded()
            default: break
            }
        }
    }
}
