import SwiftUI
import GameCore

struct MultiOpeningView: View {
    let presentation: MultiOpeningPresentation
    let onThrow: (Hand) -> Void
    let onChoose: (_ clockwise: Bool) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var me: MultiOpeningSeat? { presentation.seats.first(where: \.isMe) }
    private var aroundTable: [MultiOpeningSeat] {
        presentation.orderedSeats(startingAt: me?.id ?? presentation.seats.first?.id ?? 0)
    }
    private var canThrow: Bool {
        guard case .throwing = presentation.phase, let me else { return false }
        return !me.out && !me.thrown
    }
    private var message: String {
        switch presentation.phase {
        case .throwing: return canThrow ? "모두 함께 손을 낸다" : "남은 사람이 손을 낸다"
        case .reveal: return "모두의 손을 함께 펼친다"
        case .redo(.allSame): return "모두 같은 손이라 다시 낸다"
        case .redo(.allThree): return "세 손이 다 나와 다시 낸다"
        case .narrowed: return "이긴 사람끼리 다시 낸다"
        case .choosingDirection(let chooser):
            if chooser == me?.id { return "내가 차례 방향을 고른다" }
            return "\(presentation.seats.first { $0.id == chooser }?.name ?? "상대")가 차례 방향을 고른다"
        case .decided: return "이 순서로 시작한다"
        }
    }

    var body: some View {
        GeometryReader { geometry in
            // 폭이 넓어도 세로 여유가 적으면 세 줄 좌석과 두 방향 단추가 함께 들어가게 줄인다.
            let compact = typeSize.isAccessibilitySize && (geometry.size.width < 400 || geometry.size.height < 820)
            ScrollView {
                VStack(spacing: compact ? 8 : (typeSize.isAccessibilitySize ? 12 : 24)) {
                    let showsTitle = !compact && (!typeSize.isAccessibilitySize || !isChoosing)
                    VStack(spacing: 8) {
                        if showsTitle {
                            Text("가위바위보")
                                .font(.system(typeSize.isAccessibilitySize ? .headline : .title, design: .rounded, weight: .heavy))
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("multi.title")
                        }
                        if showsTitle {
                            messageText(compact: compact)
                        } else {
                            // 큰 글자에서 제목을 그리지 않을 때도 VoiceOver는 화면 이름 "가위바위보"를 안내보다 먼저 읽는다.
                            // 안내 자리를 위아래로 나눠 두 요소를 두므로 초점 틀이 좌석으로 넘치지 않고 읽는 순서도 위에서 아래다.
                            messageText(compact: compact)
                                // 가상 읽기 요소와 실제 안내가 같은 폭을 받아 작은 화면에서도 초점 틀이 밀리지 않는다.
                                .frame(maxWidth: .infinity)
                                .accessibilityRepresentation {
                                    VStack(spacing: 0) {
                                        accessibilityHeader("가위바위보", id: "multi.title")
                                        accessibilityHeader(message, id: "multi.message")
                                    }
                                }
                        }
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    table(compact: compact)
                    if canThrow { handControls }
                    if case .choosingDirection(let chooser) = presentation.phase, chooser == me?.id {
                        directionControls(chooser: chooser, compact: compact)
                    }
                    if case .decided(let order) = presentation.phase {
                        let preview = order.compactMap { id in presentation.seats.first { $0.id == id }?.name }.joined(separator: " → ")
                        Text(preview)
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(14)
                            .frame(maxWidth: .infinity)
                            .background(LobbyPalette.card, in: RoundedRectangle(cornerRadius: 24))
                            .accessibilityLabel("차례 순서, " + presentation.spokenOrder(order))
                            .accessibilityIdentifier("multi.order")
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, compact ? 8 : 16)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(theme.ink)
        .background {
            theme.table.ignoresSafeArea()
                .accessibilityIdentifier("multi.opening")
        }
        .onChange(of: presentation.phase, initial: true) { _, _ in
            if let message = presentation.announcement { AccessibilityNotification.Announcement(message).post() }
        }
    }

    private func accessibilityHeader(_ label: String, id: String) -> some View {
        Color.clear
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
    }

    private func messageText(compact: Bool) -> some View {
        Text(message)
            .font((compact ? Font.caption2 : .caption).weight(.semibold))
            .foregroundStyle(theme.inkSecondary)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("multi.message")
    }

    private func table(compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 12) {
            if aroundTable.count == 4 {
                seatRow([aroundTable[2]], compact: compact)
                seatRow([aroundTable[1], aroundTable[3]], compact: compact)
            } else if aroundTable.count == 3 {
                seatRow([aroundTable[1], aroundTable[2]], compact: compact)
            }
            if let bottom = aroundTable.first { seatRow([bottom], compact: compact) }
        }
        .background {
            RoundedRectangle(cornerRadius: 72)
                .fill(LobbyPalette.field)
                .padding(.horizontal, 36)
                .padding(.vertical, 28)
                .accessibilityHidden(true)
        }
    }

    private func seatRow(_ seats: [MultiOpeningSeat], compact: Bool) -> some View {
        HStack(spacing: 12) {
            if seats.count == 1 { Spacer(minLength: 0) }
            ForEach(seats) { seat in
                seatCard(seat, compact: compact).containerRelativeFrame(.horizontal) { width, _ in
                    (min(width, 520) - 44) / 2
                }
            }
            if seats.count == 1 { Spacer(minLength: 0) }
        }
    }

    private func visibleHand(_ seat: MultiOpeningSeat) -> Hand? {
        if case .throwing = presentation.phase { return nil }
        return seat.hand
    }

    private func ordinal(_ seat: MultiOpeningSeat) -> Int? {
        guard case .decided(let order) = presentation.phase, let index = order.firstIndex(of: seat.id) else { return nil }
        return index + 1
    }

    private func isHighlighted(_ seat: MultiOpeningSeat) -> Bool {
        switch presentation.phase {
        case .narrowed(let winners): winners.contains(seat.id)
        case .choosingDirection(let chooser): chooser == seat.id
        case .decided(let order): order.first == seat.id
        default: false
        }
    }

    private func status(_ seat: MultiOpeningSeat) -> String {
        if let number = ordinal(seat) { return ["첫 번째", "두 번째", "세 번째", "네 번째"][number - 1] }
        if case .choosingDirection(let chooser) = presentation.phase { return chooser == seat.id ? "고른다" : "기다린다" }
        if seat.out { return "빠졌다" }
        if case .narrowed(let winners) = presentation.phase, winners.contains(seat.id) { return "이겼다" }
        if case .throwing = presentation.phase { return seat.thrown ? "냈다" : "고른다" }
        return visibleHand(seat)?.title ?? "기다린다"
    }

    private func seatCard(_ seat: MultiOpeningSeat, compact: Bool) -> some View {
        let highlighted = isHighlighted(seat)
        let dimmed = seat.out && ordinal(seat) == nil && !isChoosing
        return Group {
            if typeSize.isAccessibilitySize {
                // 아바타·손 옆으로 이름과 번호를 접어 세 줄의 좌석을 화면 안에 둔다.
                HStack(spacing: compact ? 4 : 8) {
                    VStack(spacing: 4) {
                        AvatarView(style: seat.avatarStyle, photo: nil, size: compact ? 28 : 32)
                        if let number = ordinal(seat) {
                            orderBadge(number, compact: compact)
                        } else if case .throwing = presentation.phase, seat.thrown, !seat.out {
                            if compact {
                                // 좁은 좌석에서는 확인 표시로 제출 상태를 보이고 전체 뜻은 접근성 이름으로 읽힌다.
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(theme.brass)
                            } else {
                                Text("냈다").font(.caption2.weight(.semibold))
                            }
                        } else if !isChoosing {
                            MultiOpeningHandBubble(hand: visibleHand(seat), compact: compact)
                        }
                    }
                    .fixedSize(horizontal: compact, vertical: compact)
                    // 짧은 화면의 방향 고르기는 방향 단추와 같은 짧은 이름을 한 줄로 보여 좌석 세 줄과 두 단추가 함께 들어가게 한다.
                    // 번호와 난이도를 뺀 전체 이름은 좌석의 접근성 이름이 그대로 읽는다.
                    Text(compact && isChoosing ? shortName(seat)
                         : seat.name.replacingOccurrences(of: "#", with: "\n#").replacingOccurrences(of: " (", with: "\n("))
                        .font(.caption2.weight(.bold))
                        .lineLimit(compact ? 2 : nil)
                        .minimumScaleFactor(compact ? 0.75 : 1)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                }
            } else {
                regularSeatContent(seat, highlighted: highlighted)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(highlighted ? LobbyPalette.fieldDeep : LobbyPalette.card, in: RoundedRectangle(cornerRadius: 22))
        .opacity(dimmed ? 0.48 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(seatLabel(seat))
        .accessibilityIdentifier("multi.seat.\(seat.id)")
    }

    private func seatLabel(_ seat: MultiOpeningSeat) -> String {
        var parts = [seat.name]
        if let hand = visibleHand(seat) { parts.append(hand.title) }
        if !parts.contains(status(seat)) { parts.append(status(seat)) }
        return parts.joined(separator: ", ")
    }

    private func orderBadge(_ number: Int, compact: Bool = false) -> some View {
        Text("\(number)")
            .font(compact ? .system(size: 20, weight: .heavy, design: .rounded) : .system(.headline, design: .rounded, weight: .heavy))
            .foregroundStyle(theme.brassInk)
            .frame(minWidth: compact ? 28 : 38, minHeight: compact ? 28 : 38)
            .background(theme.brass, in: RoundedRectangle(cornerRadius: Concentric.inner(outer: 22, inset: 8)))
    }

    private func regularSeatContent(_ seat: MultiOpeningSeat, highlighted: Bool) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                AvatarView(style: seat.avatarStyle, photo: nil, size: 32)
                Spacer(minLength: 0)
                if let number = ordinal(seat) {
                    orderBadge(number)
                } else if !isChoosing {
                    MultiOpeningHandBubble(hand: visibleHand(seat))
                }
            }
            Text(seat.name)
                .font(.caption2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            Text(status(seat))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(highlighted ? theme.brass : theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 번호(#0042)와 컴퓨터 난이도("(보통)")를 뺀 이름.
    private func shortName(_ seat: MultiOpeningSeat) -> String {
        seat.name.components(separatedBy: "#")[0].components(separatedBy: " (")[0]
    }

    private var isChoosing: Bool {
        if case .choosingDirection = presentation.phase { return true }
        return false
    }

    private var handControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Text("손을 고른다").font(.caption.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("multi.hands.title")
                MultiOpeningClock(remainingMs: presentation.remainingMs)
            }
            HStack(spacing: 8) {
                ForEach([Hand.rock, .scissors, .paper], id: \.rawValue) { hand in
                    Button { onThrow(hand) } label: {
                        VStack(spacing: 6) {
                            Text(hand.symbol).font(.system(size: 38))
                            Text(hand.title).font(.caption.weight(.bold)).lineLimit(nil)
                        }
                        .frame(maxWidth: .infinity, minHeight: 76)
                        .brassButton(prominent: false, compact: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(hand.title)
                    .accessibilityHint("이 손을 낸다. 모두 내면 함께 펼친다")
                    .accessibilityIdentifier("multi.hand.\(hand.identifier)")
                }
            }
        }
        .padding(ConcentricCards.opening.inset)
        .background(LobbyPalette.card, in: RoundedRectangle(cornerRadius: ConcentricCards.opening.outerRadius))
    }

    private func directionControls(chooser: Int, compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 12) {
            ForEach([true, false], id: \.self) { clockwise in
                let title = clockwise ? "시계 방향" : "반시계 방향"
                let seats = presentation.orderedSeats(startingAt: chooser, clockwise: clockwise)
                let preview = seats.map(\.name).joined(separator: " → ")
                let shortNames = seats.map(shortName)
                let displayPreview = typeSize.isAccessibilitySize
                    ? shortNames.prefix(2).joined(separator: " → ") + " →\n" + shortNames.dropFirst(2).joined(separator: " → ")
                    : preview
                Button { onChoose(clockwise) } label: {
                    VStack(spacing: 6) {
                        Label(title, systemImage: clockwise ? "arrow.clockwise" : "arrow.counterclockwise")
                            .font((compact ? Font.caption2 : .subheadline).weight(.heavy))
                        Text(displayPreview).font(compact ? .system(size: 20, weight: .semibold) : .caption2.weight(.semibold))
                    }
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .brassButton(prominent: clockwise, compact: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title), \(presentation.spokenOrder(seats.map(\.id)))")
                .accessibilityHint("이 순서로 판을 시작한다")
                .accessibilityIdentifier(clockwise ? "multi.direction.clockwise" : "multi.direction.counterclockwise")
            }
        }
        .padding(ConcentricCards.opening.inset)
        .background(LobbyPalette.card, in: RoundedRectangle(cornerRadius: ConcentricCards.opening.outerRadius))
    }
}

/// 2인 시작 손과 같은 시계. 입력이 갱신될 때만 마감 시각을 다시 잡는다.
private struct MultiOpeningClock: View {
    let remainingMs: Int?
    @State private var reference = ContinuousClock.now

    var body: some View {
        // 빈 TimerRing의 onChange에서 초기화하면 콜백 자체가 붙지 않는다.
        // 처음 그릴 때부터 마감 시각을 공급하고, nil인 동안에도 갱신을 받는 틀을 둔다.
        HStack {
            TimerRing(countdown: remainingMs.map {
                OpeningSession.Countdown(deadline: reference + .milliseconds(max(0, $0)), total: OpeningTiming.standard.pick)
            })
        }
        .onChange(of: remainingMs) { _, _ in reference = .now }
    }
}

/// OpeningBubble의 상아색 말풍선과 같은 크기·꼬리. 손 공개는 모든 좌석에 같은 전환을 적용한다.
private struct MultiOpeningHandBubble: View {
    let hand: Hand?
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool {
        systemReduceMotion || ProcessInfo.processInfo.arguments.contains("-fakeMultiOpeningReduceMotion")
    }

    var body: some View {
        Text(hand?.symbol ?? "?")
            .font(.system(size: compact ? 19 : 23, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(red: 0.20, green: 0.12, blue: 0.08))
            .frame(width: compact ? 28 : 40, height: compact ? 28 : 38)
            .background(Color(red: 0.97, green: 0.94, blue: 0.85), in: RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .bottomTrailing) {
                UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: 2)
                    .fill(Color(red: 0.97, green: 0.94, blue: 0.85))
                    .frame(width: 10, height: 10).rotationEffect(.degrees(22)).offset(x: -5, y: 3)
            }
            .rotation3DEffect(.degrees(reduceMotion || hand != nil ? 0 : 360), axis: (x: 0, y: 1, z: 0))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: hand)
            .shadow(color: .black.opacity(0.22), radius: 3, y: 2)
            .accessibilityHidden(true)
    }
}

/// 화면 시험 전용. 승패 판정이나 실제 판 연결 없이 입력에 따른 표시만 바꾼다.
struct FakeMultiOpeningScreen: View {
    @State var presentation: MultiOpeningPresentation

    private var constrainedHeight: CGFloat? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-fakeMultiOpeningHeight"), arguments.count > index + 1,
              let height = Double(arguments[index + 1]), height >= 640 else { return nil }
        return CGFloat(height)
    }

    static func presentation(arguments: [String] = ProcessInfo.processInfo.arguments) -> MultiOpeningPresentation? {
        guard let flag = arguments.firstIndex(of: "-fakeMultiOpening"), arguments.count > flag + 2,
              let count = Int(arguments[flag + 1]), (3...4).contains(count) else { return nil }
        func value(_ key: String) -> String? {
            guard let index = arguments.firstIndex(of: key), arguments.count > index + 1 else { return nil }
            return arguments[index + 1]
        }
        let local = value("-fakeMultiOpeningMe").flatMap { Int($0) } ?? 0
        let chooser = value("-fakeMultiOpeningChooser").flatMap { Int($0) } ?? local
        let localState = value("-fakeMultiOpeningLocalState")
        let phase: MultiOpeningPresentation.Phase
        switch arguments[flag + 2] {
        case "throwing": phase = .throwing(round: 1)
        case "reveal": phase = .reveal(round: 1)
        case "redo": phase = .redo(count == 3 ? .allSame : .allThree)
        case "narrowed": phase = .narrowed(winners: [0, 1])
        case "direction": phase = .choosingDirection(chooser: chooser)
        case "decided": phase = .decided(order: Array(0..<count))
        default: return nil
        }
        let names = ["나#0001", "주사위#0042", "상대#0007", "컴퓨터 (보통)"]
        let seats = (0..<count).map { id in
            var hand: Hand = id < 2 ? .rock : .scissors
            if case .redo(.allSame) = phase { hand = .rock }
            if case .redo(.allThree) = phase { hand = [Hand.rock, .paper, .scissors, .rock][id] }
            let waitingLocal = id == local && localState != nil
            return MultiOpeningSeat(id: id, name: names[id], avatarStyle: id, isBot: id == 3, isMe: id == local,
                                    thrown: id != local || phase != .throwing(round: 1) || waitingLocal,
                                    hand: phase == .throwing(round: 1) && !waitingLocal ? nil : hand,
                                    out: (id == local && localState == "out") || (phase == .narrowed(winners: [0, 1]) && id > 1))
        }
        return MultiOpeningPresentation(seats: seats, phase: phase, remainingMs: 5_000)
    }

    var body: some View {
        MultiOpeningView(presentation: presentation, onThrow: { hand in
            for index in presentation.seats.indices {
                presentation.seats[index].thrown = true
                presentation.seats[index].hand = presentation.seats[index].isMe ? hand : (index < 2 ? .rock : .scissors)
            }
            presentation.remainingMs = nil
            presentation.phase = .reveal(round: 1)
        }, onChoose: { clockwise in
            guard case .choosingDirection(let chooser) = presentation.phase else { return }
            presentation.phase = .decided(order: presentation.orderedSeats(startingAt: chooser, clockwise: clockwise).map(\.id))
        })
        .frame(height: constrainedHeight)
        .clipped()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
