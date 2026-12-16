import SwiftUI
import GameCore

/// 모두 같은 판을 따로 푼다. 내 판만 그리고 상대는 아래쪽에 번호와 점수만 보인다.
struct AppleScreen: View {
    let match: AppleLocalMatch
    let onAgain: () -> Void
    let onReturn: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @State private var drag: AppleDrag?
    /// 보조 기술로 칸을 활성화해 만드는 선택. 끌기와 따로 둔다.
    @State private var pick = AppleCellPick()
    @State private var gain = 0
    @State private var entered = false
    @State private var sounds = AppleSounds()

    private var board: AppleGame.State { match.boards[0] }
    private var large: Bool { typeSize.isAccessibilitySize }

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

            VStack(spacing: 0) {
                header(width: width, compact: compact)
                    .frame(height: headerHeight)
                AppleBoard(board: board, cell: cell, selection: selection, style: style, pickStart: pick.start,
                           onActivate: activate)
                    .gesture(dragGesture(size: size))
                    .frame(maxHeight: .infinity)
                footer(total: total, style: style, compact: compact)
                    .frame(width: width, height: footerHeight, alignment: sumAlignment)
                    .opacity(match.phase == .playing ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
            .background {
                AppleStyle.landscape(sky: proxy.safeAreaInsets.top + headerHeight + gap,
                                     grass: proxy.safeAreaInsets.bottom + footerHeight + gap)
                    .ignoresSafeArea()
            }
            .allowsHitTesting(match.phase == .playing)
            .accessibilityHidden(match.phase != .playing)
            .overlay {
                if case .finished(let ending) = match.phase {
                    result(ending, compact: compact)
                }
            }
        }
        .foregroundStyle(AppleStyle.ink.color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .preference(key: LightGameSurfacePreference.self, value: true)
        .overlay {
            if !entered && !reduceMotion {
                Theme.felt.table.ignoresSafeArea().allowsHitTesting(false)
            }
        }
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { entered = true } }
        // 게임이 끝나거나(다시 하기로 새 판이 열려도) 화면을 떠나면 보조 기술 선택을 푼다.
        .onChange(of: match.phase) { pick.reset() }
        .onChange(of: match.phase, initial: true) {
            switch match.phase {
            case .ready: break
            case .playing: sounds.play(.started)
            case .finished(let ending):
                sounds.play(.finished(ending == .timeUp ? .timeUp : .noMoves,
                                      myRank: match.standings.first(where: \.isMe)?.rank, hasOpponents: match.levels.count > 1))
            }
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
            Button {
                sounds.play(.left)
                onReturn()
            } label: {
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
        return HStack(spacing: large ? 4 : 9) {
            Image(systemName: urgent ? "exclamationmark.triangle.fill" : "stopwatch")
                .font(.system(size: compact || large ? 22 : 25, weight: .bold))
                .foregroundStyle((urgent ? AppleStyle.yellow : AppleStyle.ink).color)
                .accessibilityHidden(true)
            Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                .accessibilityLabel("남은 시간 \(seconds)초")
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
            if match.phase == .playing { sounds.play(.remaining(seconds)) }
        }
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
        } else if match.levels.count > 1 {
            opponents(result: false, compact: compact)
        } else {
            AppleStyle.basket.scaledToFit()
                .frame(height: compact ? 44 : 78)
                .accessibilityHidden(true)
        }
    }

    private func opponents(result: Bool, compact: Bool) -> some View {
        let badge: CGFloat = large ? (result ? 27 : 32) : 24
        let scores = match.scores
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
                .accessibilityLabel(scoreLabel(seat))
                .accessibilityIdentifier(result ? "apple.result.row.\(seat)" : "apple.score.\(seat)")
            }
        }
    }

    private func scoreLabel(_ seat: Int) -> String {
        let label = "\(match.names[seat]) \(match.boards[seat].score)점"
        guard case .finished = match.phase, match.levels.count > 1,
              let rank = match.standings.first(where: { $0.seat == seat })?.rank else { return label }
        return "\(rank)등, \(label)"
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard match.phase == .playing,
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
        let step = pick.activate(cell, columns: board.columns, rows: board.rows, playing: match.phase == .playing)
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

    private func result(_ ending: AppleLocalMatch.Ending, compact: Bool) -> some View {
        let layout = large ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return VStack(spacing: 8) {
            AppleStyle.basket.scaledToFit().frame(height: compact && large ? 72 : 105)
                .accessibilityHidden(true)
            Text(ending == .timeUp ? "최종 점수" : "더 지울 수 없다")
                .font(font(21, upTo: 43))
                .accessibilityLabel(ending == .timeUp ? "시간이 다 됐다. 최종 점수" : "더 지울 수 없다. 최종 점수")
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("apple.result.title")
            Text("\(board.score)")
                .font(.system(size: 80, weight: .heavy, design: .rounded))
                .accessibilityLabel(scoreLabel(0))
                .accessibilityIdentifier("apple.result.row.0")
            if match.levels.count == 1, let record = match.bestRecord {
                Text(record.isNew ? "새 기록 · 최고 \(record.score)점" : "최고 기록 \(record.score)점")
                    .font(font(17, upTo: 34))
                    .foregroundStyle((record.isNew ? AppleStyle.yellow : AppleStyle.ink).color)
                    .accessibilityLabel(record.isNew ? "새 기록, 최고 기록 \(record.score)점" : "최고 기록 \(record.score)점")
                    .accessibilityIdentifier("apple.result.best")
            }
            if match.levels.count > 1 {
                opponents(result: true, compact: false)
                // 다른 게임의 결과 카드와 같은 컴퓨터 보상·미션 달성 줄이다. 이 화면은 글자를 한 줄로 줄여 그리므로 여기서만 푼다.
                MoneyResultView(mode: .versusBot(match.levels[1] ?? .normal))
                    .lineLimit(nil)
                    .minimumScaleFactor(1)
            }
            layout {
                Button(action: onReturn) {
                    Text("나가기").frame(maxWidth: .infinity, minHeight: large ? 78 : 56)
                        .background(AppleStyle.secondary.color, in: RoundedRectangle(cornerRadius: 20))
                }
                .accessibilityIdentifier("apple.leave")
                Button(action: onAgain) {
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
}
