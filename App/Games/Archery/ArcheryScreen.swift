import SwiftUI
import GameCore

/// 같은 수의 비행을 로컬·컴퓨터·온라인에서 같은 순서로 보여 준다.
struct ArcheryScreen: View {
    let match: OnlineMatch<Archery>
    var onReturn: () -> Void
    var onAgain: () -> Void
    var makeScene: (@MainActor () -> ArcheryScene)? = nil
    @State private var loading = ArcheryLoading()
    private var venue: ArcheryVenue { ArcheryVenue.resolve(seed: match.state.seed ?? 0, selected: match.archeryVenue) }
    var tournament: TournamentMatchContext? = nil
    var tournamentMatchInProgress = false
    @State private var showingTournamentLeave = false
    private func requestReturn() {
        if tournamentMatchInProgress { showingTournamentLeave = true }
        else { onReturn() }
    }

    private var spectating: Bool { tournament?.spectating == true }
    private var returnLabel: String { spectating ? "대기실로" : tournament != nil ? "대진표로" : "메뉴로" }
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    private let theme = Theme.felt.accented(for: .archery)
    @State private var scene: ArcheryScene?
    @State private var aim = ArcheryAimSession(round: 1)
    @State private var phase: Phase = .aim
    @State private var presented: Archery.State?
    @State private var impactPoints = 0
    @State private var shotTask: Task<Void, Never>?

    private enum Phase: Equatable { case aim, flight, impact }
    private var reduceMotion: Bool { systemReduceMotion || ProcessInfo.processInfo.arguments.contains("-archeryReduceMotion") }
    private var display: Archery.State { presented ?? match.state }
    private var names: [String] { match.participants.map(\.displayName) }
    private var ready: Bool { loading.ready && !spectating && phase == .aim && match.isLocalTurn && match.outcome == nil && !match.isComputerThinking }
    private var firstShot: Bool { ready && match.state.shotsTaken(by: match.state.nextSeat) == 0 }
    private var wind: Archery.Wind {
        let state = display
        // 득점 화면에서도 방금 쏜 화살의 바람을 유지한다.
        let round = phase == .impact ? (state.lastResult?.round ?? state.round) : state.round
        let turn = phase == .impact ? (state.lastResult?.turnIndex ?? state.turnIndex) : state.turnIndex
        return Archery.wind(seed: state.seed ?? 0, round: round, turn: turn)
    }
    private var displayedRound: Int { phase == .impact ? (display.lastResult?.round ?? display.round) : display.round }
    private var roundLabel: String { displayedRound <= 3 ? "\(displayedRound)R" : "연장 \(displayedRound - 3)" }
    private var turnName: String {
        if match.opening != nil { return "가위바위보" }
        if phase == .flight { return "비행 중" }
        if phase == .impact { return "과녁 결과" }
        if match.outcome != nil { return "판 종료" }
        if match.isComputerThinking { return "컴퓨터 조준 중" }
        if match.mode.isOnline && !match.isLocalTurn,
           match.remoteLive(as: ArcheryAimSession.Live.self)?.aiming == true { return "상대 조준 중" }
        return "\(names[display.nextSeat]) 차례"
    }

    var body: some View {
        VStack(spacing: 12) {
            if let tournament {
                TournamentMatchHeader(context: tournament) { match.sendReaction($0) }
            }
            gameContent
        }
        .background { FeltBackground() }
        .preferredColorScheme(loading.visible && (venue == .snow || venue == .coast) ? .light : .dark)
        .preference(key: LightGameSurfacePreference.self, value: loading.visible && (venue == .snow || venue == .coast))
        .ignoresSafeArea(.keyboard)
        .overlay { if !spectating, let reactions = match.reactions { ReactionOverlay(board: reactions) } }
        .clockScreenPresence(match.setOnScreen)
        .openingLayer(spectating ? nil : match.opening, seatNames: names)
        .environment(\.theme, theme)
        .tournamentMatchTypeSize(tournament)
        .tournamentLeaveConfirmation(isPresented: $showingTournamentLeave, onLeave: onReturn)
        .task(id: "\(match.log.needsOpening)-\(match.state.seed.map(String.init) ?? "opening")-\(loading.attempt)") {
            guard match.outcome == nil else { return }
            guard spectating || (!match.log.needsOpening && match.state.seed != nil) else { return }
            let venue = venue
            guard scene?.venue != venue else { return }
            // 관전은 열기 전에도 들판을 보이며, 씨앗이 정해져 사로가 바뀌면 다시 준비한다.
            scene = nil
            loading.begin()
            do {
                #if DEBUG
                if loading.attempt == 0, ProcessInfo.processInfo.arguments.contains("-archeryLoadFail") {
                    throw CocoaError(.fileReadCorruptFile)
                }
                #endif
                await ArcheryFieldTextures.prepare()
                try await ArcheryAssets.prepare(venue: venue)
                try Task.checkCancellation()
                scene = makeScene?() ?? ArcheryScene(venue: venue)
            } catch {
                if !Task.isCancelled { loading.fail() }
                return
            }
            resetAim()
            match.presentsLocalMoves = true
            guard let scene else { return }
            match.onRemoteMove = { [weak match, scene, loading, reduceMotion, presented = $presented, phase = $phase, points = $impactPoints] move, _ in
                guard loading.ready, let match, case .shoot(let shot) = move else { return }
                await Self.present(shot, before: match.state, scene: scene, reduceMotion: reduceMotion,
                                   presented: presented, phase: phase, points: points)
            }
        }
        .onDisappear {
            loading.cancel()
            shotTask?.cancel()
            match.publishLive(ArcheryAimSession.Live?.none)
            match.onRemoteMove = nil
            match.presentsLocalMoves = false
            match.didFinishPresenting()
        }
        .onChange(of: match.outcome) { _, outcome in
            if outcome != nil { loading.cancel(); loading.visible = false }
        }
        .onChange(of: match.log.opening) { _, _ in resetAim() }
        .onChange(of: match.state.turnIndex) { _, _ in
            if phase == .aim { resetAim() }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .aim { resetAim() }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                aim.cancel(); scene?.showPrediction(nil)
                match.publishLive(aim.live)
            } else { Task { await match.resync() } }
        }
    }

    private var gameContent: some View {
        VStack(spacing: 12) {
            header
            seats.zIndex(1)
            if match.outcome != nil && (phase == .aim || match.serverEnd != nil) {
                ScrollView { resultCard.padding(.horizontal, 16).padding(.bottom, 16) }
            } else {
                if let scene { field(scene: scene).id(ObjectIdentifier(scene)) } else { Color.clear }
                rounds.padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
        .allowsHitTesting(loading.ready || match.outcome != nil)
        .accessibilityHidden(!loading.ready && match.outcome == nil)
        .overlay {
            if match.outcome == nil {
                ArcheryLoadingOverlay(loading: loading, venue: venue, reduced: reduceMotion,
                                      leaving: showingTournamentLeave, modal: !spectating, leave: requestReturn)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button(action: requestReturn) { Image(systemName: "chevron.left").font(.title3.weight(.bold)).frame(width: 32, height: 44) }
                    .accessibilityLabel(returnLabel).accessibilityIdentifier(spectating ? "tournament.match.leave" : "header.menu")
                Text("활쏘기").font(.system(.title3, design: .rounded, weight: .heavy))
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize { headerStatus }
                if !spectating, let reactions = match.reactions {
                    ReactionButton(canSend: reactions.canSend) { match.sendReaction($0) }
                }
            }
            if typeSize.isAccessibilitySize { headerStatus.frame(maxWidth: .infinity, alignment: .leading) }
            MatchStakeChip(game: .archery, stake: tournament == nil ? match.stake : nil)
        }
        .foregroundStyle(theme.ink).padding(.horizontal, 12).padding(.top, 4)
        .accessibilityElement(children: .contain).accessibilityIdentifier("archery.header")
    }

    private var headerStatus: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text("\(roundLabel) · \(Archery.distance(round: displayedRound) / 1000)m")
                .font(.caption.weight(.heavy)).foregroundStyle(theme.brass)
                .accessibilityIdentifier("header.status")
            Text(turnName).font(.caption2.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                .accessibilityIdentifier("header.turn")
        }
    }

    private var seats: some View {
        HStack(spacing: 10) {
            ForEach(0..<2, id: \.self) { seat in
                let current = match.currentSeat != nil && (match.outcome == nil || phase != .aim)
                    && (phase == .impact ? display.lastResult?.seat == seat : display.nextSeat == seat)
                let highlighted = current || match.opening?.winningSeat == seat
                let remaining = displayedRound <= 3 ? max(0, 3 - display.roundScores[displayedRound - 1][seat].count) : 0
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        if case .remote = match.participants[seat] {
                            Circle().fill((match.clock?.present[seat] ?? match.opponentPresent) ? theme.success : theme.inkSecondary)
                                .frame(width: 7, height: 7).overlay(Circle().stroke(current ? theme.brassInk : theme.table, lineWidth: 1.5))
                            .awayBadge(match.awayCountdown(for: seat), seat: seat)
                        }
                        SeatAvatar(participant: match.participants[seat], online: match.mode.isOnline)
                        SeatNameMoney(name: names[seat], money: match.seatMoney[seat], seat: seat).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(display.totals[seat])").font(.system(.title, design: .rounded, weight: .heavy)).monospacedDigit()
                        Text("점").font(.caption2.weight(.semibold))
                    }
                    Text(displayedRound <= 3 ? "남은 \(remaining)발" : "연장")
                        .font(.caption2.weight(.medium))
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(highlighted ? theme.brassInk : theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .paperCard(padding: typeSize.isAccessibilitySize ? 10 : 12, cornerRadius: 18,
                           fill: highlighted ? theme.brass : theme.leather, bottom: highlighted ? theme.brassDeep : theme.cardBottom)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(names[seat]), \(display.totals[seat])점, 남은 \(remaining)발\(current ? ", 현재 차례" : "")\(SeatMoneyText.reading(match.seatMoney[seat]))")
                .accessibilityIdentifier("players.seat.\(seat)")
                .safetyMenu(match.participants[seat], online: match.mode.isOnline)
                .clockRing(match.turnCountdown(for: seat), seat: seat, ink: highlighted ? theme.brassInk : theme.ink)
                .reactionBadge(match.reactions?.badge(for: seat)?.emoji, seat: seat)
                .openingBubble(match.opening, seat: seat)
            }
        }.padding(.horizontal, 16)
    }

    private func field(scene: ArcheryScene) -> some View {
        GeometryReader { geometry in
            let scale: CGFloat = typeSize.isAccessibilitySize ? 0.5 : 1
            // 상대·컴퓨터의 발을 그린 뒤 이 화면이 먼저 다시 그려지고 카메라는 그 뒤 resetAim에서야 조준으로 돌아온다.
            // 탄착 카메라로 자리를 잡으면 활이 아래 가장자리나 그 밖으로 밀린 채 남으므로, 조준 화면의 배치는 그 라운드의 조준 시점으로 정한다.
            let target = scene.aimTargetRect(round: match.state.round, elevatedTarget: typeSize.isAccessibilitySize, in: geometry.size)
            let center = CGPoint(x: geometry.size.width / 2, y: target.maxY + 66 * scale + 14)
            ZStack(alignment: .top) {
                ArcheryFieldView(scene: scene, ready: loading.ready, onReady: {
                    loading.rendered(reduced: reduceMotion) {
                        presented = nil; phase = .aim; resetAim()
                    }
                })
                if phase == .aim {
                    ArcheryWindView(wind: wind, reduceMotion: reduceMotion, active: scenePhase == .active)
                }
                if ready {
                    Color.clear.frame(width: target.width, height: target.height)
                        .position(x: target.midX, y: target.midY)
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .ignore).accessibilityLabel("과녁")
                        .accessibilityIdentifier("archery.target")
                }
                if ready, aim.markerVisible {
                    ArcheryAimPointView(aim: aim, seed: match.state.seed ?? 0, turn: match.state.turnIndex,
                                        scene: scene, size: geometry.size)
                        .zIndex(3)
                }
                LinearGradient(colors: [theme.table, theme.table.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 25).allowsHitTesting(false)
                VStack {
                    HStack { windChip; Spacer(minLength: 0) }.padding(.horizontal, 16).padding(.top, 10)
                    if let error = match.lastTransportError {
                        Text(error).font(.caption).foregroundStyle(theme.error).padding(8).background(theme.paper, in: Capsule())
                    } else if !match.isConnected {
                        Text("연결 중").font(.caption).foregroundStyle(theme.ink)
                    }
                    Spacer()
                    if firstShot && !aim.isDragging {
                        Text("당겨서 쏘기").font((typeSize.isAccessibilitySize ? Font.caption : Font.callout).weight(.heavy)).foregroundStyle(theme.ink)
                            .padding(.horizontal, 10).padding(.vertical, 6).background(theme.table.opacity(0.85), in: Capsule())
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .accessibilityIdentifier("archery.hint")
                    }
                }.padding(.bottom, typeSize.isAccessibilitySize ? 4 : 18).allowsHitTesting(false)
                if ready {
                    bow(center: center, fieldSize: geometry.size, scale: scale)
                    Color.clear.contentShape(Rectangle())
                        .gesture(drag(center: center, scale: scale))
                        .accessibilityHidden(true)
                }
                if phase == .impact {
                    Text("+\(impactPoints)").font(.system(size: 52, weight: .heavy, design: .rounded))
                        .foregroundStyle(theme.brass).padding(.top, 70).padding(.trailing, 24)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityIdentifier("archery.impact")
                }
            }
            .clipped()
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var windChip: some View {
        let speed = hypot(Double(wind.x), Double(wind.z)) / 1000
        return HStack(spacing: 7) {
            Image(systemName: speed == 0 ? "arrow.left.and.right" : "arrow.right")
                .rotationEffect(.degrees(speed == 0 ? 0 : atan2(Double(-wind.z), Double(wind.x)) * 180 / .pi))
                .font(.body.weight(.heavy))
            Text(speed == 0 ? "무풍" : String(format: "%.1f m/s", speed)).font(.caption.weight(.heavy)).monospacedDigit()
        }
        .foregroundStyle(theme.ink).padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color(red: 0.08, green: 0.14, blue: 0.22), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("바람")
        .accessibilityValue(ArcheryWindVisual.description(wind: wind))
        .accessibilityIdentifier("archery.wind")
    }

    private func bow(center: CGPoint, fieldSize: CGSize, scale: CGFloat) -> some View {
        let geometry = ArcheryBowGeometry(anchor: center, pull: aim.isDragging ? aim.translation : .zero, scale: scale)
        let finger = geometry.nock
        return ZStack {
            Canvas { context, _ in
                var wood = Path(); wood.move(to: geometry.limbStart)
                wood.addQuadCurve(to: geometry.handle, control: geometry.controlStart)
                wood.addQuadCurve(to: geometry.limbEnd, control: geometry.controlEnd)
                context.stroke(wood, with: .color(theme.brassDeep), style: StrokeStyle(lineWidth: 11 * scale, lineCap: .round))
                context.stroke(wood, with: .color(theme.brass), style: StrokeStyle(lineWidth: 6 * scale, lineCap: .round))
                var string = Path(); string.move(to: geometry.limbStart); string.addLine(to: finger); string.addLine(to: geometry.limbEnd)
                context.stroke(string, with: .color(theme.ivory.opacity(0.85)), lineWidth: 1.7)
                var arrow = Path(); arrow.move(to: finger); arrow.addLine(to: geometry.tip)
                let forward = geometry.direction
                for side: CGFloat in [-1, 1] {
                    arrow.move(to: geometry.tip)
                    arrow.addLine(to: CGPoint(x: geometry.tip.x - (forward.dx * 8 + forward.dy * side * 4) * scale,
                                             y: geometry.tip.y - (forward.dy * 8 - forward.dx * side * 4) * scale))
                }
                context.stroke(arrow, with: .color(theme.ivory), style: StrokeStyle(lineWidth: 2 * scale, lineCap: .round))
                if aim.isDragging {
                    context.fill(Path(ellipseIn: CGRect(x: finger.x - 10 * scale, y: finger.y - 10 * scale,
                                                       width: 20 * scale, height: 20 * scale)), with: .color(theme.brass))
                }
                context.fill(Path(ellipseIn: CGRect(x: center.x - 5 * scale, y: center.y - 5 * scale,
                                                   width: 10 * scale, height: 10 * scale)), with: .color(theme.ivory))
            }.allowsHitTesting(false).accessibilityHidden(true)
            if aim.isDragging {
                Text("\((aim.shot.power + 5) / 10)%")
                    .font(.caption.weight(.heavy)).monospacedDigit()
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(theme.ivory)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(theme.table.opacity(0.9), in: Capsule())
                    .position(x: min(max(finger.x + 42, 42), fieldSize.width - 42),
                              y: min(max(finger.y, 20), fieldSize.height - 22))
                    .allowsHitTesting(false).accessibilityIdentifier("archery.power")
            }
            Color.clear.frame(width: 144 * scale, height: 144 * scale).position(center)
                .accessibilityElement(children: .ignore).accessibilityLabel("활, 당겨서 쏘기")
                .accessibilityIdentifier("archery.bow")
        }
    }

    private func drag(center: CGPoint, scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard ready else { return }
                if !aim.isDragging {
                    guard hypot(value.startLocation.x - center.x, value.startLocation.y - center.y) <= 65 * scale else { return }
                    aim.begin(at: value.location, anchor: center, scale: scale)
                    match.publishLive(aim.live)

                }
                aim.drag(to: value.location)
            }
            .onEnded { value in
                guard ready, aim.isDragging, let scene else { return }
                aim.drag(to: value.location)
                let shot = aim.end()
                match.publishLive(aim.live)
                scene.showPrediction(nil)
                guard let shot else { return }
                let before = match.state
                phase = reduceMotion ? .impact : .flight
                presented = before
                shotTask = Task {
                    if await match.play(.shoot(shot)) {
                        await Self.present(shot, before: before, scene: scene, reduceMotion: reduceMotion,
                                           presented: $presented, phase: $phase, points: $impactPoints)
                    }
                    else { presented = nil; phase = .aim }
                    match.didFinishPresenting()
                }
            }
    }

    private func resetAim() {
        let state = match.state
        aim = ArcheryAimSession(round: state.round)
        scene?.setRound(match.state.round)
        scene?.setWind(wind, reduceMotion: reduceMotion)
        scene?.showAim(elevatedTarget: typeSize.isAccessibilitySize)
    }

    private static func present(_ shot: Archery.Shot, before: Archery.State, scene: ArcheryScene,
                                reduceMotion: Bool, presented: Binding<Archery.State?>,
                                phase: Binding<Phase>, points: Binding<Int>) async {
        let flight = Archery.simulate(shot, distance: Archery.distance(round: before.round),
            wind: Archery.wind(seed: before.seed ?? 0, round: before.round, turn: before.turnIndex),
            jitter: Archery.jitter(seed: before.seed ?? 0, turn: before.turnIndex, holdMillis: shot.holdMillis, distance: Archery.distance(round: before.round)))
        presented.wrappedValue = before
        scene.setRound(before.round)
        scene.setWind(Archery.wind(seed: before.seed ?? 0, round: before.round, turn: before.turnIndex), reduceMotion: reduceMotion)
        if !reduceMotion {
            phase.wrappedValue = .flight
            let start = ContinuousClock.now
            // 화면 전체를 다시 그리지 않고 RealityKit의 카메라와 화살만 초당 30번 옮긴다.
            for index in 0..<41 {
                guard !Task.isCancelled else { return }
                let frameIndex = min(flight.frames.count - 1, index * max(0, flight.frames.count - 1) / 40)
                if flight.frames.indices.contains(frameIndex) { scene.follow(flight.frames[frameIndex]) }
                try? await Task.sleep(until: start + .milliseconds((index + 1) * 33), clock: .continuous)
            }
        }
        guard !Task.isCancelled else { return }
        points.wrappedValue = Archery.score(impact: flight.impact).points
        presented.wrappedValue = Archery.apply(.shoot(shot), to: before)
        scene.showImpact(flight.impact, terminal: flight.frames.last)
        phase.wrappedValue = .impact
        try? await Task.sleep(for: .milliseconds(1300))
        guard !Task.isCancelled else { return }
        presented.wrappedValue = nil; phase.wrappedValue = .aim
    }

    private var rounds: some View {
        HStack(spacing: 8) {
            ForEach(1...3, id: \.self) { round in
                Text("\(round)R · \(Archery.distance(round: round) / 1000)m")
                    .font(.caption2.weight(.heavy)).foregroundStyle(displayedRound == round ? theme.brass : theme.inkSecondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(theme.leather, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(displayedRound == round ? theme.brassDeep : theme.paperLine.opacity(0.4), lineWidth: 2))
            }
        }
    }

    private var resultCard: some View {
        VStack(spacing: 20) {
            Text(resultTitle).font(.system(.title2, design: .rounded, weight: .heavy))
                .accessibilityIdentifier("archery.result")
            ServerEndReason(end: match.serverEnd, localSeat: match.localSeat)
            MoneyResultView(mode: match.mode)
            HStack(spacing: 20) {
                Text("\(match.state.totals[0])").foregroundStyle(theme.brass)
                Text(":").foregroundStyle(theme.inkSecondary)
                Text("\(match.state.totals[1])")
            }.font(.system(.largeTitle, design: .rounded, weight: .heavy)).monospacedDigit()
            Grid(horizontalSpacing: 16, verticalSpacing: 14) {
                GridRow { Text("라운드"); Text(names[0]); Text(names[1]) }.font(.caption2.weight(.semibold))
                ForEach(0..<3, id: \.self) { index in
                    GridRow {
                        Text("\(index + 1)R · \(Archery.distance(round: index + 1) / 1000)m")
                        Text("\(match.state.roundScores[index][0].reduce(0,+))")
                            .accessibilityIdentifier("archery.score.\(index + 1).0")
                        Text("\(match.state.roundScores[index][1].reduce(0,+))")
                            .accessibilityIdentifier("archery.score.\(index + 1).1")
                    }.font(.body.weight(.bold))
                }
                ForEach(Array(match.state.overtime.enumerated()), id: \.offset) { index, pair in
                    GridRow {
                        Text("연장 \(index + 1)")
                        ForEach(0..<2, id: \.self) { seat in
                            let result = pair.first { $0.seat == seat }
                            VStack(spacing: 3) {
                                Text(result.map { "\($0.points)점" } ?? "—")
                                if let result, result.points > 0 { Text("\(result.centerDistance)mm").font(.caption2) }
                            }
                        }
                    }.font(.caption.weight(.bold))
                }
            }.frame(maxWidth: .infinity)
            if !spectating {
                Button(action: onAgain) { Text("한 판 더").frame(maxWidth: .infinity).brassButton() }
                    .buttonStyle(.plain).accessibilityIdentifier("archery.again")
            }
            Button(action: onReturn) { Text(returnLabel).frame(maxWidth: .infinity).brassButton(prominent: false) }
                .buttonStyle(.plain).accessibilityIdentifier("archery.back")
        }.foregroundStyle(theme.ink).paperCard(ConcentricCards.button(inset: 20))
    }

    private var resultTitle: String {
        if let end = match.serverEnd { return end.title(localSeat: match.localSeat) }
        guard case .win(let seat) = match.outcome else { return "무승부" }
        if match.mode.facesOpponent { return seat == match.localSeat ? "내가 이겼어요" : "상대가 이겼어요" }
        return "\(names[seat]) 승리"
    }
}
