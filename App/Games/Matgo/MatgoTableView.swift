import SwiftUI
import GameCore

/// 규칙을 판정하지 않고 공개 모형과 선택 콜백만으로 그린다.
struct MatgoTableView: View {
    private let incoming: MatgoTableModel
    private let motionSpeed: Double
    private let clock: MatgoClockReading?
    @State private var playback: MatgoPlayback
    private var model: MatgoTableModel { playback.model }
    let actions: MatgoTableActions
    /// 계약에 다시 하기 동작이 없어 판 생명주기 콜백으로 분리한다. 규칙 선택에는 쓰지 않는다.
    let onAgain: () -> Void
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.matgoReduceMotion) private var fixtureReduceMotion
    @Environment(\.tableReactions) private var reactions
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.matgoHoldEvents) private var holdEvents
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var selected: HwatuCard?
    @State private var slideStartCard: HwatuCard?
    @State private var sortByKind = false
    @State private var localChoice: MatgoLocalChoice?
    @State private var waitingForPrompt = false
    @State private var showingLeave = false
    @State private var showingGuide = false
    @State private var capturedOwner: MatgoCapturedOwner?
    @State private var capturedGroup = MatgoCapturedGroup.gwang
    @Namespace private var cardMotion

    private var reduceMotion: Bool { systemReduceMotion || fixtureReduceMotion }
    private var finished: Bool { model.result?.winner != nil }
    private var blocked: Bool { decision != nil || showingLeave || finished }
    private var covered: Bool { showingLeave || finished }
    init(model: MatgoTableModel, actions: MatgoTableActions, onAgain: @escaping () -> Void, motionSpeed: Double = 1,
         clock: MatgoClockReading? = nil, initialLeaveConfirmation: Bool = false) {
        incoming = model
        self.actions = actions
        self.onAgain = onAgain
        self.motionSpeed = motionSpeed
        self.clock = clock
        _showingLeave = State(initialValue: initialLeaveConfirmation)
        _playback = State(initialValue: MatgoPlayback(model: model, onImpact: MatgoSounds.play, onResult: { MatgoSounds.play($0, mySeat: model.mySeat) }))
    }

    private var canPlay: Bool { !playback.isPlaying && model.isMyTurn && model.prompt == .none && model.result == nil && localChoice == nil }
    private var decision: MatgoDecision? {
        guard !playback.isPlaying else { return nil }
        switch model.prompt {
        case .chooseFloor(let played, let options): return .floor(played, options)
        case .gukjin: return .gukjin
        case .chongtong(let month): return .chongtong(model.hand.map(\.card).filter { $0.month == month })
        case .goStop(_, let points, let amount, _): return .goStop(points, amount)
        case .none: break
        }
        switch localChoice {
        case .shake(let card): return .shake(card, model.hand.map(\.card).filter { $0.month == card.month })
        case .bomb(let card): return .bomb(card, model.hand.map(\.card).filter { $0.month == card.month })
        case nil: return nil
        }
    }
    private var sortedHand: [MatgoTableModel.HandCard] {
        model.hand.sorted {
            if sortByKind, rank($0.card) != rank($1.card) { return rank($0.card) < rank($1.card) }
            return $0.id < $1.id
        }
    }
    private var highlightedFloor: [MatgoTableModel.FloorSlot] {
        model.floor.map { slot in
            var slot = slot
            slot.isTarget = slot.isTarget || (canPlay && selected?.month == slot.month)
            return slot
        }
    }

    var body: some View {
        ZStack {
            FeltBackground().accessibilityHidden(true)
            VStack(spacing: 0) {
                if typeSize.isAccessibilitySize {
                    ScrollView { tableContent(floorHeight: 386) }
                        .scrollBounceBehavior(.basedOnSize)
                } else {
                    GeometryReader { geometry in
                        // 들린 손패의 위쪽 여백까지 확보해 먹은 패 줄과 닿지 않게 한다.
                        tableContent(floorHeight: min(386, max(300, geometry.size.height - 258)))
                    }
                }
                controls.allowsHitTesting(!blocked)
            }
            .environment(\.matgoMovingCards, playback.hiddenCards)
            .accessibilityElement(children: .contain).accessibilityHidden(blocked)
            MatgoEventView(current: playback.badge)
                .accessibilityHidden(blocked)
            if let result = model.result, let winner = result.winner {
                MatgoResultView(result: result, winnerName: winner == model.mySeat ? model.me.name : model.opponent.name,
                                winnerGoCount: winner == model.mySeat ? model.me.goCount : model.opponent.goCount,
                                onAgain: onAgain, onLeave: actions.leave)
            } else if showingLeave {
                MatgoLeaveView(stay: { showingLeave = false }, leave: actions.leave, leavePenalty: model.online?.leavePenalty)
            } else if let decision {
                MatgoPromptView(decision: decision, actions: actions, onAnswer: {
                    if localChoice != nil { localChoice = nil; selected = nil }
                    else { waitingForPrompt = true }
                }, waiting: waitingForPrompt)
            }
        }
        // 보인 패가 있으면 손패를 둘째 줄에 두어 명패와 족보를 가리지 않는다. 물음 창 밖에서도 안내는 누를 수 있다.
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    if !typeSize.isAccessibilitySize {
                        player(model.opponent, mine: false)
                            .opacity(blocked ? 0.38 : 1).accessibilityHidden(blocked)
                        if model.opponentShown.isEmpty {
                            opponentHand.frame(width: 64)
                                .opacity(blocked ? 0.38 : 1).accessibilityHidden(blocked)
                        }
                    } else {
                        Spacer(minLength: 0)
                    }
                    if let reactions {
                        ReactionButton(canSend: reactions.board.canSend) { _ = reactions.send($0) }
                            .disabled(blocked).accessibilityHidden(blocked)
                    }
                    Button { showingGuide = true } label: {
                        Text("족보").font(.subheadline.weight(.heavy))
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .foregroundStyle(Theme.felt.ink)
                            .background(Theme.felt.plate, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain).accessibilityLabel("족보와 규칙").accessibilityIdentifier("matgo.guide")
                }
                MatchStakeChip(game: .matgo, stake: model.online?.pointValue)
                    .accessibilityHidden(blocked)
                if !typeSize.isAccessibilitySize && !model.opponentShown.isEmpty {
                    opponentHand.fixedSize()
                        .opacity(blocked ? 0.38 : 1).accessibilityHidden(blocked)
                }
            }
            .padding(.horizontal, 12).padding(.top, 6).background(Theme.felt.table)
        }
        // 물음 창과 족보를 같은 접근성 모달에 두고, 판 입력은 기존 차단을 따른다.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(decision != nil && !showingLeave && !finished ? .isModal : [])
        .sheet(isPresented: $showingGuide) {
            MatgoGuideView(online: model.online != nil, secondsLeft: { clock?.turn(model.mySeat) })
        }
        .sheet(item: $capturedOwner) { owner in
            MatgoCapturedSheet(player: owner == .me ? model.me : model.opponent,
                               opponentCaptured: owner == .me ? model.opponent.captured : model.me.captured, owner: owner, group: $capturedGroup,
                               online: model.online != nil, secondsLeft: { clock?.turn(model.mySeat) })
        }
        .environment(\.theme, MatgoStyle.theme)
        .overlayPreferenceValue(MatgoAnchors.self) { anchors in
            GeometryReader { geometry in
                ForEach(playback.flights) { flight in
                    let source = anchors[flight.source] ?? anchors[flight.fallback]
                    let destination = anchors[flight.destination]
                    if let source, let destination {
                        let from = geometry[source]
                        let bounds = geometry[destination]
                        let to = flight.destination.hasPrefix("pile.")
                            ? CGRect(x: bounds.minX + 3, y: bounds.minY + 3, width: 24, height: 24 * 144 / 92)
                            : bounds
                        MatgoFlightFace(card: flight.card, reveal: !flight.flips || playback.faceUp ? 1 : 0)
                            .frame(width: playback.landed ? to.width : max(24, min(68, from.width)))
                            .position(x: playback.landed ? to.midX : from.midX,
                                      y: playback.landed ? to.midY : from.midY)
                            .accessibilityLabel(flight.card.spokenName)
                            .accessibilityIdentifier("matgo.flight.\(flight.id)")
                    }
                }
            }
            .transformPreference(MatgoAnchors.self) { $0 = [:] }
            .environment(\.theme, MatgoStyle.theme)
            .environment(\.matgoMovingCards, [])
            .allowsHitTesting(false)
        }
        .onAppear { playback.receive(incoming, reduced: reduceMotion, hold: holdEvents, speed: motionSpeed) }
        .onChange(of: incoming) { _, target in playback.receive(target, reduced: reduceMotion, hold: holdEvents, speed: motionSpeed) }
        .onDisappear { playback.cancel() }
        .onChange(of: model.hand) { _, hand in
            if !hand.contains(where: { $0.card == selected }) { selected = nil }
            localChoice = nil
        }
        .onChange(of: model.isMyTurn) { _, _ in selected = nil; localChoice = nil }
        .onChange(of: model.prompt) { _, _ in selected = nil; localChoice = nil; waitingForPrompt = false }
    }

    private func tableContent(floorHeight: CGFloat) -> some View {
        VStack(spacing: 6) {
            if typeSize.isAccessibilitySize {
                player(model.opponent, mine: false)
                opponentHand
            }
            capturedRow(.opponent).allowsHitTesting(!blocked)
            MatgoFloorRing(slots: highlightedFloor,
                           deckCount: max(0, model.deckCount - playback.flights.filter { $0.source == "deck" }.count), motion: cardMotion,
                           reduceMotion: reduceMotion,
                           height: floorHeight)
            capturedRow(.me).allowsHitTesting(!blocked)
            hand.allowsHitTesting(!blocked)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private func capturedRow(_ owner: MatgoCapturedOwner) -> some View {
        let player = owner == .me ? model.me : model.opponent
        return MatgoCapturedRow(captured: player.captured, owner: player.name, prefix: owner.rawValue, motion: cardMotion) { group in
            capturedGroup = group
            capturedOwner = owner
        }
    }

    private var opponentHand: some View {
        HStack(spacing: 4) {
            HStack(spacing: model.opponentShown.isEmpty ? -7 : -4) {
                ForEach(0..<max(0, model.opponentHandCount), id: \.self) { _ in
                    MatgoCardFace().frame(width: model.opponentShown.isEmpty ? (typeSize.isAccessibilitySize ? 16 : 12) : 8)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(model.opponent.name) 손패 \(model.opponentHandCount)장")
            .accessibilityIdentifier("matgo.opponent.hand")
            .matgoAnchor("opponentHand")
            if !model.opponentShown.isEmpty {
                HStack(spacing: 2) {
                    ForEach(model.opponentShown) { card in
                        MatgoCardFace(card: card).frame(width: 16)
                            .accessibilityIdentifier("matgo.opponent.shown.\(card.id)")
                    }
                }
            }
        }
    }

    private func player(_ player: MatgoTableModel.Player, mine: Bool) -> some View {
        let seat = mine ? model.mySeat : 1 - model.mySeat
        let ink = player.isTurn ? MatgoStyle.theme.brassInk : Theme.felt.ink
        let stackedMoney = model.online != nil && typeSize.isAccessibilitySize
        let stackedTotals = typeSize.isAccessibilitySize && (!model.opponentShown.isEmpty || player.name.count > 6)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 10) {
                AvatarView(style: player.avatarStyle, photo: nil, size: 32)
                if let online = model.online, !mine {
                    Image(systemName: online.opponentPresent ? "circle.fill" : "circle")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(online.opponentPresent ? Theme.felt.success : ink)
                        .accessibilityHidden(true)
                        .awayBadge(clock?.away(seat), seat: seat, name: player.name)
                }
                if player.isTurn { Image(systemName: "arrowtriangle.right.fill").font(.caption).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.name).font(.headline).lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: stackedTotals)
                    if model.online != nil, let money = player.money, !stackedMoney {
                        Text("🪙 \(Won.text(money))").font(.caption)
                            .accessibilityLabel("보유금 \(Won.text(money))")
                    }
                }
                if !stackedTotals {
                    Spacer(minLength: 4)
                    playerTotals(player)
                }
            }
            if model.online != nil, let money = player.money, stackedMoney {
                Text("🪙 \(Won.text(money))").font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("보유금 \(Won.text(money))")
            }
            if stackedTotals {
                // 큰 글자의 이름이 점수와 배수에 밀리지 않도록 줄을 나눈다.
                HStack { Spacer(minLength: 0); playerTotals(player) }
            }
        }
        .padding(typeSize.isAccessibilitySize ? 10 : 6)
        .foregroundStyle(player.isTurn ? MatgoStyle.theme.brassInk : Theme.felt.ink)
        .background(player.isTurn ? MatgoStyle.theme.brass : Theme.felt.plate,
                    in: RoundedRectangle(cornerRadius: model.online == nil ? 22 : 18))
        .accessibilityElement(children: .combine)
        .accessibilityValue((player.isTurn ? "차례" : "기다림") + (model.online.map { ", " + ($0.opponentPresent ? "접속 중" : "자리 비움") } ?? ""))
        .accessibilityIdentifier(mine ? "matgo.me" : "matgo.opponent")
        .clockRing(clock?.turn(seat), seat: seat, ink: ink)
        .reactionBadge(reactions?.board.badge(for: seat)?.emoji, seat: seat)
        .dynamicTypeSize(...(player.name.count > 6 ? .accessibility1 : .accessibility5))
    }

    private func playerTotals(_ player: MatgoTableModel.Player) -> some View {
        HStack(spacing: 10) {
            if player.goCount > 0 { Text("\(player.goCount)고").font(.caption.bold()) }
            if player.shakes > 0 { Text("×\(Int(pow(2.0, Double(min(player.shakes, 10)))))").font(.caption.bold()) }
            Text("\(player.score)점").font(.title3.bold()).fixedSize()
        }
    }

    private var hand: some View {
        HStack(alignment: .center, spacing: 4) {
            if model.drawOnlyTurns > 0 {
                MatgoButton(title: "뒤집기", id: "matgo.draw", prominent: true, action: actions.drawOnly)
                    .disabled(!canPlay).accessibilityHint("더미에서 한 장 뒤집는다")
            } else {
                fan(sortedHand).matgoAnchor("hand")
            }
            VStack(spacing: 4) {
                sortButton("월", byKind: false)
                sortButton("종", byKind: true)
                if model.me.shakes > 0 {
                    Text("×\(Int(pow(2.0, Double(min(model.me.shakes, 10)))))")
                        .font(.caption.bold()).foregroundStyle(MatgoStyle.theme.brass)
                        .accessibilityLabel("흔들기와 폭탄 \(model.me.shakes)회")
                }
            }
        }
        .frame(height: 148)
        .compositingGroup()
        .opacity(model.isMyTurn ? 1 : 0.45)
    }

    private func sortButton(_ title: String, byKind: Bool) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { sortByKind = byKind }
        } label: {
            Text(title).font(.body.bold()).frame(minWidth: 44, minHeight: 44)
                .foregroundStyle(sortByKind == byKind ? MatgoStyle.theme.brassInk : Theme.felt.ink)
                .background(sortByKind == byKind ? MatgoStyle.theme.brass : Theme.felt.raised,
                            in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(playback.isPlaying)
        .accessibilityLabel(byKind ? "종류 순으로 정렬" : "월 순으로 정렬")
        .accessibilityValue(sortByKind == byKind ? "선택됨" : "선택 안 됨")
        .accessibilityIdentifier(byKind ? "matgo.sort.kind" : "matgo.sort.month")
    }

    private func fan(_ cards: [MatgoTableModel.HandCard]) -> some View {
        GeometryReader { geometry in
            let edge: CGFloat = 56
            let step = max(0, geometry.size.width - edge * 2) / CGFloat(max(1, cards.count - 1))
            let raisedSize = CGSize(width: 82, height: 76 * 144 / 92 + 6)
            let raisedY: CGFloat = 64
            let raisedBounds = cards.firstIndex { $0.card == selected }.map { index in
                let center = cards.count == 1 ? geometry.size.width / 2 : edge + CGFloat(index) * step
                return CGRect(x: center - raisedSize.width / 2, y: raisedY - raisedSize.height / 2,
                              width: raisedSize.width, height: raisedSize.height)
            }
            ZStack(alignment: .topLeading) {
                ForEach(Array(cards.enumerated()), id: \.element.id) { index, handCard in
                    let fraction = cards.count < 2 ? 0 : Double(index) / Double(cards.count - 1) * 2 - 1
                    let raised = selected == handCard.card
                    MatgoCardFace(card: handCard.card)
                        .frame(width: raised ? 76 : 68)
                        .padding(3)
                        .background(raised ? MatgoStyle.theme.brass : (handCard.matchesFloor && canPlay ? Theme.felt.inkSecondary : .clear),
                                    in: RoundedRectangle(cornerRadius: 8))
                        .overlay(alignment: .topLeading) {
                            if handCard.matchesFloor && canPlay {
                                Image(systemName: "circle.fill").font(.system(size: 7))
                                    .foregroundStyle(MatgoStyle.theme.brassInk).padding(6)
                            }
                        }
                        .rotationEffect(.degrees(raised ? 0 : fraction * 15), anchor: UnitPoint(x: 0.5, y: 0.82))
                        .position(x: cards.count == 1 ? geometry.size.width / 2 : edge + CGFloat(index) * step,
                                  y: raised ? raisedY : 78 + abs(fraction) * 4.8)
                        .zIndex(raised ? 100 : Double(index))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                // 들리지 않은 패는 각자의 칸으로 고르고, 들린 패는 보이는 그림 전체로 누른다.
                // 결과·나가기 창이 덮으면 투명한 누름 영역이 창 단추의 접근성 적중을 가로채므로 만들지 않는다.
                if !covered { ForEach(Array(cards.enumerated()), id: \.element.id) { index, handCard in
                    let raised = selected == handCard.card
                    let left = index == 0 ? 0 : edge + (CGFloat(index) - 0.5) * step
                    let right = index == cards.count - 1 ? geometry.size.width : edge + (CGFloat(index) + 0.5) * step
                    let center = cards.count == 1 ? geometry.size.width / 2 : edge + CGFloat(index) * step
                    Button {
                        guard canPlay else { return }
                        if selected == handCard.card { submit(handCard) }
                        else { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { selected = handCard.card } }
                    } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(width: raised ? raisedSize.width : max(1, right - left), height: raised ? raisedSize.height : 120)
                    .position(x: raised ? center : (left + right) / 2, y: raised ? raisedY : 82)
                    .disabled(!canPlay)
                    .accessibilityLabel(handCard.card.spokenName)
                    .accessibilityValue(selected == handCard.card ? "들어 올림" : (handCard.matchesFloor ? "짝 있음" : "들어 올리지 않음"))
                    .accessibilityHint(selected == handCard.card ? "한 번 더 누르면 낸다" : "누르면 들어 올린다")
                    .accessibilityIdentifier("matgo.hand.\(handCard.id)")
                    .accessibilitySortPriority(Double(cards.count - index))
                    .zIndex(raised ? 201 : 200)
                } }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(
                MatgoHandSlideGesture(enabled: canPlay && !blocked && !voiceOver, began: { location in
                    slideStartCard = raisedBounds?.contains(location) == true ? selected : nil
                }) { location in
                    guard !cards.isEmpty else { return }
                    // 이미 들린 패 안에서 시작해 같은 그림 안에서 떼면 그 패를 유지한다.
                    if let origin = slideStartCard, origin == selected, raisedBounds?.contains(location) == true { return }
                    slideStartCard = nil
                    let index = step > 0 ? Int(((location.x - edge) / step).rounded()) : 0
                    let card = cards[min(cards.count - 1, max(0, index))].card
                    guard selected != card else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) { selected = card }
                    Haptics.shared.play(.selection)
                }
            )
        }
    }

    private var controls: some View {
        VStack(spacing: 4) {
            if typeSize.isAccessibilitySize {
                identity
                statistics
            } else {
                HStack(spacing: 8) { identity; statistics }
            }
            MatgoButton(title: "내기", id: "matgo.play", prominent: true, compact: !typeSize.isAccessibilitySize) {
                if let handCard = model.hand.first(where: { $0.card == selected }) { submit(handCard) }
            }
            .disabled(!canPlay || selected == nil || model.drawOnlyTurns > 0)
            .accessibilityHidden(blocked)
        }
        .foregroundStyle(Theme.felt.ink).padding(.horizontal, 12).padding(.vertical, typeSize.isAccessibilitySize ? 8 : 4)
        .background(Theme.felt.table)
    }

    private var identity: some View {
        HStack(spacing: 8) {
            Button { showingLeave = true } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .accessibilityLabel("뒤로").accessibilityIdentifier("matgo.back")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if model.isMyTurn { Image(systemName: "arrowtriangle.right.fill").font(.caption).accessibilityHidden(true) }
                    Text(model.me.name).font(.headline).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(model.isMyTurn ? MatgoStyle.theme.brass : Theme.felt.ink)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(model.me.name), \(model.isMyTurn ? "내 차례" : "기다림")")
                if model.online != nil, let money = model.me.money {
                    Text("🪙 \(Won.text(money))").font(.caption).lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityLabel("보유금 \(Won.text(money))")
                }
                if let away = clock?.away(model.mySeat) {
                    Color.clear.awayBadge(away, seat: model.mySeat, name: model.me.name)
                }
            }
            .padding(model.online == nil ? 0 : 8)
            .background(model.online == nil ? Color.clear : Theme.felt.plate, in: RoundedRectangle(cornerRadius: 18))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("matgo.me")
            .clockRing(clock?.turn(model.mySeat), seat: model.mySeat, ink: Theme.felt.ink)
            .reactionBadge(reactions?.board.badge(for: model.mySeat)?.emoji, seat: model.mySeat)
            .dynamicTypeSize(...(model.me.name.count > 6 ? .accessibility1 : .accessibility5))
            Spacer(minLength: 0)
        }
    }

    private var statistics: some View {
        HStack(spacing: 8) {
            if clock == nil, let seconds = model.secondsLeft {
                Text("\(seconds)초").font(.body.monospacedDigit()).accessibilityLabel("\(seconds)초 남음")
            }
            Spacer(minLength: 0)
            if model.me.goCount > 0 { Text("\(model.me.goCount)고").font(.caption.bold()) }
            Text("\(model.me.score)점").font(.title3.bold()).fixedSize().accessibilityIdentifier("matgo.score")
            if model.nagariMultiplier > 1 {
                Text("×\(model.nagariMultiplier)").font(.caption.bold()).accessibilityLabel("나가리 \(model.nagariMultiplier)배")
            }
        }
    }

    private func submit(_ handCard: MatgoTableModel.HandCard) {
        guard canPlay else { return }
        if handCard.canBomb { localChoice = .bomb(handCard.card); return }
        if handCard.canShake { localChoice = .shake(handCard.card); return }
        actions.play(handCard.card, false)
        selected = nil
    }

    private func rank(_ card: HwatuCard) -> Int {
        switch card.kind { case .gwang: 0; case .yeol: 1; case .tti: 2; case .ssangpi: 3; case .pi: 4 }
    }
}

struct MatgoFloorRing: View {
    let slots: [MatgoTableModel.FloorSlot]
    let deckCount: Int
    let motion: Namespace.ID
    let reduceMotion: Bool
    @State private var cycle = MatgoFloorCycle()
    private var cardsByMonth: [Int: [HwatuCard]] {
        Dictionary(uniqueKeysWithValues: slots.map { ($0.month, $0.cards) })
    }
    var height: CGFloat = 290

    var body: some View {
        GeometryReader { geometry in
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
            let cardWidth: CGFloat = slots.count > 8 ? (geometry.size.width < 360 ? 42 : 45) : (geometry.size.width < 360 ? 60 : 64)
            let radiusX = (geometry.size.width - 80) / 2
            // 열두 자리에서도 손패 여백 때문에 옆자리 패가 겹치지 않도록 실제 패 높이로 여백을 잡는다.
            let verticalInset = slots.count > 8 ? cardWidth * 144 / 92 + 12 : 100
            let radiusY = (geometry.size.height - verticalInset) / 2
            ZStack {
                ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                    let angle = -Double.pi / 2 + Double(index) * 2 * .pi / Double(max(1, slots.count))
                    let ordered = cycle.order(slot.cards, month: slot.month)
                    ZStack {
                        ForEach(Array(slot.cards.enumerated()), id: \.element.id) { index, card in
                            let layer = ordered.firstIndex(of: card) ?? index
                            // 동작 줄이기에서는 좌표와 그리기 순서를 고정하고 투명도만 바꾼다.
                            let offset = reduceMotion ? max(0, slot.cards.count - 1) : layer
                            MatgoCardFace(card: card).frame(width: cardWidth)
                                .offset(x: CGFloat(offset) * 4, y: CGFloat(offset) * -3)
                                .opacity(!reduceMotion || card == ordered.last ? 1 : 0)
                                .zIndex(Double(reduceMotion ? index : layer))
                        }
                    }
                    .animation(reduceMotion ? .easeInOut(duration: 0.45) : .easeInOut(duration: 0.28), value: ordered)
                    .frame(width: cardWidth, height: cardWidth * 144 / 92)
                    .matgoAnchor("floor.\(slot.month)")
                    .background(slot.isTarget ? MatgoStyle.theme.brass.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(alignment: .bottomTrailing) {
                        if slot.isPpeok { Image(systemName: "3.circle.fill").foregroundStyle(MatgoStyle.theme.brass) }
                        else if slot.cards.count > 1 {
                            Text("\(slot.cards.count)").font(.caption2.bold()).padding(4)
                                .foregroundStyle(Theme.felt.ink).background(Theme.felt.raised, in: Circle())
                        } else if slot.isTarget { Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(Theme.felt.ink) }
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                        let delta = value.translation
                        guard abs(delta.width) >= 20, abs(delta.width) > abs(delta.height) * 1.5 else { return }
                        advance(slot, by: delta.width < 0 ? 1 : -1)
                    }, including: slot.cards.count > 1 ? .all : .none)
                    .position(x: center.x + cos(angle) * radiusX, y: center.y + sin(angle) * radiusY)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(slot.month)월, \(slot.cards.map(\.spokenName).joined(separator: ", "))\(slot.isPpeok ? ", 뻑" : "")")
                    .accessibilityValue(ordered.last?.spokenName ?? "")
                    .accessibilityHint(slot.cards.count > 1 ? "좌우로 쓸어 겹친 패를 넘긴다" : "")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: advance(slot, by: 1)
                        case .decrement: advance(slot, by: -1)
                        @unknown default: break
                        }
                    }
                    .accessibilityIdentifier("matgo.floor.\(slot.month)")
                    .accessibilityHidden(slot.cards.isEmpty)
                }
                ZStack {
                    ForEach(0..<min(3, max(0, deckCount)), id: \.self) { layer in
                        HwatuCardView(card: nil).frame(width: 56, height: 56 * 144 / 92)
                            .offset(x: CGFloat(layer - 1) * 3, y: CGFloat(1 - layer) * 3)
                            .accessibilityIdentifier("matgo.deck.back.\(layer)")
                    }
                    Text("\(deckCount)").font(.body.bold()).padding(6)
                        .foregroundStyle(Theme.felt.table).background(Theme.felt.ivory, in: RoundedRectangle(cornerRadius: 10))
                }
                // 마지막 패가 떠난 뒤에도 출발 자리를 보존해 뒤집기 동작을 마친다.
                .frame(width: 62, height: 94)
                .matgoAnchor("deck")
                .position(center)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(deckCount == 0 ? "빈 더미, 0장" : "더미 \(deckCount)장")
                .accessibilityIdentifier("matgo.deck")
            }
        }
        .frame(height: height)
        .onChange(of: cardsByMonth, initial: true) { _, cards in cycle.sync(cards) }
    }

    private func advance(_ slot: MatgoTableModel.FloorSlot, by step: Int) {
        guard slot.cards.count > 1 else { return }
        cycle.sync(cardsByMonth)
        cycle.advance(month: slot.month, by: step)
        Haptics.shared.play(.selection)
    }
}

struct MatgoCapturedRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let captured: MatgoTableModel.Captured
    let owner: String
    let prefix: String
    let motion: Namespace.ID
    let onSelect: (MatgoCapturedGroup) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(MatgoCapturedGroup.allCases) { group in
                let cards = group.cards(in: captured)
                Button { onSelect(group) } label: {
                    pile(cards, name: group.title, count: group == .pi ? captured.piCount : cards.count, index: group.id)
                }
                .buttonStyle(.plain)
                .accessibilityHint("자세히 보기")
                .accessibilityIdentifier("matgo.captured.\(prefix).\(group.id)")
            }
        }
    }

    private func pile(_ cards: [HwatuCard], name: String, count: Int, index: Int) -> some View {
        ZStack(alignment: .bottomTrailing) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { offset, card in
                        MatgoCardFace(card: card, asPi: card.isGukjin && captured.gukjinAsPi)
                            .frame(width: 25)
                            .accessibilityIdentifier("matgo.capturedCard.\(prefix).\(index).\(card.id)")
                            .offset(x: CGFloat(offset) * min(5, max(0, geometry.size.width - 25) / CGFloat(max(1, cards.count - 1))))
                    }
                    if cards.isEmpty {
                        RoundedRectangle(cornerRadius: 4).fill(Theme.felt.table).frame(width: 25, height: 39)
                    }
                }
            }
            .frame(height: 38)
            Text("\(count)").font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 5).padding(.vertical, 3)
                .foregroundStyle(Theme.felt.ink).background(Theme.felt.raised, in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(typeSize.isAccessibilitySize ? 7 : 3).frame(maxWidth: .infinity)
        .background(Theme.felt.paper, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .topTrailing) {
            if hasSet(index) { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(MatgoStyle.theme.brass).padding(4) }
            else if cards.isEmpty {
                Image(systemName: ["sun.max", "bird", "bookmark", "leaf"][index])
                    .font(.system(size: 12)).foregroundStyle(Theme.felt.inkSecondary).padding(5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(owner), \(name) \(count)\(index == 3 ? "피" : "장"), \(cards.map { $0.spokenName + ($0.isGukjin && captured.gukjinAsPi ? " 쌍피로 씀" : "") }.joined(separator: ", "))\(setNames(index))")
        .matgoAnchor("pile.\(prefix).\(index)")
    }

    private func hasSet(_ index: Int) -> Bool {
        index == 1 ? captured.sets.contains(.godori) : index == 2 && captured.sets.contains { $0 != .godori }
    }

    private func setNames(_ index: Int) -> String {
        let sets = captured.sets.filter { index == 1 ? $0 == .godori : index == 2 && $0 != .godori }
        return sets.map { item in
            switch item { case .hongdan: ", 홍단"; case .cheongdan: ", 청단"; case .chodan: ", 초단"; case .godori: ", 고도리" }
        }.joined()
    }
}
