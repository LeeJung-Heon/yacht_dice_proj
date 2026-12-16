import SwiftUI
import GameCore

/// 모두 같은 판을 따로 푼다. 내 판만 그리고 상대는 아래쪽에 점수만 보인다. 기기 안 판과 온라인 판이 함께 쓰고(`AppleMatchModel`),
/// 온라인 판에서는 아래쪽 상대 줄에 이름·이모지·신고·차단을 붙이고, 카운트다운·연결 중·기다리는 중·나가기 확인·순위 결과를 더 그린다.
struct AppleScreen: View {
    let match: any AppleMatchModel
    let onReturn: () -> Void
    /// 기기 안 판의 "다시 하기". 온라인 결과는 "대기실로" 하나다.
    private let onAgain: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @State private var drag: AppleDrag?
    /// 보조 기술로 칸을 활성화해 만드는 선택. 끌기와 따로 둔다.
    @State private var pick = AppleCellPick()
    @State private var gain = 0
    @State private var entered = false
    @State private var sounds = AppleSounds()
    /// 띄운 나가기 확인. 시작 전(무효)인지 시작 뒤(판돈을 잃음)인지 띄운 때의 것을 둔다.
    @State private var leaveConfirm: LeaveKind?
    /// 신고·차단 메뉴를 연 상대 좌석.
    @State private var safetySeat: Int?

    private enum LeaveKind { case beforeStart, afterStart }

    init(match: AppleLocalMatch, onAgain: @escaping () -> Void, onReturn: @escaping () -> Void) {
        self.match = match
        self.onAgain = onAgain
        self.onReturn = onReturn
    }

    init(match: AppleOnlineMatch, onReturn: @escaping () -> Void) {
        self.match = match
        self.onAgain = nil
        self.onReturn = onReturn
    }

    private var local: AppleLocalMatch? { match as? AppleLocalMatch }
    private var online: AppleOnlineMatch? { match as? AppleOnlineMatch }
    private var board: AppleGame.State { match.board }
    private var playing: Bool { match.stage == .playing }
    private var large: Bool { typeSize.isAccessibilitySize }
    /// 판을 그리지 않는다: 카운트다운과 첫 판을 받기 전.
    private var boardHidden: Bool { match.stage == .countdown || board.cells.isEmpty }
    private var result: AppleResult? {
        if case .finished(let result) = match.stage { result } else { nil }
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 700
            let width = max(0, proxy.size.width - (compact ? 22 : 26))
            let headerHeight: CGFloat = compact && !large ? 64 : 80
            let footerHeight: CGFloat = compact && !large ? 52 : 64
            // 점수와 시간, 하단 여백을 먼저 확보한다. 인원과 선택 상태가 바뀌어도 판은 움직이지 않는다.
            let room = proxy.size.height - headerHeight - footerHeight
            let cell = min(width / CGFloat(max(1, board.columns)), max(0, room - 14) / CGFloat(max(1, board.rows)))
            let size = CGSize(width: cell * CGFloat(board.columns), height: cell * CGFloat(board.rows))
            let gap = max(0, (room - size.height) / 2)
            // 끌기가 없으면 보조 기술로 잡아 둔 시작 칸을 같은 모양으로 보인다(스위치 제어는 화면을 보며 쓴다).
            let selection = drag?.rect ?? pick.start.map { AppleGame.Rect($0, $0) }
            let total = selection.map { AppleGame.sum(in: $0, of: board) } ?? 0
            let style = AppleStyle.Selection(sum: total)
            // 기기 안 판은 진행 중이 아니면 화면 전체를 잠그고, 온라인 판은 판만 잠가 상대 줄과 이모지를 남긴다.
            let locked = (local != nil && !playing) || result != nil

            VStack(spacing: 0) {
                header(width: width, compact: compact)
                    .frame(height: headerHeight)
                // 카운트다운과 첫 판을 받기 전에는 칸을 만들지 않고 같은 크기의 빈 곳에 상태 표시만 둔다.
                ZStack {
                    if boardHidden {
                        Color.clear.frame(width: size.width, height: size.height)
                    } else {
                        AppleBoard(board: board, cell: cell, selection: selection, style: style, pickStart: pick.start,
                                   onActivate: activate)
                            .gesture(dragGesture(size: size))
                            .allowsHitTesting(playing)
                            .accessibilityHidden(!playing)
                    }
                    stageNotice
                }
                .frame(maxHeight: .infinity)
                footer(total: total, style: style, compact: compact)
                    .frame(width: width, height: footerHeight, alignment: sumAlignment)
                    .opacity(local == nil || playing ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
            .background {
                AppleStyle.landscape(sky: proxy.safeAreaInsets.top + headerHeight + gap,
                                     grass: proxy.safeAreaInsets.bottom + footerHeight + gap)
                    .ignoresSafeArea()
            }
            .allowsHitTesting(!locked)
            .accessibilityHidden(locked || leaveConfirm != nil)
            .overlay {
                if let result {
                    if let local { localResult(result, match: local, compact: compact) } else { onlineResult(result) }
                } else if let leaveConfirm, let online {
                    leaveDialog(leaveConfirm, stake: online.stake)
                }
            }
        }
        .foregroundStyle(AppleStyle.ink.color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .preference(key: LightGameSurfacePreference.self, value: true)
        .overlay { if let reactions = online?.reactions { ReactionOverlay(board: reactions) } }
        .overlay {
            if !entered && !reduceMotion {
                Theme.felt.table.ignoresSafeArea().allowsHitTesting(false)
            }
        }
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { entered = true } }
        // 게임이 끝나거나(다시 하기로 새 판이 열려도) 입력이 잠기거나 화면을 떠나면 보조 기술 선택을 푼다.
        .onChange(of: match.stage) { pick.reset() }
        .onChange(of: match.stage, initial: true) {
            closeOutdatedLeave()
            switch match.stage {
            case .playing: sounds.play(.started)
            case .finished(let result): playFinished(result)
            case .ready, .connecting, .countdown, .waiting: break
            }
        }
        .onChange(of: online?.corrections) {
            AccessibilityNotification.Announcement("서버 확인 후 내 점수 \(board.score)점").post()
        }
        .onDisappear { pick.reset() }
        .task(id: board.score) {
            guard gain > 0 else { return }
            try? await Task.sleep(for: .milliseconds(720))
            if !Task.isCancelled { gain = 0 }
        }
    }

    private func font(_ size: CGFloat, upTo limit: CGFloat) -> Font {
        .system(size: min(size * scale, limit), weight: .heavy, design: .rounded)
    }

    private func header(width: CGFloat, compact: Bool) -> some View {
        let button: CGFloat = compact || large ? 46 : 50
        let height: CGFloat = large ? 64 : compact ? 50 : 60
        let gap: CGFloat = large ? 6 : 12
        let scoreWidth = max(0, width - button - 2 * gap) / (large ? 2.38 : 2.25)
        return HStack(spacing: gap) {
            Button(action: exit) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 21, weight: .black))
                    .frame(width: button, height: button)
                    .background { AppleStyle.plaque(AppleStyle.panel) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("나가기")
            .accessibilityIdentifier("apple.exit")

            HStack(spacing: large ? 4 : 9) {
                AppleStyle.trophy.scaledToFit().frame(width: large ? 31 : compact ? 34 : 38)
                    .accessibilityHidden(true)
                Text("\(board.score)")
                    .accessibilityLabel("내 점수 \(board.score)")
                    .accessibilityIdentifier("apple.score.0")
            }
            .padding(.horizontal, 6)
            .frame(width: scoreWidth, height: height)
            .background { AppleStyle.plaque(AppleStyle.score, raised: !large) }

            // 시간은 경기의 종료 시각으로 계산한다. 시계만 주기적으로 다시 그린다.
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                clock(remaining: match.remaining, compact: compact, height: height)
            }
        }
        .font(font(compact ? 29 : 34, upTo: 53))
        .monospacedDigit()
        .frame(width: width)
    }

    private func clock(remaining: TimeInterval, compact: Bool, height: CGFloat) -> some View {
        let seconds = Int(remaining.rounded(.up))
        let urgent = seconds <= 10
        // 온라인 판은 서버 시각을 받기 전(첫 판도 받기 전)에는 남은 시간을 모른다.
        let unknown = board.cells.isEmpty
        return HStack(spacing: large ? 4 : 9) {
            Image(systemName: urgent ? "exclamationmark.triangle.fill" : "stopwatch")
                .font(.system(size: compact || large ? 22 : 25, weight: .bold))
                .foregroundStyle((urgent ? AppleStyle.yellow : AppleStyle.ink).color)
                .accessibilityHidden(true)
            Text(unknown ? "-:--" : String(format: "%d:%02d", seconds / 60, seconds % 60))
                .accessibilityLabel(unknown ? "남은 시간 확인 중" : "남은 시간 \(seconds)초")
                .accessibilityIdentifier("apple.timer")
        }
        .padding(.horizontal, 8)
        .padding(.bottom, large ? 0 : 7)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .overlay(alignment: .bottom) {
            if !large {
                GeometryReader { proxy in
                    let width = proxy.size.width * 0.68
                    let fraction = min(1, remaining / max(1, match.seconds))
                    Capsule().fill((urgent ? AppleStyle.urgentTrack : AppleStyle.track).color)
                        .overlay(alignment: .leading) {
                            Capsule().fill((urgent ? AppleStyle.yellow : AppleStyle.progress).color)
                                .frame(width: width * fraction)
                        }
                        .frame(width: width).frame(maxWidth: .infinity)
                }
                .frame(height: compact ? 4 : 5)
                .padding(.bottom, compact ? 4 : 6)
                .accessibilityHidden(true)
            }
        }
        .background { AppleStyle.plaque(urgent ? AppleStyle.warning : AppleStyle.panel, raised: !large) }
        .onChange(of: seconds) {
            if playing { sounds.play(.remaining(seconds)) }
        }
    }

    /// 판 위의 온라인 상태 표시: 카운트다운의 큰 사과, 연결 중, 기다리는 중.
    @ViewBuilder
    private var stageNotice: some View {
        switch match.stage {
        case .countdown:
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                let count = Int((match.startsIn ?? 0).rounded(.up))
                AppleStyle.fruit.scaledToFit().frame(width: 180)
                    .overlay {
                        Text("\(max(1, count))").font(.system(size: 88, weight: .heavy, design: .rounded)).offset(y: 14)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(max(1, count))초 뒤 시작한다")
                    .accessibilityIdentifier("apple.countdown")
            }
        case .connecting:
            notice("연결 중", symbol: "wifi", label: "연결 중이다. 입력이 잠겼다", id: "apple.connecting")
        case .waiting:
            notice(match.remaining > 0 ? "기다리는 중" : "결과를 기다리는 중", symbol: "hourglass",
                   label: match.remaining > 0 ? "더 지울 수 없다. 상대를 기다리는 중이다" : "결과를 기다리는 중이다", id: "apple.waiting")
        case .ready, .playing, .finished:
            EmptyView()
        }
    }

    private func notice(_ title: String, symbol: String, label: String, id: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 22, weight: .bold))
            Text(title).font(font(22, upTo: 40))
        }
        .padding(.horizontal, 20).frame(minHeight: 56)
        .background(AppleStyle.panel.color, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    /// 마지막 두 줄에서는 손가락이 가리지 않게 합을 반대쪽에 놓는다.
    private var sumAlignment: Alignment {
        guard let drag, drag.current.row >= board.rows - 2 else { return .center }
        return drag.current.column < board.columns / 2 ? .trailing : .leading
    }

    @ViewBuilder
    private func footer(total: Int, style: AppleStyle.Selection, compact: Bool) -> some View {
        if drag != nil || gain > 0 {
            HStack(spacing: 10) {
                if drag != nil {
                    Text("합").font(font(18, upTo: 40))
                    Text("\(total)")
                    Image(systemName: style.symbol)
                        .font(.system(size: large ? 26 : 20, weight: .black))
                } else {
                    Text("+\(gain)")
                }
            }
            .font(font(compact ? 25 : 28, upTo: 40))
            .padding(.horizontal, 18)
            .frame(minWidth: compact ? 116 : 128, minHeight: compact && !large ? 38 : 50)
            .background((drag == nil ? AppleStyle.panel : style.tone).color, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(drag == nil ? "\(gain)점 추가" : "합 \(total)")
            .accessibilityIdentifier("apple.sum")
        } else if let online {
            rivalBar(online, compact: compact)
        } else if let local, local.levels.count > 1 {
            opponents(local, result: false, compact: compact)
        } else {
            AppleStyle.basket.scaledToFit()
                .frame(height: compact ? 44 : 78)
                .accessibilityHidden(true)
        }
    }

    private func opponents(_ local: AppleLocalMatch, result: Bool, compact: Bool) -> some View {
        let badge: CGFloat = large ? (result ? 27 : 32) : 24
        let scores = local.scores
        return HStack(spacing: result ? 5 : 8) {
            ForEach(1..<scores.count, id: \.self) { seat in
                HStack(spacing: large ? 4 : 7) {
                    Text("\(seat + 1)")
                        .font(.system(size: badge * 0.64, weight: .heavy, design: .rounded))
                        .foregroundStyle(AppleStyle.panel.color)
                        .frame(width: badge, height: badge)
                        .background(AppleStyle.number.color, in: Circle())
                    Text("\(scores[seat])")
                        .font(font(compact ? 19 : 21, upTo: 40))
                        .monospacedDigit()
                }
                .padding(.leading, large ? 5 : 7)
                .padding(.trailing, large ? 7 : 12)
                .frame(minWidth: 78, minHeight: large ? 50 : compact ? 34 : 38)
                .background((result ? AppleStyle.secondary : AppleStyle.panel).color, in: Capsule())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(scoreLabel(local, seat: seat))
                .accessibilityIdentifier(result ? "apple.result.row.\(seat)" : "apple.score.\(seat)")
            }
        }
    }

    private func scoreLabel(_ local: AppleLocalMatch, seat: Int) -> String {
        let label = "\(local.names[seat]) \(local.boards[seat].score)점"
        guard case .finished = local.phase, local.levels.count > 1,
              let rank = local.standings.first(where: { $0.seat == seat })?.rank else { return label }
        return "\(rank)등, \(label)"
    }

    /// 온라인 상대 줄. 상대마다 이름과 점수(나갔으면 "나감")를 버튼 하나로 두고 누르면 신고·차단을 연다. 오른쪽 끝은 이모지 버튼이다.
    private func rivalBar(_ online: AppleOnlineMatch, compact: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(online.rivals) { rival in
                let badge = online.reactions?.badge(for: rival.seat)?.emoji
                Button { safetySeat = rival.seat } label: {
                    VStack(spacing: 0) {
                        Text(rival.left ? "나감" : "\(rival.score)")
                            .font(font(compact ? 17 : 19, upTo: 34)).monospacedDigit()
                        Text(rival.name).font(.system(size: compact ? 11 : 12, weight: .bold, design: .rounded))
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(AppleStyle.panel.color, in: Capsule())
                    .opacity(rival.left || !rival.present ? 0.55 : 1)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(rivalLabel(rival, badge: badge))
                .accessibilityIdentifier("apple.rival.\(rival.seat)")
                .reactionBadge(badge, seat: rival.seat)
                .safetyMenu(uid: online.uids.indices.contains(rival.seat) ? online.uids[rival.seat] : nil,
                            isPresented: Binding(get: { safetySeat == rival.seat }, set: { if !$0 { safetySeat = nil } }))
            }
            if let reactions = online.reactions {
                ReactionButton(canSend: reactions.canSend && match.stage != .connecting) { _ = online.sendReaction($0) }
                    .frame(width: 44, height: 44)
            }
        }
    }

    private func rivalLabel(_ rival: AppleRival, badge: String?) -> String {
        var parts = [rival.name, rival.left ? "나감" : "\(rival.score)점"]
        if !rival.left, !rival.present { parts.append("연결 끊김") }
        if let badge { parts.append("반응 \(badge)") }
        parts.append("신고·차단")
        return parts.joined(separator: ", ")
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard playing,
                      var next = drag ?? AppleDrag(size: size, columns: board.columns,
                                                  rows: board.rows, start: value.startLocation) else { return }
                next.move(to: value.location)
                if next != drag {
                    gain = 0
                    drag = next
                }
            }
            .onEnded { value in
                guard var selection = drag else { return }
                drag = nil
                selection.move(to: value.location)
                submit(selection.rect)
            }
    }

    /// 사각형을 내 수로 보낸다. 지웠으면 지운 개수를 돌려준다.
    @discardableResult
    private func submit(_ rect: AppleGame.Rect) -> Int? {
        let before = board.score
        guard match.play(rect) else { return nil }
        gain = board.score - before
        Haptics.shared.play(.success)
        sounds.play(.cleared(gain))
        return gain
    }

    /// 보조 기술이 칸을 활성화했다. 첫 칸은 시작 칸, 두 번째 칸은 끝 칸이고 결과를 소리로 알린다.
    private func activate(_ cell: AppleGame.Cell) {
        let step = pick.activate(cell, columns: board.columns, rows: board.rows, playing: playing)
        let message: String
        switch step {
        case .started(let start):
            gain = 0
            message = "시작 칸 \(start.row + 1)행 \(start.column + 1)열. 끝 칸을 선택한다"
        case .cancelled:
            message = "선택을 풀었다"
        case .completed(let rect):
            let sum = AppleGame.sum(in: rect, of: board)
            if let removed = submit(rect) { message = "사과 \(removed)개를 지웠다. 점수 \(board.score)" }
            else if sum != AppleGame.target { message = "합 \(sum). 선택을 풀었다" }
            else { return }
        case .ignored:
            return
        }
        AccessibilityNotification.Announcement(message).post()
    }

    // MARK: 나가기

    /// "…" 버튼. 기기 안 판과 끝난 온라인 판은 바로 나간다. 온라인 판은 나가기 확인을 띄우고, 연결 중이면 판돈을 정할 수 없으므로
    /// 판에서 나가지 않고 화면만 닫는다(대기실의 "판으로"로 돌아온다).
    private func exit() {
        guard let online, !online.isFinished else {
            sounds.play(.left)
            onReturn()
            return
        }
        switch match.stage {
        case .countdown: leaveConfirm = .beforeStart
        case .playing, .waiting: leaveConfirm = .afterStart
        case .ready, .connecting, .finished: onReturn()
        }
    }

    /// 띄운 확인이 지금 상태와 맞지 않으면 닫는다: 무효 안내를 띄운 채 시작 시각이 지났거나, 연결이 끊겼거나, 판이 끝났다.
    private func closeOutdatedLeave() {
        guard let leaveConfirm else { return }
        switch (leaveConfirm, match.stage) {
        case (.beforeStart, .countdown), (.afterStart, .playing), (.afterStart, .waiting): break
        default: self.leaveConfirm = nil
        }
    }

    private func confirmLeave() {
        // 누른 때에 다시 본다. 무효 안내를 보고 누른 사이에 판이 시작됐으면 나가지 않고 닫아 손실을 다시 확인하게 한다.
        closeOutdatedLeave()
        guard leaveConfirm != nil, let online else { return }
        leaveConfirm = nil
        sounds.play(.left)
        Task { await online.leave() }
    }

    private func leaveDialog(_ kind: LeaveKind, stake: Int) -> some View {
        ZStack {
            AppleStyle.veil.ignoresSafeArea().onTapGesture { leaveConfirm = nil }.accessibilityHidden(true)
            VStack(spacing: 14) {
                Group {
                    if kind == .beforeStart {
                        Text("판 무효").font(font(28, upTo: 53))
                        Text("모두 판돈을 돌려받는다").font(font(17, upTo: 34))
                    } else {
                        Text("−\(stake.formatted())원").font(font(32, upTo: 53)).foregroundStyle(AppleStyle.yellow.color)
                        Text("판돈을 잃는다").font(font(17, upTo: 34))
                    }
                }
                .lineLimit(nil)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(kind == .beforeStart ? "판 무효. 모두 판돈을 돌려받는다" : "잃을 판돈 \(stake.formatted())원. 판돈을 잃는다")
                .accessibilityIdentifier("apple.leave.notice")
                Button(action: confirmLeave) {
                    Text("나가기").frame(maxWidth: .infinity, minHeight: large ? 78 : 56)
                        .background(AppleStyle.primary.color, in: RoundedRectangle(cornerRadius: 20))
                }
                .accessibilityIdentifier("apple.leave.confirm")
                Button { leaveConfirm = nil } label: {
                    Text("계속").frame(maxWidth: .infinity, minHeight: large ? 78 : 56)
                        .background(AppleStyle.secondary.color, in: RoundedRectangle(cornerRadius: 20))
                }
                .accessibilityIdentifier("apple.leave.continue")
            }
            .buttonStyle(.plain)
            .font(font(19, upTo: 53))
            .padding(20)
            .frame(maxWidth: 348)
            .background(AppleStyle.panel.color, in: RoundedRectangle(cornerRadius: 38))
            .padding(.horizontal, 24)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { leaveConfirm = nil }
        }
    }

    // MARK: 결과

    /// 결과 소리. 기기 안 판은 끝 소리와 (상대가 있으면) 순위 소리, 온라인 판은 내가 1등(공동 포함)이면 이김 소리이고
    /// 내가 나간 판과 무효인 판은 소리가 없다.
    private func playFinished(_ result: AppleResult) {
        let myRank = result.standings.first(where: \.isMe)?.rank
        switch result.reason {
        case .timeUp: sounds.play(.finished(.timeUp, myRank: myRank, hasOpponents: result.standings.count > 1))
        case .noMoves: sounds.play(.finished(.noMoves, myRank: myRank, hasOpponents: result.standings.count > 1))
        case .lastStanding, .opponentLeft: sounds.play(.finished(.othersLeft, myRank: myRank, hasOpponents: true))
        case .iLeft, .void: sounds.play(.left)
        }
    }

    private func localResult(_ result: AppleResult, match local: AppleLocalMatch, compact: Bool) -> some View {
        let timeUp = result.reason == .timeUp
        let layout = large ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return VStack(spacing: 8) {
            AppleStyle.basket.scaledToFit().frame(height: compact && large ? 72 : 105)
                .accessibilityHidden(true)
            Text(timeUp ? "최종 점수" : "더 지울 수 없다")
                .font(font(21, upTo: 43))
                .accessibilityLabel(timeUp ? "시간이 다 됐다. 최종 점수" : "더 지울 수 없다. 최종 점수")
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("apple.result.title")
            Text("\(board.score)")
                .font(.system(size: 80, weight: .heavy, design: .rounded))
                .accessibilityLabel(scoreLabel(local, seat: 0))
                .accessibilityIdentifier("apple.result.row.0")
            if local.levels.count == 1, let record = local.bestRecord {
                Text(record.isNew ? "새 기록 · 최고 \(record.score)점" : "최고 기록 \(record.score)점")
                    .font(font(17, upTo: 34))
                    .foregroundStyle((record.isNew ? AppleStyle.yellow : AppleStyle.ink).color)
                    .accessibilityLabel(record.isNew ? "새 기록, 최고 기록 \(record.score)점" : "최고 기록 \(record.score)점")
                    .accessibilityIdentifier("apple.result.best")
            }
            if local.levels.count > 1 {
                opponents(local, result: true, compact: false)
                // 다른 게임의 결과 카드와 같은 컴퓨터 보상·미션 달성 줄이다. 이 화면은 글자를 한 줄로 줄여 그리므로 여기서만 푼다.
                MoneyResultView(mode: .versusBot(local.levels[1] ?? .normal))
                    .lineLimit(nil)
                    .minimumScaleFactor(1)
            }
            layout {
                Button(action: onReturn) {
                    Text("나가기").frame(maxWidth: .infinity, minHeight: large ? 78 : 56)
                        .background(AppleStyle.secondary.color, in: RoundedRectangle(cornerRadius: 20))
                }
                .accessibilityIdentifier("apple.leave")
                Button { onAgain?() } label: {
                    Text("다시 하기").frame(maxWidth: .infinity, minHeight: large ? 78 : 56)
                        .background(AppleStyle.primary.color, in: RoundedRectangle(cornerRadius: 20))
                }
                .accessibilityIdentifier("apple.again")
            }
            .buttonStyle(.plain)
            .font(font(19, upTo: 53))
            .padding(.top, large ? 8 : 16)
        }
        .padding(18)
        .frame(maxWidth: 348)
        .background(AppleStyle.panel.color, in: RoundedRectangle(cornerRadius: 38))
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppleStyle.veil.ignoresSafeArea())
    }

    /// 온라인 결과: 끝난 이유를 머리에 두고 순위·점수·돈(정산 전에는 "금액 확인 중")은 공통 결과 표를, 버튼은 "대기실로" 하나를 쓴다.
    private func onlineResult(_ result: AppleResult) -> some View {
        VStack(spacing: 4) {
            AppleStyle.basket.scaledToFit().frame(height: large ? 56 : 80)
                .accessibilityHidden(true)
            Text(Self.title(result))
                .font(font(21, upTo: 43))
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("apple.result.title")
            GroupResultView(presentation: result.presentation, onReturn: onReturn)
                .clipShape(RoundedRectangle(cornerRadius: 28))
        }
        .padding(14)
        .frame(maxWidth: 380, maxHeight: 640)
        .background(AppleStyle.panel.color, in: RoundedRectangle(cornerRadius: 38))
        .padding(.horizontal, 16).padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppleStyle.veil.ignoresSafeArea())
    }

    /// 온라인 결과의 끝난 이유. 2인 동점처럼 판돈을 돌려받은 판은 그 이유를 쓴다.
    static func title(_ result: AppleResult) -> String {
        if result.reason != .void, result.money?.state == .refunded { return "동점으로 판돈을 돌려받았다" }
        return switch result.reason {
        case .timeUp: "시간 끝"
        case .noMoves: "모두 막힘"
        case .opponentLeft: "상대가 나갔다"
        case .lastStanding: "상대가 모두 나갔다"
        case .iLeft: "내가 나갔다"
        case .void: "무효. 모두 판돈을 돌려받았다"
        }
    }
}
