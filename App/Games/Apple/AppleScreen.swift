import SwiftUI
import GameCore

/// 모두 같은 판을 따로 푼다. 내 판만 그리고 상대는 아래쪽에 점수만 보인다. 기기 안 판과 온라인 판이 함께 쓰고(`AppleMatchModel`),
/// 온라인 판에서는 아래쪽 상대 줄에 이름·이모지·신고·차단을 붙이고, 카운트다운·연결 중·기다리는 중·나가기 확인·순위 결과를 더 그린다.
struct AppleScreen: View {
    let match: any AppleMatchModel
    let onReturn: () -> Void
    /// 기기 안 판의 "다시 하기". 온라인 결과는 "대기실로" 하나다.
    private let onAgain: (() -> Void)?

    @Environment(WalletStore.self) private var wallet: WalletStore?
    @Environment(\.missionResultAwards) private var awards
    @Environment(\.missionBannerBottom) private var bannerBottom
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    /// 끌고 있는 선택. 끌기가 끝나면 지우고, 끝을 받지 못하는 취소(앱이 뒤로 가거나 상태가 바뀜)에도 지운다.
    @State private var drag: AppleDrag?
    /// 보조 기술로 칸을 활성화해 만드는 선택. 끌기와 따로 둔다.
    @State private var pick = AppleCellPick()
    @State private var gain = 0
    @State private var entered = false
    /// 시작 시각을 확인하기 전에 스냅샷이 먼저 와도 사과를 미리 보여 주지 않는다.
    @State private var revealed = false
    @State private var sounds = AppleSounds()
    /// 띄운 나가기 확인. 시작 전(무효)인지 시작 뒤(판돈을 잃음)인지 띄운 때의 것을 둔다.
    @State private var leaveConfirm: LeaveKind?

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
    private var boardHidden: Bool {
        board.cells.isEmpty || match.stage == .countdown || (match.stage == .connecting && !revealed) || result?.reason == .void
    }
    private var result: AppleResult? {
        if case .finished(let result) = match.stage { result } else { nil }
    }

    var body: some View {
        let showingDialog = result != nil || leaveConfirm != nil
        GeometryReader { proxy in
            let compact = proxy.size.height < 700
            let width = max(0, proxy.size.width - (compact ? 22 : 26))
            let headerHeight: CGFloat = compact && !large ? 64 : 80
            let footerHeight: CGFloat = compact && !large ? 52 : 64
            // 점수와 시간, 하단 여백을 먼저 확보한다. 인원과 선택 상태가 바뀌어도 판은 움직이지 않는다.
            let room = proxy.size.height - headerHeight - footerHeight
            let columns = board.cells.isEmpty ? AppleGame.defaultColumns : board.columns
            let rows = board.cells.isEmpty ? AppleGame.defaultRows : board.rows
            let cell = min(width / CGFloat(columns), max(0, room - 14) / CGFloat(rows))
            let size = CGSize(width: cell * CGFloat(columns), height: cell * CGFloat(rows))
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
                        AppleStyle.cover(columns: columns, rows: rows, cell: cell)
                    } else {
                        AppleBoard(board: board, cell: cell, selection: selection, style: style, pickStart: pick.start,
                                   onActivate: activate)
                            .gesture(dragGesture(size: size))
                            .allowsHitTesting(playing)
                            .accessibilityHidden(!playing)
                    }
                }
                .overlay {
                    VStack(spacing: 12) {
                        stageNotice(cell: cell)
                        errorNotice
                    }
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
                    Group {
                        if let local {
                            localResult(result, match: local, compact: compact)
                        } else {
                            AppleOnlineResult(result: result, uids: online?.uids ?? [], compact: compact, onReturn: onReturn)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: 348)
                    .background { AppleStyle.card() }
                    .padding(.horizontal, 24)
                    .padding(.top, bannerBottom > 0 ? bannerBottom + 14 : 10)
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppleStyle.veil.ignoresSafeArea())
                } else if let leaveConfirm, let online {
                    leaveDialog(leaveConfirm, stake: online.stake, compact: compact)
                }
            }
        }
        .foregroundStyle(AppleStyle.ink.color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .preference(key: LightGameSurfacePreference.self, value: !showingDialog)
        .overlay {
            // 직전에 받은 이모지가 나가기 안내나 정산 금액을 가리지 않게 한다.
            if !showingDialog, let reactions = online?.reactions {
                ReactionOverlay(board: reactions)
            }
        }
        .overlay {
            if !entered && !reduceMotion {
                Theme.felt.table.ignoresSafeArea().allowsHitTesting(false)
            }
        }
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { entered = true } }
        // 게임이 끝나거나(다시 하기로 새 판이 열려도) 입력이 잠기거나 화면을 떠나면 끌던 선택과 보조 기술 선택을 푼다.
        .onChange(of: match.stage, initial: true) { old, new in
            drag = nil
            pick.reset()
            if old == .countdown && new == .playing { AccessibilityNotification.Announcement("시작한다").post() }
            closeOutdatedLeave()
            switch new {
            case .playing:
                revealed = true
                sounds.play(.started)
            case .waiting: revealed = true
            case .finished(let result): playFinished(result)
            case .ready, .connecting, .countdown: break
            }
        }
        .onChange(of: online?.corrections) {
            AccessibilityNotification.Announcement("서버 확인 후 내 점수 \(board.score)점").post()
        }
        .onChange(of: online?.lastError) { _, error in
            if let error { AccessibilityNotification.Announcement(error).post() }
        }
        // 무효 안내는 시작까지 여유가 남은 동안만 둔다. 상태가 바뀌지 않아도 여유에 닿으면 닫는다.
        .task(id: leaveConfirm) {
            guard leaveConfirm == .beforeStart, let wait = online?.startsIn else { return }
            try? await Task.sleep(for: .seconds(max(0, wait - AppleOnlineMatch.voidLeaveMargin)))
            if !Task.isCancelled { closeOutdatedLeave() }
        }
        // 끌던 중에 앱이 뒤로 가면 끌기의 끝이 오지 않으므로 선택을 버린다(다음 끌기가 이전 시작 칸에서 이어지지 않게 한다).
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { drag = nil }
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
        let unknown = match.stage == .connecting
        let urgent = !unknown && seconds <= 10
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
        .padding(.bottom, large || unknown ? 0 : 7)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .overlay(alignment: .bottom) {
            if !large && !unknown {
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

    @ViewBuilder
    private func stageNotice(cell: CGFloat) -> some View {
        switch match.stage {
        case .countdown:
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                let count = max(1, Int((match.startsIn ?? 0).rounded(.up)))
                AppleStyle.countdown(count, cell: cell)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(count)초 뒤 시작한다")
                    .accessibilityIdentifier("apple.countdown")
            }
        case .connecting:
            notice("연결 중", label: "연결 중이다. 입력이 잠겼다", id: "apple.connecting") {
                AppleStyle.connection(reduceMotion: reduceMotion)
            }
        case .waiting:
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let blocked = match.remaining > 0
                notice(blocked ? "기다리는 중" : "결과를 기다리는 중",
                       label: blocked ? "더 지울 수 없다. 상대를 기다리는 중이다" : "결과를 기다리는 중이다",
                       id: "apple.waiting") { AppleStyle.hourglass }
            }
        case .ready, .playing, .finished:
            EmptyView()
        }
    }

    /// 서버에 보내지 못한 일(나가기 실패 등). 누르면 닫고, 다음에 받은 지우기 응답이나 나가기 성공에도 사라진다.
    @ViewBuilder
    private var errorNotice: some View {
        if let online, let error = online.lastError {
            Button { online.dismissError() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: large ? 26 : 20, weight: .bold))
                        .foregroundStyle(AppleStyle.yellow.color)
                    Text(error).font(font(17, upTo: 30))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "xmark").font(.system(size: large ? 20 : 15, weight: .black))
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background { AppleStyle.plaque(AppleStyle.panel) }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .accessibilityLabel(error)
            .accessibilityHint("누르면 닫는다")
            .accessibilityIdentifier("apple.error")
        }
    }

    private func notice(_ title: String, label: String, id: String, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 10) {
            icon().frame(width: large ? 36 : 23, height: large ? 36 : 23)
                .foregroundStyle(AppleStyle.yellow.color)
            Text(title).font(font(21, upTo: 36))
        }
        .padding(.horizontal, 22).padding(.vertical, 14)
        .background { AppleStyle.plaque(AppleStyle.panel) }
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
        } else if let online, let reactions = online.reactions {
            AppleRivalBar(rivals: online.rivals, uids: online.uids,
                          reactions: TableReactions(board: reactions, send: online.sendReaction),
                          connecting: match.stage == .connecting, compact: compact)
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
                        .font(font(compact ? 19 : 21, upTo: result ? 32 : 40))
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
    /// 판에서 나가지 않고 화면만 닫는다(대기실의 "판으로"로 돌아온다). 시작 직전(`AppleOnlineMatch.voidLeaveMargin` 안)에는
    /// 무효 안내를 띄우지 않고, 시작한 뒤 다시 누르면 손실 확인이 뜬다.
    private func exit() {
        guard let online, !online.isFinished else {
            sounds.play(.left)
            onReturn()
            return
        }
        switch match.stage {
        case .countdown: if online.canLeaveBeforeStart { leaveConfirm = .beforeStart }
        case .playing, .waiting: leaveConfirm = .afterStart
        case .ready, .connecting, .finished: onReturn()
        }
    }

    /// 띄운 확인이 지금 상태와 맞지 않으면 닫는다: 무효 안내를 띄운 채 시작이 가까워졌거나 지났거나, 연결이 끊겼거나, 판이 끝났다.
    private func closeOutdatedLeave() {
        guard let leaveConfirm else { return }
        switch (leaveConfirm, match.stage) {
        case (.beforeStart, .countdown) where online?.canLeaveBeforeStart == true, (.afterStart, .playing), (.afterStart, .waiting): break
        default: self.leaveConfirm = nil
        }
    }

    private func confirmLeave() {
        // 누른 때에 다시 본다. 무효 안내를 보고 누른 사이에 판이 시작됐으면 나가지 않고 닫아 손실을 다시 확인하게 한다.
        closeOutdatedLeave()
        guard leaveConfirm != nil, let online else { return }
        leaveConfirm = nil
        // 서버가 받아들인 뒤에만 소리를 끈다. 실패하면 판이 이어지므로 남은 시간·결과 소리가 그대로 나야 한다.
        Task { if await online.leave() { sounds.play(.left) } }
    }

    private func leaveDialog(_ kind: LeaveKind, stake: Int, compact: Bool) -> some View {
        let before = kind == .beforeStart
        let amount = stake.formatted(.number.locale(Locale(identifier: "ko_KR")))
        let height: CGFloat = large ? (compact ? 68 : 78) : 56
        return ZStack {
            AppleStyle.veil.ignoresSafeArea().onTapGesture { leaveConfirm = nil }.accessibilityHidden(true)
            VStack(spacing: 18) {
                VStack(spacing: 6) {
                    Text(before ? "판 무효" : "−\(amount)원")
                        .font(font(31, upTo: 42)).foregroundStyle(AppleStyle.yellow.color)
                        .monospacedDigit()
                    Text(before ? "모두 판돈을 돌려받는다" : "판돈을 잃는다")
                        .font(font(18, upTo: 30))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(before ? "판 무효. 모두 판돈을 돌려받는다" : "잃을 판돈 \(amount)원. 판돈을 잃는다")
                .accessibilityIdentifier("apple.leave.notice")
                VStack(spacing: 10) {
                    Button(action: confirmLeave) {
                        AppleStyle.action("나가기", primary: true, height: height)
                    }
                    .accessibilityIdentifier("apple.leave.confirm")
                    Button { leaveConfirm = nil } label: {
                        AppleStyle.action("계속", primary: false, height: height)
                    }
                    .accessibilityIdentifier("apple.leave.continue")
                }
                .buttonStyle(.plain)
                .font(font(19, upTo: 42))
            }
            .padding(18)
            .frame(maxWidth: 348)
            .background { AppleStyle.card() }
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
        let hasOpponents = result.standings.count > 1
        switch result.reason {
        case .timeUp: sounds.play(.finished(.timeUp, myRank: myRank, hasOpponents: hasOpponents))
        case .noMoves: sounds.play(.finished(.noMoves, myRank: myRank, hasOpponents: hasOpponents))
        case .lastStanding, .opponentLeft: sounds.play(.finished(.othersLeft, myRank: myRank, hasOpponents: true))
        case .iLeft, .void: sounds.play(.left)
        }
    }

    private func localResult(_ result: AppleResult, match local: AppleLocalMatch, compact: Bool) -> some View {
        let timeUp = result.reason == .timeUp
        let solo = local.levels.count == 1
        let reward = local.wonAlone ? wallet?.lastReward : nil
        let largeAward = large && !awards.isEmpty
        let tight = compact && largeAward
        let hideBasket = (compact && large && reward != nil) || (!awards.isEmpty && (compact || large))
        let layout = large && !tight ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        let buttonHeight: CGFloat = tight ? 58 : large ? (compact ? 68 : 78) : 56
        return VStack(spacing: largeAward ? 10 : large ? 16 : 24) {
            AppleResultScroll {
                VStack(spacing: largeAward ? 4 : compact && large ? 6 : 8) {
                    if !hideBasket {
                        AppleStyle.basket.scaledToFit()
                            .frame(height: !awards.isEmpty ? 72 : compact ? (large ? 64 : 76) : 105)
                            .accessibilityHidden(true)
                    }
                    Text(timeUp ? "최종 점수" : "더 지울 수 없다")
                        .font(font(21, upTo: tight ? 30 : 40))
                        .accessibilityLabel(timeUp ? "시간이 다 됐다. 최종 점수" : "더 지울 수 없다. 최종 점수")
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("apple.result.title")
                    Text("\(board.score)")
                        .font(.system(size: largeAward ? (compact ? 55 : 65) : 80, weight: .heavy, design: .rounded))
                        .accessibilityLabel(scoreLabel(local, seat: 0))
                        .accessibilityIdentifier("apple.result.row.0")
                    if solo, let record = local.bestRecord {
                        bestRecord(record)
                    } else if !solo {
                        opponents(local, result: true, compact: false)
                        if let reward { computerReward(reward, compact: compact, tight: largeAward) }
                    }
                }
            }
            layout {
                Button(action: onReturn) {
                    AppleStyle.action("나가기", primary: false, height: buttonHeight)
                }
                .accessibilityIdentifier("apple.leave")
                Button { onAgain?() } label: {
                    AppleStyle.action("다시 하기", primary: true, height: buttonHeight)
                }
                .accessibilityIdentifier("apple.again")
            }
            .buttonStyle(.plain)
            .font(font(19, upTo: tight ? 28 : 42))
        }
    }

    private func bestRecord(_ record: AppleBestRecord) -> some View {
        HStack(spacing: 8) {
            AppleStyle.trophy.scaledToFit()
                .padding(record.isNew ? 4 : 0)
                .frame(width: large ? 36 : 29, height: large ? 36 : 29)
                .background { if record.isNew { Circle().fill(AppleStyle.panel.color) } }
            Text(record.isNew ? "새 기록 · 최고 \(record.score)점" : "최고 기록 \(record.score)점")
                .font(font(20, upTo: record.isNew ? 25 : 28)).monospacedDigit()
        }
        .padding(.horizontal, record.isNew ? 12 : 0)
        .padding(.vertical, record.isNew ? 7 : 0)
        .foregroundStyle((record.isNew ? AppleStyle.panel : AppleStyle.number).color)
        .background { if record.isNew { Capsule().fill(AppleStyle.yellow.color) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(record.isNew ? "새 기록, 최고 기록 \(record.score)점" : "최고 기록 \(record.score)점")
        .accessibilityIdentifier("apple.result.best")
    }

    private func computerReward(_ reward: BotReward, compact: Bool, tight: Bool) -> some View {
        let paid = reward.paid > 0
        let today = Won.text(reward.today)
        let cap = Won.text(reward.cap)
        let limit = "오늘 받을 수 있는 보상을 다 받았다"
        let reset = "내일 0시에 다시 채워진다"
        return VStack(spacing: tight ? 4 : 6) {
            if paid {
                Text(Won.signed(reward.paid))
                    .font(font(22, upTo: tight ? 28 : 36))
                    .foregroundStyle(AppleStyle.yellow.color)
            } else {
                Text(limit).font(font(16, upTo: compact ? 27 : 30))
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(AppleStyle.ink.color)
            }
            Text("오늘 받은 보상\(large ? "\n" : " ")\(today) / \(cap)")
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            ProgressView(value: Double(min(reward.today, reward.cap)), total: Double(max(reward.cap, 1)))
                .tint(AppleStyle.yellow.color)
                .background(AppleStyle.track.color, in: Capsule())
            if !paid { Text(reset) }
        }
        .multilineTextAlignment(.center)
        .font(font(14, upTo: tight ? 20 : compact ? 22 : 24)).monospacedDigit()
        .foregroundStyle(AppleStyle.number.color)
        .padding(.top, tight ? 0 : 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(paid ? "\(Won.text(reward.paid)) 받음. 오늘 받은 보상 \(today), 상한 \(cap)" : "\(limit). \(reset)")
        .accessibilityIdentifier("result.reward")
    }

    /// 온라인 결과의 끝난 이유. 2인 동점처럼 판돈을 돌려받은 판은 그 이유를 쓴다.
    static func title(_ result: AppleResult) -> String {
        if result.reason == .void { return "무효. 모두 판돈을 돌려받았다" }
        if result.money?.state == .refunded { return "동점으로 판돈을 돌려받았다" }
        return headline(result.reason)
    }

    static func headline(_ reason: AppleResult.Reason) -> String {
        switch reason {
        case .timeUp: "시간 끝"
        case .noMoves: "모두 막힘"
        case .opponentLeft: "상대가 나갔다"
        case .lastStanding: "상대가 모두 나갔다"
        case .iLeft: "내가 나갔다"
        case .void: "무효"
        }
    }
}
