import SwiftUI
import GameCore

struct SeotdaTableView: View {
    let model: SeotdaTableModel
    let onAction: (SeotdaTableAction) -> Void
    let onPresented: () -> Void
    let onAgain: () -> Void
    let clock: SeotdaClockReading?
    @State private var playback: SeotdaPlayback
    @State private var openedCards: Set<HwatuCard> = []
    @State private var showingGuide = false
    @State private var confirmingLeave = false
    @State private var showingFirstOutcomes = false
    @State private var outcomePanelFrame: CGRect = .zero
    @State private var outcomeBadgeFrame: CGRect = .zero
    @State private var firstCardFrame: CGRect = .zero
    @State private var arenaFrame: CGRect = .zero
    private enum OutcomeFocus: Hashable { case card(Int), badge }
    @State private var outcomeOpener: OutcomeFocus = .badge
    @AccessibilityFocusState private var outcomeFocus: OutcomeFocus?
    @Environment(\.tableReactions) private var reactions
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private let theme = SeotdaStyle.theme

    init(model: SeotdaTableModel, onAction: @escaping (SeotdaTableAction) -> Void,
         onPresented: @escaping () -> Void = {}, onAgain: @escaping () -> Void = {}, clock: SeotdaClockReading? = nil) {
        self.clock = clock
        self.model = model; self.onAction = onAction; self.onPresented = onPresented; self.onAgain = onAgain
        _playback = State(initialValue: SeotdaPlayback(model: model, onPresented: onPresented))
    }

    private var reduced: Bool { systemReduceMotion || ProcessInfo.processInfo.arguments.contains("-seotdaReduceMotion") }
    private var large: Bool { typeSize.isAccessibilitySize }
    private var shown: SeotdaTableModel { playback.model }
    private var opponents: [SeotdaTableModel.Seat] { shown.seats.filter { $0.seat != shown.mySeat } }
    private var mine: SeotdaTableModel.Seat? { shown.seats.first { $0.seat == shown.mySeat } }
    private var myHandVisible: Bool { shown.myCards.count == 2 && shown.myCards.allSatisfy { openedCards.contains($0) } }
    private var firstOutcomeVisible: Bool {
        playback.showdown == nil && !myHandVisible && !shown.firstOutcomes.isEmpty
            && shown.myCards.first.map { openedCards.contains($0) } == true
    }

    var body: some View {
        ZStack {
            FeltBackground().accessibilityHidden(true)
            if shown.result == nil {
                VStack(spacing: 0) {
                    header
                    if large {
                        ScrollView {
                            VStack(spacing: 18) {
                                if let mine { mySeat(mine) }
                                if showingFirstOutcomes && firstOutcomeVisible {
                                    firstOutcomeList.frame(height: 440)
                                }
                                pot
                                ForEach(opponents) { seat($0) }
                                if let showdown = playback.showdown { comparison(showdown) }
                                bets
                            }.padding(12)
                        }
                    } else {
                        VStack(spacing: 10) {
                            ScrollView {
                                VStack(spacing: opponents.count == 3 && playback.showdown == nil ? 6 : 10) {
                                    ring
                                    if let showdown = playback.showdown { comparison(showdown) }
                                }.padding(.top, 6).padding(.bottom, 8)
                                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("seotda.table")) } action: { arenaFrame = $0 }
                            }
                            if let mine { mySeat(mine) }
                            bets
                        }.padding(.horizontal, 12).padding(.bottom, 10)
                    }
                }
                .accessibilityHidden(confirmingLeave && model.online != nil)
                .overlayPreferenceValue(SeotdaAnchors.self) { anchors in
                    GeometryReader { geometry in flight(anchors, geometry: geometry) }
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                .overlayPreferenceValue(SeotdaAnchors.self) { anchors in
                    GeometryReader { geometry in
                        if !large, showingFirstOutcomes, firstOutcomeVisible,
                           let mine = anchors["seat.\(shown.mySeat)"] {
                            let top = arenaFrame.maxY - geometry.frame(in: .named("seotda.table")).minY
                            let height = min(144, max(0, geometry[mine].minY - top - 8))
                            firstOutcomeList.frame(width: geometry.size.width - 24, height: height)
                                .position(x: geometry.size.width / 2, y: geometry[mine].minY - 8 - height / 2)
                        }
                    }
                }
            }
            if let result = shown.result { resultView(result) }
            if confirmingLeave, let online = model.online {
                DimmedPopup(onDismiss: { confirmingLeave = false }) {
                    VStack(spacing: 16) {
                        if let text = online.leaveText {
                            Text(text).font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("seotda.leave.cost")
                        }
                        Text("🪙 \(Won.text(online.leaveReturn))")
                            .font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("돌려받을 판 칩 \(Won.text(online.leaveReturn))")
                            .accessibilityIdentifier("seotda.leave.returned")
                        SeotdaButton(title: "나가기", id: "seotda.leave.confirm", prominent: true) {
                            confirmingLeave = false
                            onAction(.leave)
                        }
                        SeotdaButton(title: "계속", id: "seotda.leave.continue") { confirmingLeave = false }
                    }
                }
            }
        }
        .coordinateSpace(name: "seotda.table")
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .named("seotda.table")).onEnded { tap in
            if showingFirstOutcomes, !outcomePanelFrame.contains(tap.location),
               !outcomeBadgeFrame.contains(tap.location), !firstCardFrame.contains(tap.location) {
                setFirstOutcomes(false)
            }
        })
        .foregroundStyle(theme.ink).tint(theme.brass).preferredColorScheme(.dark)
        .sheet(isPresented: $showingGuide) { SeotdaGuideView(myHand: myHandVisible ? shown.myHand : nil) }
        .confirmationDialog("나가기", isPresented: Binding(get: { confirmingLeave && model.online == nil }, set: { confirmingLeave = $0 }), titleVisibility: .visible) {
            Button("나가기", role: .destructive) { onAction(.leave) }.accessibilityIdentifier("seotda.leave.confirm")
            Button("취소", role: .cancel) {}
        } message: {
            Text("진 것으로 끝나고 이어 하기가 지워진다.")
        }
        .onAppear { receive() }
        .onChange(of: model) { old, new in
            if old.handNumber != new.handNumber || !new.myCards.starts(with: old.myCards) {
                openedCards = []
                showingFirstOutcomes = false
            }
            receive()
        }
        .onChange(of: firstOutcomeVisible) { _, visible in
            if !visible { showingFirstOutcomes = false }
        }
        .onChange(of: systemReduceMotion) { _, _ in receive() }
        .onChange(of: playback.cue) { _, cue in
            if cue == .ante || cue == .rematch {
                openedCards = []
                showingFirstOutcomes = false
            }
        }
        .onDisappear { playback.cancel() }
    }

    private func receive() {
        playback.receive(model, reduced: reduced, hold: ProcessInfo.processInfo.arguments.contains("-seotdaHoldShowdown"))
    }

    private func setFirstOutcomes(_ visible: Bool) {
        withAnimation(reduced ? nil : .easeOut(duration: 0.18)) { showingFirstOutcomes = visible }
    }

    private var firstOutcomeList: some View {
        SeotdaFirstOutcomeList(outcomes: shown.firstOutcomes) {
            setFirstOutcomes(false)
            outcomeFocus = outcomeOpener
        }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("seotda.table")) } action: { outcomePanelFrame = $0 }
            .transition(.opacity)
    }

    private var header: some View {
        VStack(spacing: 4) {
            HStack {
                Button { confirmingLeave = true } label: {
                    Image(systemName: "chevron.left").font(.system(size: 20, weight: .bold)).frame(width: 44, height: 44)
                }.accessibilityLabel("나가기").accessibilityIdentifier("seotda.leave")
                Spacer(minLength: 0)
                VStack(spacing: 2) {
                    Text("섯다").font(.headline).accessibilityAddTraits(.isHeader).accessibilityIdentifier("seotda.table")
                    if !large { MatchStakeChip(game: .seotda, stake: model.online?.stake) }
                }
                Spacer(minLength: 0)
                if let reactions {
                    ReactionButton(canSend: reactions.board.canSend) { _ = reactions.send($0) }
                }
                Button("족보") { showingGuide = true }
                    .font(.headline).frame(minWidth: 44, minHeight: 44).padding(.horizontal, 8)
                    .accessibilityIdentifier("seotda.guide")
            }.padding(.horizontal, 8)
            if large { MatchStakeChip(game: .seotda, stake: model.online?.stake) }
        }
    }

    @ViewBuilder private var ring: some View {
        if opponents.count == 3 {
            seat(opponents[1]).frame(maxWidth: 170)
            if playback.showdown == nil {
                HStack(alignment: .center, spacing: 8) {
                    seat(opponents[0])
                    pot.frame(width: 92)
                    seat(opponents[2])
                }
            } else {
                pot
                HStack(alignment: .top, spacing: 30) { seat(opponents[0]); seat(opponents[2]) }
            }
        } else if opponents.count == 2 {
            HStack(alignment: .top, spacing: 16) { ForEach(opponents) { seat($0) } }
            pot.padding(.vertical, playback.showdown == nil ? 12 : 0)
        } else {
            ForEach(opponents) { seat($0).frame(maxWidth: 200) }
            pot.padding(.vertical, playback.showdown == nil ? 18 : 0)
        }
    }

    private func seat(_ seat: SeotdaTableModel.Seat) -> some View {
        VStack(spacing: large ? 6 : 4) {
            name(seat)
            chips(seat)
            publicCards(seat, width: large ? 52 : playback.showdown != nil ? (opponents.count == 3 ? 34 : 44) : 22)
            if playback.revealedSeats.contains(seat.seat), let hand = seat.hand {
                Text(hand.name).font(.caption.bold()).foregroundStyle(theme.brass)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if playback.showdown == nil { bet(seat) }
            if !seat.isAlive && playback.showdown == nil {
                Text("다이").font(.caption.bold()).accessibilityIdentifier("seotda.seat.\(seat.seat).folded")
            }
        }
        .frame(maxWidth: .infinity).padding(large ? 12 : opponents.count == 3 && playback.showdown == nil ? 6 : 8)
        .background(theme.plate, in: RoundedRectangle(cornerRadius: 26))
        .overlay { turnRing(seat) }
        .opacity(seat.isSeated ? 1 : 0.45)
        .seotdaAnchor("seat.\(seat.seat)")
    }

    private func name(_ seat: SeotdaTableModel.Seat) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: seat.isSeated ? (seat.isComputer ? "desktopcomputer" : "person.fill") : "xmark.circle")
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(seat.isTurn ? theme.brassInk : theme.inkSecondary)
                    .frame(width: large ? 28 : 24, height: large ? 28 : 24)
                    .background(seat.isTurn ? theme.brass : theme.raised, in: Circle())
                    .accessibilityHidden(true)
                SeatNameMoney(name: seat.name, money: seat.money, seat: seat.seat)
                    .font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("seotda.seat.\(seat.seat)")
                    .accessibilityLabel("\(seat.name)\(seat.isComputer ? ", 컴퓨터" : "")\(SeatMoneyText.reading(seat.money))")
                    .accessibilityValue([seat.isDealer ? "선" : "", seat.isTurn ? "차례" : "", seat.isAlive ? "살아 있음" : "다이", seat.isSeated ? "" : "일어남"].filter { !$0.isEmpty }.joined(separator: ", "))
                if let online = shown.online, !seat.isComputer {
                    let present = online.present[seat.seat] == true
                    Image(systemName: present ? "circle.fill" : "circle.slash")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(present ? theme.brass : theme.inkSecondary)
                        .accessibilityLabel(present ? "접속 중" : "자리 비움")
                        .accessibilityIdentifier("seotda.seat.\(seat.seat).present")
                }
                if seat.isDealer {
                    Text("선").font(.caption2.bold()).padding(4).background(theme.raised, in: Circle()).accessibilityHidden(true)
                }
                if playback.winner == seat.seat { Image(systemName: "crown.fill").foregroundStyle(theme.brass).accessibilityLabel("이김") }
            }
            if let away = clock?.away(seat.seat) {
                Color.clear.awayBadge(away, seat: seat.seat, name: seat.name)
            }
        }
        // 시계가 있는 이름에만 고리 안쪽 여백을 준다. 작은 화면에서는 다른 좌석의 빈 높이를 늘리지 않는다.
        .padding(clock?.turn(seat.seat) != nil || clock?.away(seat.seat) != nil ? 10 : 0)
        .clockRing(seat.isTurn && !playback.isPlaying ? clock?.turn(seat.seat) : nil, seat: seat.seat, ink: theme.brass)
        .reactionBadge(reactions?.board.badge(for: seat.seat)?.emoji, seat: seat.seat)
    }

    private func chips(_ seat: SeotdaTableModel.Seat) -> some View {
        Text(SeotdaStyle.money(seat.chips)).font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("판 칩 \(SeotdaStyle.money(seat.chips))").accessibilityIdentifier("seotda.seat.\(seat.seat).chips")
    }

    private func bet(_ seat: SeotdaTableModel.Seat) -> some View {
        Text(SeotdaStyle.money(seat.bet)).font(.caption.weight(.heavy).monospacedDigit())
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10).padding(.vertical, large ? 5 : 3)
            .background(theme.raised, in: Capsule())
            .accessibilityLabel("이번 판 베팅 \(SeotdaStyle.money(seat.bet))").accessibilityIdentifier("seotda.seat.\(seat.seat).bet")
    }

    private func turnRing(_ seat: SeotdaTableModel.Seat) -> some View {
        RoundedRectangle(cornerRadius: 26).strokeBorder(seat.isTurn && clock?.turn(seat.seat) == nil ? theme.brass : .clear, lineWidth: 2)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func publicCards(_ seat: SeotdaTableModel.Seat, width: CGFloat) -> some View {
        let revealed = playback.revealedSeats.contains(seat.seat)
        return HStack(spacing: 5) {
            ForEach(0..<max(seat.cardCount, playback.showdown?.hands[seat.seat] == nil ? 0 : 2), id: \.self) { index in
                let card = seat.revealed.flatMap { $0.indices.contains(index) ? $0[index] : nil }
                SeotdaCardFace(card: card, reveal: revealed ? 1 : 0).frame(width: width)
                    .accessibilityHidden(false).accessibilityElement(children: .ignore)
                    .accessibilityLabel(seat.seat == shown.mySeat
                        ? SeotdaStyle.myCardSpoken(revealed ? card : nil, index: index)
                        : revealed ? card?.spokenName ?? "덮인 패" : "덮인 패")
                    .accessibilityIdentifier("seotda.seat.\(seat.seat).card.\(index)")
            }
        }
        .padding(.top, 8)
        .offset(y: playback.winner == seat.seat && !reduced ? -8 : 0)
        .shadow(color: revealed && (seat.hand?.step ?? 28) <= 2 ? theme.brass.opacity(0.6) : .clear, radius: 10)
        .overlay {
            if let showdown = playback.showdown, case .win(let winner, let caught) = showdown.outcome,
               caught != nil, playback.winner == seat.seat, winner == seat.seat {
                Image(systemName: "scope").font(.system(size: 82, weight: .ultraLight)).foregroundStyle(theme.brass)
                    .scaleEffect(reduced ? 1 : playback.moving ? 1.15 : 0.75)
                    .opacity(playback.moving ? 0.3 : 0.8).accessibilityHidden(true)
            }
        }
        .opacity(seat.isAlive || revealed ? 1 : 0.45)
    }

    private var pot: some View {
        VStack(spacing: 5) {
            SeotdaChips().frame(width: 54, height: large ? 35 : 30).accessibilityHidden(true)
            Text(SeotdaStyle.money(shown.pot)).font(.title2.bold().monospacedDigit())
                .accessibilityLabel("판돈 \(SeotdaStyle.money(shown.pot))").accessibilityIdentifier("seotda.pot")
            if case .rematch = playback.cue {
                Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90").font(.title2)
                    .rotationEffect(.degrees(reduced ? 0 : playback.moving ? 180 : 0))
                    .accessibilityLabel("재경기").accessibilityIdentifier("seotda.rematch")
            }
            if case .sweep = playback.cue {
                Image(systemName: "crown.fill").foregroundStyle(theme.brass)
                    .accessibilityLabel("판돈 이동").accessibilityIdentifier("seotda.payout")
            }
        }.frame(maxWidth: .infinity).padding(.vertical, 6).seotdaAnchor("pot")
    }

    private func mySeat(_ seat: SeotdaTableModel.Seat) -> some View {
        VStack(spacing: 10) {
            let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout { name(seat); if !large { Spacer(minLength: 0) }; chips(seat); bet(seat) }
            if playback.showdown != nil {
                publicCards(seat, width: 62)
                if playback.revealedSeats.contains(seat.seat), let hand = seat.hand {
                    Text(hand.name).font(.caption.bold()).foregroundStyle(theme.brass)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                let handLayout = large ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
                handLayout {
                    HStack(spacing: 8) {
                        ForEach(0..<2, id: \.self) { index in myCard(index) }
                    }
                    VStack(spacing: 10) {
                        if firstOutcomeVisible, let first = shown.myCards.first {
                            SeotdaFirstOutcomeBadge(first: first, outcomes: shown.firstOutcomes) {
                                outcomeOpener = .badge
                                setFirstOutcomes(!showingFirstOutcomes)
                            }
                            .accessibilityFocused($outcomeFocus, equals: .badge)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("seotda.table")) } action: { outcomeBadgeFrame = $0 }
                        }
                        if myHandVisible, let hand = shown.myHand {
                            HStack(spacing: large ? 14 : 8) {
                                SeotdaOutcomeLadder(steps: [hand.step], confirmed: true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(hand.name + (hand.special == nil ? "" : " ※"))
                                    Text("\(hand.step)/\(SeotdaGuide.ladder.count)").monospacedDigit()
                                }
                                .font(.headline.bold()).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10).foregroundStyle(theme.brassInk)
                                .background(theme.brass, in: RoundedRectangle(cornerRadius: 18))
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(SeotdaStyle.myHandSpoken(hand)).accessibilityIdentifier("seotda.myHand")
                        }
                    }.frame(maxWidth: .infinity, minHeight: large ? 0 : 114)
                }
            }
        }
        .frame(maxWidth: .infinity).padding(14)
        .background(theme.paper, in: RoundedRectangle(cornerRadius: 28))
        .overlay { turnRing(seat) }.seotdaAnchor("seat.\(seat.seat)")
    }

    private func myCard(_ index: Int) -> some View {
        let card = shown.myCards.indices.contains(index) ? shown.myCards[index] : nil
        let opened = card.map { openedCards.contains($0) } ?? false
        return Button {
            if opened && index == 0 && firstOutcomeVisible {
                outcomeOpener = .card(index)
                setFirstOutcomes(!showingFirstOutcomes)
            }
            else if let card { reveal(card) }
        } label: {
            SeotdaCardFace(card: card, reveal: opened ? 1 : 0).frame(width: 60)
                .opacity(card == nil ? 0.18 : 1)
        }
        .buttonStyle(.plain).disabled(card == nil)
        .gesture(SeotdaRevealGesture(enabled: card != nil && !opened) {
            if let card { reveal(card) }
        })
        .accessibilityLabel(SeotdaStyle.myCardSpoken(opened ? card : nil, index: index))
        .accessibilityHint(opened ? (index == 0 && firstOutcomeVisible ? "가능한 족보 목록을 연다" : "") : "누르거나 끌어 펼친다")
        .accessibilityIdentifier("seotda.myCard.\(index)")
        .accessibilityFocused($outcomeFocus, equals: .card(index))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("seotda.table")) } action: {
            if index == 0 { firstCardFrame = $0 }
        }
    }

    private func reveal(_ card: HwatuCard) {
        guard !openedCards.contains(card) else { return }
        SeotdaSounds.play(.flip)
        withAnimation(reduced ? nil : .easeInOut(duration: 0.24)) { _ = openedCards.insert(card) }
        if myHandVisible, let hand = shown.myHand {
            showingFirstOutcomes = false
            AccessibilityNotification.Announcement(SeotdaStyle.myHandSpoken(hand)).post()
        } else if firstOutcomeVisible, let first = shown.myCards.first, first == card {
            AccessibilityNotification.Announcement(SeotdaFirstOutcomeBadge(first: first, outcomes: shown.firstOutcomes, onOpen: {}).spoken).post()
        }
    }

    private var bets: some View {
        VStack(spacing: 8) {
            if large {
                ForEach(model.buttons) { betButton($0) }
            } else {
                HStack(spacing: 8) { ForEach(Array(model.buttons.prefix(3))) { betButton($0) } }
                HStack(spacing: 8) { ForEach(Array(model.buttons.suffix(2))) { betButton($0) } }
            }
        }
    }

    private func betButton(_ button: SeotdaTableModel.Button) -> some View {
        Button {
            shown.myCards.forEach { reveal($0) }
            onAction(.bet(button.move))
        } label: {
            VStack(spacing: 4) {
                Text(SeotdaStyle.title(button.move)).font(.headline)
                Text(button.isEnabled ? SeotdaStyle.money(button.amount) : " ").font(.caption.weight(.bold).monospacedDigit())
                    .accessibilityHidden(!button.isEnabled)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44).padding(.vertical, 7).padding(.horizontal, 4)
            .foregroundStyle(button.isEnabled && button.move != .die ? theme.brassInk : theme.ink)
            .background(button.isEnabled && button.move != .die ? theme.brass : theme.raised, in: RoundedRectangle(cornerRadius: 18))
            .opacity(button.isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain).disabled(!button.isEnabled || playback.isPlaying)
        .accessibilityLabel(SeotdaStyle.title(button.move) + (button.isEnabled ? ", \(SeotdaStyle.money(button.amount))" : ""))
        .accessibilityIdentifier("seotda.button.\(button.move.rawValue)")
    }

    private func comparison(_ showdown: SeotdaTableModel.Showdown) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "rectangle.stack.fill").foregroundStyle(theme.brass)
                .accessibilityLabel(playback.revealedSeats.count == showdown.hands.count ? showdownAnnouncement(showdown) : "패 공개")
                .accessibilityIdentifier("seotda.showdown")
            ForEach(shown.seats.filter { playback.revealedSeats.contains($0.seat) }) { seat in
                if let hand = showdown.hands[seat.seat] {
                    let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
                    VStack(alignment: .leading, spacing: 4) {
                    layout {
                        Text("\(hand.step)").font(.caption.monospacedDigit()).foregroundStyle(theme.brass)
                        Text(seat.name).font(.caption)
                        Text(hand.name).font(.subheadline.bold())
                            .accessibilityLabel("\(seat.name), \(SeotdaStyle.spoken(hand))")
                            .accessibilityIdentifier("seotda.showdown.hand.\(seat.seat)")
                        if playback.winner == seat.seat { Image(systemName: "crown.fill").foregroundStyle(theme.brass).accessibilityHidden(true) }
                    }
                    HStack(spacing: 2) {
                        ForEach(1...28, id: \.self) { step in
                            Capsule().fill(step == hand.step ? theme.brass : theme.raised)
                                .frame(height: step == hand.step ? 10 : 4)
                        }
                    }.accessibilityHidden(true)
                    }
                }
            }
            if case .win(let seat, let caught) = showdown.outcome, caught != nil, playback.winner != nil, let hand = showdown.hands[seat] {
                Label(hand.name, systemImage: "scope").font(.headline).foregroundStyle(theme.brass)
                    .accessibilityLabel("\(hand.name) 잡기").accessibilityIdentifier("seotda.catch")
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(theme.plate, in: RoundedRectangle(cornerRadius: 24))
            .onChange(of: playback.winner) { _, winner in
                if winner != nil { AccessibilityNotification.Announcement(showdownAnnouncement(showdown)).post() }
            }
    }

    private func showdownAnnouncement(_ value: SeotdaTableModel.Showdown) -> String {
        if case .win(let seat, _) = value.outcome {
            return "\(shown.seats.first { $0.seat == seat }?.name ?? "") \(value.hands[seat]?.name ?? "")으로 이김, 판돈 \(SeotdaStyle.money(value.pot))"
        }
        return "재경기, 판돈 \(SeotdaStyle.money(value.pot))"
    }

    private func resultView(_ result: SeotdaTableModel.Result) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: result.won ? "crown.fill" : "rectangle.portrait.slash")
                    .font(.system(size: 60)).foregroundStyle(theme.brass).accessibilityHidden(true)
                if let net = result.net {
                    Text(SeotdaStyle.netMoney(net)).font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(SeotdaStyle.netSpoken(net)).accessibilityIdentifier("seotda.result.net")
                    SeotdaButton(title: "대기실로", id: "seotda.result.room", prominent: true) { onAction(.leave) }
                } else {
                    Text(result.won ? "이김" : "짐").font(.largeTitle.bold()).accessibilityIdentifier("seotda.result")
                    if result.won, let reward = result.reward {
                        if reward == 0, let limit = result.rewardLimit {
                            RewardLimitView(limit: limit, ink: theme.inkSecondary, tint: theme.brass,
                                            accessibilityPrefix: "seotda.result.rewardLimit")
                        } else {
                            Text(SeotdaStyle.money(reward)).font(.title.bold())
                                .accessibilityLabel("받은 보상 \(SeotdaStyle.money(reward))").accessibilityIdentifier("seotda.result.reward")
                        }
                    }
                    SeotdaButton(title: "한 판 더", id: "seotda.result.again", prominent: true, action: onAgain)
                    SeotdaButton(title: "나가기", id: "seotda.leave") { onAction(.leave) }
                }
            }.padding(24).padding(.top, 60)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(theme.table)
    }

    @ViewBuilder private func flight(_ anchors: [String: Anchor<CGRect>], geometry: GeometryProxy) -> some View {
        if !reduced {
            let paths: [(String, String, Bool)] = switch playback.cue {
            case .ante: shown.seats.filter(\.isSeated).map { ("seat.\($0.seat)", "pot", false) }
            case .deal(let seat): [("pot", "seat.\(seat)", true)]
            case .bet(let seat) where playback.betAmount > 0: [("seat.\(seat)", "pot", false)]
            case .sweep(let seat), .refunded(let seat, _): [("pot", "seat.\(seat)", false)]
            default: []
            }
            if case .vanished = playback.cue, let anchor = anchors["pot"] {
                let center = geometry[anchor]
                ForEach(0..<6) { index in
                    let angle = Double(index) * .pi / 3
                    SeotdaChips().frame(width: 16, height: 12)
                        .position(x: center.midX + (playback.moving ? cos(angle) * 65 : 0),
                                  y: center.midY + (playback.moving ? sin(angle) * 38 : 0))
                        .opacity(playback.moving ? 0 : 0.9)
                }
            }
            ForEach(paths.indices, id: \.self) { index in
                let path = paths[index]
                if let source = anchors[path.0], let destination = anchors[path.1] {
                let start = geometry[source], end = geometry[destination]
                Group {
                    if path.2 { HwatuCardView().frame(width: 28) }
                    else { SeotdaChips().frame(width: 42, height: 28) }
                }
                .position(x: playback.moving ? end.midX : start.midX, y: playback.moving ? end.midY : start.midY)
                .opacity(playback.moving ? 0 : 1)
                }
            }
        }
    }
}

private struct SeotdaChips: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(0..<3) { stack in
                    ForEach(0..<3) { layer in
                        Ellipse().fill(layer == 2 ? Theme.felt.brass : Theme.felt.brassDeep)
                            .frame(width: geometry.size.width * 0.48, height: geometry.size.height * 0.38)
                            .offset(x: CGFloat(stack - 1) * geometry.size.width * 0.22,
                                    y: CGFloat(2 - layer) * 3 + (stack == 1 ? -7 : 3))
                    }
                }
            }.frame(width: geometry.size.width, height: geometry.size.height)
        }
    }
}
