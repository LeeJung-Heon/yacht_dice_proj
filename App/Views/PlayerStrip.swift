import SwiftUI
import YachtCore

/// 좌석별 명패. 현재 차례는 게임 강조색 배경이다. 2인 이상일 때만 보인다.
struct PlayerStrip: View {
    let session: GameSession
    /// 점수판에 보이는 좌석. nil이면 현재 차례.
    var viewedSeat: Int? = nil
    var dropped: Set<Int> = []
    var onSelect: (Int) -> Void = { _ in }

    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isNarrowScreen) private var narrowScreen
    private var isGroup: Bool { session.participants.count > 2 }

    var body: some View {
        VStack(spacing: isGroup ? 8 : 0) {
            if isGroup && typeSize.isAccessibilitySize {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 8) { seats }
            } else {
                HStack(spacing: 8) { seats }
            }
            if isGroup {
                Text("명패를 누르면 점수판을 바꾼다")
                    .font(.caption2.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("group.scoreboard.hint")
            }
        }
        .padding(.horizontal, 16)
    }

    private var seats: some View {
        ForEach(session.participants.indices, id: \.self) { index in
            let participant = session.participants[index]
            let total = session.visibleState.scorecards[index].total
            // 화면이 넘긴 빠짐과 서버가 로그에 적은 빠짐을 함께 본다.
            let isDropped = dropped.contains(index) || session.visibleState.dropped.contains(index)
            let isCurrent = session.currentSeat == index
                && session.visibleState.phase != .finished && !isDropped
            let highlighted = !isDropped && (isCurrent || session.opening?.winningSeat == index)
            let isViewed = session.currentSeat != nil && (viewedSeat ?? session.visibleState.currentPlayer) == index
            Button {
                onSelect(index)
            } label: {
                Group {
                    if isGroup && typeSize.isAccessibilitySize {
                        accessibleGroupContent(participant, index: index, total: total, dropped: isDropped)
                    } else {
                        VStack(spacing: 2) {
                            if isGroup {
                                if session.record.mode.isOnline {
                                    SeatAvatar(participant: participant, online: true, size: 24)
                                } else {
                                    AvatarView(style: index, photo: nil, size: 24)
                                }
                                if case .remote = participant, session.awayCountdown(for: index) != nil {
                                    // 네 명패의 좁은 이름 줄을 자리비움 시계가 밀지 않도록 별도 줄에 둔다.
                                    presenceIndicator(participant, index: index, isCurrent: isCurrent)
                                }
                            }
                            HStack(spacing: 4) {
                                if case .bot = participant, !isGroup { Image(systemName: "cpu.fill").font(.caption2) }
                                if case .remote = participant, !isGroup || session.awayCountdown(for: index) == nil {
                                    presenceIndicator(participant, index: index, isCurrent: isCurrent)
                                }
                                if !isGroup { SeatAvatar(participant: participant, online: session.record.mode.isOnline) }
                                Text(narrowScreen && isGroup ? participant.displayName.replacingOccurrences(of: "#", with: "\n#") : participant.displayName)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(isGroup ? nil : 1)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: isGroup)
                            }
                            SeatMoneyText(money: session.seatMoney[index], seat: index)
                            Text("\(total)")
                                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                                .monospacedDigit()
                                .contentTransition(reduceMotion ? .identity : .numericText())
                            if isDropped {
                                Text("빠짐").font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: Concentric.inner(outer: 18, inset: 6)))
                            }
                        }
                    }
                }
                .foregroundStyle(highlighted ? theme.brassInk : theme.ink)
                .fixedSize(horizontal: false, vertical: isGroup)
                .frame(maxWidth: .infinity, minHeight: isGroup ? 108 : nil)
                .padding(.horizontal, isGroup ? 6 : 0)
                .padding(.vertical, 6)
                .paperCard(padding: 0, cornerRadius: 18,
                           fill: highlighted ? theme.brass : (isGroup && isViewed ? LobbyPalette.fieldDeep : theme.leather),
                           bottom: highlighted ? theme.brassDeep : theme.cardBottom,
                           highlight: isGroup ? .clear : nil)
                // 기존 2인 명패의 점수판 선택 테두리를 유지한다. 다인 명패는 면 색으로 가른다.
                .overlay(RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(isGroup ? .clear : (isViewed ? theme.brass : theme.paperLine), lineWidth: isViewed ? 2.5 : 2))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("players.seat.\(index)")
            .safetyMenu(participant, online: session.record.mode.isOnline)
            .accessibilityLabel("\(participant.displayName), 총점 \(total)점\(isCurrent ? ", 현재 차례" : "")\(presenceLabel(for: participant, seat: index))\(isDropped ? ", 빠짐" : "")\(SeatMoneyText.reading(session.seatMoney[index]))")
            .accessibilityHint("탭하면 이 사람의 점수판을 본다")
            .accessibilityAddTraits(isViewed ? .isSelected : [])
            .clockRing(isDropped ? nil : session.turnCountdown(for: index), seat: index, ink: highlighted ? theme.brassInk : theme.ink)
            .reactionBadge(session.reactions?.badge(for: index)?.emoji, seat: index)
            .openingBubble(session.opening, seat: index)
            .opacity(isDropped ? 0.48 : 1)
            // 같은 줄의 다른 명패보다 먼저 이 좌석의 시계와 반응을 이어서 읽는다.
            .accessibilityElement(children: .contain)
        }
    }

    private func accessibleGroupContent(_ participant: Participant, index: Int, total: Int, dropped: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(spacing: 6) {
                if session.record.mode.isOnline {
                    SeatAvatar(participant: participant, online: true, size: 24)
                } else {
                    AvatarView(style: index, photo: nil, size: 24)
                }
                // 세 자리 점수가 이름의 너비를 빼앗지 않도록 작은 화면에서만 숫자 크기를 고정한다.
                Text("\(total)").font(narrowScreen ? .system(size: 22, weight: .heavy, design: .rounded) : .caption2.weight(.heavy)).monospacedDigit()
                    .accessibilityIdentifier("players.score.\(index)")
                if case .remote = participant {
                    presenceIndicator(participant, index: index, isCurrent: session.currentSeat == index && !dropped)
                }
            }
            .fixedSize(horizontal: true, vertical: true)
            VStack(spacing: 4) {
                Text(participant.displayName.replacingOccurrences(of: "#", with: "\n#").replacingOccurrences(of: " (", with: "\n("))
                    .font(.caption2.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("players.name.\(index)")
                SeatMoneyText(money: session.seatMoney[index], seat: index)
                if dropped {
                    Text("빠짐").font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: Concentric.inner(outer: 18, inset: 6)))
                }
            }
            .frame(maxWidth: .infinity)
            .layoutPriority(1)
        }
    }

    private func presenceLabel(for participant: Participant, seat: Int) -> String {
        guard case .remote = participant else { return "" }
        return (session.clock?.present[seat] ?? session.opponentPresent) ? ", 접속 중" : ", 자리 비움"
    }

    /// 큰 글자 명패에도 같은 접속 점·남은 시간을 둔다. 상태는 명패 이름과 별도 시간 요소로 읽힌다.
    private func presenceIndicator(_ participant: Participant, index: Int, isCurrent: Bool) -> some View {
        Circle()
            .fill((session.clock?.present[index] ?? session.opponentPresent) ? Color.green : theme.inkSecondary.opacity(0.5))
            .frame(width: 7, height: 7)
            .overlay(Circle().strokeBorder(isCurrent ? theme.brassInk : .clear, lineWidth: 1.5))
            .accessibilityIdentifier("players.presence.\(index)")
            .accessibilityLabel((session.clock?.present[index] ?? session.opponentPresent) ? "접속 중" : "자리 비움")
            .awayBadge(session.awayCountdown(for: index), seat: index, name: isGroup ? participant.displayName : nil)
    }
}

/// 실제 명패를 고정된 세션으로 확인한다. 판을 시작하거나 기록을 저장하지 않는다.
struct FakeGroupStripScreen: View {
    let count: Int
    @State private var session: GameSession?
    @State private var selected: Int?
    @State private var loadFailed = false

    static var countArgument: Int? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-fakeGroupStrip"), arguments.count > index + 1,
              let count = Int(arguments[index + 1]), (3...4).contains(count) else { return nil }
        return count
    }

    var body: some View {
        VStack(spacing: 24) {
            Text("남은 사람끼리 이어 간다").font(.headline).multilineTextAlignment(.center).padding(.horizontal, 16)
            if let session {
                PlayerStrip(session: session, viewedSeat: selected, dropped: [2]) { selected = $0 }
                if let selected {
                    Text("\(session.participants[selected].displayName) 점수판을 본다")
                        .font(.caption).multilineTextAlignment(.center).padding(.horizontal, 16)
                }
            } else if loadFailed {
                Text("명패를 불러오지 못했다")
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Theme.felt.ink)
        .background(Theme.felt.table.ignoresSafeArea())
        .task {
            guard session == nil else { return }
            do {
                let names = ["나#0001", "주사위#0042", "상대#0007"]
                let participants: [Participant] = names.map { .human(name: $0) } + (count == 4 ? [.bot(.normal)] : [])
                let record = MatchRecord(mode: .passAndPlay(names: names), participants: participants, log: MatchLog(playerCount: count))
                session = GameSession(driver: LocalDriver(), stage: DiceStage(library: try TrajectoryLibrary.bundled()), record: record)
            } catch { loadFailed = true }
        }
    }
}
