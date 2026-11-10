import SwiftUI
import GameCore

/// 숨긴 두 묶음도 실제 패로 배정하므로 각 장면의 48장을 검산할 수 있다.
struct MatgoFixtureDeal {
    var model: MatgoTableModel
    var opponentCards: [HwatuCard]
    var deck: [HwatuCard]

    var allCards: [HwatuCard] {
        model.hand.map(\.card) + model.floor.flatMap(\.cards)
            + capturedCards(model.me.captured) + capturedCards(model.opponent.captured) + opponentCards + deck
    }

    private func capturedCards(_ captured: MatgoTableModel.Captured) -> [HwatuCard] {
        captured.gwang + captured.yeol + captured.tti + captured.pi
    }
}

enum MatgoFixtureScene: String, CaseIterable {
    case myTurn = "my-turn", opponentTurn = "opponent-turn", floor12 = "floor-12", drawOnly = "draw-only"
    case chooseFloor = "choose-floor", shake, bomb, gukjin, chongtong, goStop = "go-stop"
    case events, eventPpeok = "event-ppeok", eventTtadak = "event-ttadak", eventSseul = "event-sseul"
    case eventShake = "event-shake", eventBomb = "event-bomb", eventGo = "event-go", eventPi = "event-pi"
    case win, winFactors = "win-factors", lose, nagari, menu, motionOpponent = "motion-opponent"
    case onlineMyTurn = "online-my-turn", onlineAway = "online-away", onlineLeave = "online-leave"
    case opponentShakeTwice = "opponent-shake-twice"
    case capturedMany = "captured-many", capturedPiMany = "captured-pi-many"
    case deckOne = "deck-one", deckEmpty = "deck-empty"

    private var isOnline: Bool { [.onlineMyTurn, .onlineAway, .onlineLeave].contains(self) }

    var events: [MatgoTableModel.Event] {
        switch self {
        case .events: [.jjok(seat: 0), .stolePi(from: 1, card: .m11Pi1)]
        case .eventPpeok: [.ppeok(seat: 0)]
        case .eventTtadak: [.ttadak(seat: 0)]
        case .eventSseul: [.sseul(seat: 0)]
        case .eventShake: [.shake(seat: 0, cards: [.m01Hongdan, .m01Pi1, .m01Pi2])]
        case .eventBomb: [.bomb(seat: 0)]
        case .eventGo: [.go(seat: 0, count: 1)]
        case .eventPi: [.stolePi(from: 1, card: .m11Pi1)]
        case .nagari: [.nagari(multiplier: 2)]
        default: []
        }
    }

    var deal: MatgoFixtureDeal {
        if self == .capturedMany || self == .capturedPiMany { return Self.capturedDeal(manyPi: self == .capturedPiMany) }
        if self == .deckOne || self == .deckEmpty { return Self.lastDeckDeal(empty: self == .deckEmpty) }
        let baseHand: [HwatuCard] = [.m01Pi1, .m02Hongdan, .m03Pi1, .m04Yeol, .m05Pi1,
                                     .m06Cheongdan, .m07Pi1, .m08Gwang, .m09Pi1, .m10Yeol]
        var floorCards: [HwatuCard] = self == .floor12
            ? [.m01Gwang, .m02Yeol, .m03Gwang, .m04Chodan, .m05Yeol, .m06Yeol,
               .m07Chodan, .m08Yeol, .m09Cheongdan, .m10Cheongdan, .m11Gwang, .m12Gwang]
            : [.m01Gwang, .m02Yeol, .m03Gwang, .m04Chodan, .m05Yeol, .m06Yeol, .m07Chodan, .m08Yeol]
        var hand = self == .drawOnly ? Array(baseHand.prefix(4)) : baseHand
        var captured = MatgoTableModel.Captured()
        var opponentCaptured = MatgoTableModel.Captured()
        var prompt = MatgoTableModel.Prompt.none
        var result: MatgoTableModel.Result?
        switch self {
        case .shake, .bomb, .eventShake:
            hand = [.m01Pi1, .m01Pi2, .m01Hongdan] + Array(baseHand.filter { $0.month != 1 }.prefix(7))
            if self != .bomb { floorCards.removeAll { $0.month == 1 } }
        case .chooseFloor:
            floorCards.removeAll { $0.month == 3 }
            floorCards += [.m03Gwang, .m03Pi1]
            hand = hand.map { $0 == .m03Pi1 ? .m03Hongdan : $0 }
            // 처리가 끝나기 전 낸 패는 손패에 보존하고, 물음 안에서는 같은 패의 참조를 그린다.
            prompt = .chooseFloor(played: .m03Hongdan, options: [.m03Gwang, .m03Pi1])
        case .gukjin:
            captured.yeol = [.m09Yeol]
            prompt = .gukjin
        case .chongtong:
            hand = HwatuCard.allCases.filter { $0.month == 1 } + Array(baseHand.filter { $0.month != 1 }.prefix(6))
            floorCards.removeAll { $0.month == 1 }
            prompt = .chongtong(month: 1)
        case .goStop:
            prompt = .goStop(score: 7, stopPoints: 14, stopAmount: 14_000, goCount: 0)
        case .win:
            result = .init(winner: 0, points: 7, multipliers: [.piBak, .gwangBak, .shake], totalMultiplier: 8, money: 40_000)
        case .winFactors:
            result = .init(winner: 0, points: 9, multipliers: [.go, .nagari, .piBak, .gwangBak], totalMultiplier: 32, money: 40_000, goFactor: 2, nagariFactor: 4)
        case .lose:
            result = .init(winner: 1, points: 7, multipliers: [.piBak], totalMultiplier: 2, money: nil)
        case .nagari:
            result = .init(winner: nil, points: 0, multipliers: [.nagari], totalMultiplier: 2, money: nil)
            hand = []
            floorCards = []
            captured = Self.capture(Array(HwatuCard.allCases.prefix(24)))
            opponentCaptured = Self.capture(Array(HwatuCard.allCases.suffix(24)))
        case .eventPpeok:
            hand.removeAll { $0.month == 3 }
            floorCards += [.m03Pi1, .m03Pi2]
        default: break
        }
        if self == .events || self == .eventPi { captured.pi = [.m11Pi1]; captured.piCount = 1 }
        if self == .win || self == .winFactors || self == .goStop || self == .lose {
            captured.gwang = [.m01Gwang, .m03Gwang, .m08Gwang]
            captured.tti = [.m01Hongdan, .m03Hongdan, .m04Chodan, .m06Cheongdan, .m09Cheongdan]
            captured.pi = [.m01Pi1, .m01Pi2, .m02Pi1, .m02Pi2, .m03Pi1, .m03Pi2,
                           .m04Pi1, .m04Pi2, .m05Pi1, .m05Pi2, .m06Pi1, .m06Pi2]
            captured.piCount = 12
        }
        let capturedCards = captured.gwang + captured.yeol + captured.tti + captured.pi
        hand.removeAll { capturedCards.contains($0) }
        floorCards.removeAll { capturedCards.contains($0) }
        let opponentCapturedCards = opponentCaptured.gwang + opponentCaptured.yeol + opponentCaptured.tti + opponentCaptured.pi
        let used = Set(hand + floorCards + capturedCards + opponentCapturedCards)
        let rest = HwatuCard.allCases.filter { !used.contains($0) }
        let shown: [HwatuCard] = switch self {
        case .opponentTurn: [.m11Gwang, .m11Ssangpi, .m11Pi1]
        case .opponentShakeTwice, .motionOpponent: [.m11Gwang, .m11Ssangpi, .m11Pi1, .m12Gwang, .m12Yeol, .m12Tti]
        default: []
        }
        let opponent = shown + Array(rest.filter { !shown.contains($0) }.prefix(10 - shown.count))
        let deck = rest.filter { !opponent.contains($0) }
        let myTurn = ![.opponentTurn, .opponentShakeTwice, .motionOpponent].contains(self)
        let model = MatgoTableModel(
            mySeat: self == .onlineAway ? 1 : 0,
            opponent: .init(name: isOnline ? "상대" : self == .opponentShakeTwice ? "상대컴퓨터" : "컴퓨터", avatarStyle: 2, money: isOnline ? 320_000 : nil, score: self == .lose ? 7 : self == .nagari ? 9 : 0, goCount: self == .nagari ? 1 : 0,
                            isTurn: !myTurn, captured: self == .lose ? captured : opponentCaptured, shakes: shown.count / 3),
            me: .init(name: "나", avatarStyle: 0, money: 960_000, score: self == .goStop || self == .win || self == .winFactors ? 7 : self == .nagari ? 9 : 0, goCount: self == .winFactors ? 3 : self == .nagari ? 1 : 0,
                      isTurn: myTurn, captured: self == .lose ? .init() : captured,
                      shakes: [.win, .eventShake, .eventBomb].contains(self) ? 1 : 0),
            opponentHandCount: opponent.count, opponentShown: shown,
            floor: Dictionary(grouping: floorCards, by: \.month).sorted { $0.key < $1.key }
                .map { .init(month: $0.key, cards: $0.value, isPpeok: self == .eventPpeok && $0.key == 3,
                             isTarget: self == .chooseFloor && $0.key == 3) }, deckCount: deck.count,
            hand: hand.map { card in .init(card: card, matchesFloor: myTurn && floorCards.contains { $0.month == card.month },
                                           canShake: self == .shake && card.month == 1, canBomb: self == .bomb && card.month == 1) },
            isMyTurn: myTurn, drawOnlyTurns: self == .drawOnly ? 2 : 0, prompt: prompt,
            events: events, secondsLeft: isOnline ? 18 : nil, nagariMultiplier: self == .winFactors ? 4 : self == .nagari ? 2 : 1, result: result,
            online: isOnline ? .init(leavePenalty: 100_000, opponentPresent: self != .onlineAway, pointValue: 1_000) : nil)
        return MatgoFixtureDeal(model: model, opponentCards: opponent, deck: deck)
    }

    var motionTarget: MatgoTableModel {
        var next = deal.model
        next.opponentHandCount -= 1
        next.deckCount -= 1
        next.floor.removeAll { $0.month == 1 || $0.month == 6 }
        next.opponent.captured = Self.capture([.m01Hongdan, .m01Gwang, .m06Pi1, .m06Yeol])
        next.isMyTurn = true
        next.me.isTurn = true
        next.opponent.isTurn = false
        next.events = [.played(seat: 1, cards: [.m01Hongdan]), .flipped(seat: 1, card: .m06Pi1),
                       .captured(seat: 1, cards: [.m01Hongdan, .m01Gwang]),
                       .captured(seat: 1, cards: [.m06Pi1, .m06Yeol])]
        return next
    }

    var lastDeckTarget: MatgoTableModel {
        var target = MatgoFixtureScene.deckEmpty.deal.model
        target.events = [.flipped(seat: 0, card: .m06Pi1)]
        return target
    }

    private static func lastDeckDeal(empty: Bool) -> MatgoFixtureDeal {
        var deal = MatgoFixtureScene.myTurn.deal
        let hand: [HwatuCard] = [.m01Pi1]
        let opponent: [HwatuCard] = [.m02Pi1]
        let floor: [HwatuCard] = [.m03Pi1, .m04Pi1, .m05Pi1] + (empty ? [.m06Pi1] : [])
        deal.deck = empty ? [] : [.m06Pi1]
        let used = Set(hand + opponent + floor + deal.deck)
        let captured = HwatuCard.allCases.filter { !used.contains($0) }
        let mine = Array(captured.prefix(21))
        let theirs = Array(captured.dropFirst(21))
        deal.model.me.captured = capture(mine)
        deal.model.opponent.captured = capture(theirs)
        deal.model.me.score = MatgoScore.score(mine, gukjinAsPi: false).total
        deal.model.opponent.score = MatgoScore.score(theirs, gukjinAsPi: false).total
        deal.model.hand = hand.map { .init(card: $0, matchesFloor: false) }
        deal.opponentCards = opponent
        deal.model.opponentHandCount = opponent.count
        deal.model.floor = floor.map { .init(month: $0.month, cards: [$0]) }
        deal.model.deckCount = deal.deck.count
        return deal
    }

    private static func capture(_ cards: [HwatuCard]) -> MatgoTableModel.Captured {
        .init(gwang: cards.filter { $0.kind == .gwang }, yeol: cards.filter { $0.kind == .yeol },
              tti: cards.filter { $0.kind == .tti }, pi: cards.filter { $0.kind == .pi || $0.kind == .ssangpi },
              piCount: cards.reduce(0) { $0 + ($1.kind == .ssangpi ? 2 : $1.kind == .pi ? 1 : 0) })
    }

    private static func capturedDeal(manyPi: Bool) -> MatgoFixtureDeal {
        var deal = MatgoFixtureScene.myTurn.deal
        let mine: [HwatuCard] = manyPi
            ? HwatuCard.allCases.filter { $0.kind == .pi || $0.kind == .ssangpi || $0.isGukjin }
            : [.m11Gwang, .m08Gwang, .m12Yeol, .m07Yeol, .m06Yeol, .m05Yeol,
                                .m03Hongdan, .m01Hongdan, .m02Hongdan,
                                .m03Pi1, .m12Ssangpi, .m02Pi2, .m09Yeol, .m01Pi2, .m02Pi1]
        let theirs: [HwatuCard] = [.m12Gwang, .m03Gwang, .m01Gwang, .m10Yeol, .m08Yeol, .m04Yeol, .m02Yeol,
                                  .m12Tti, .m07Chodan, .m10Cheongdan, .m04Chodan, .m09Cheongdan, .m05Chodan, .m06Cheongdan,
                                  .m03Pi2, .m11Ssangpi, .m01Pi1].filter { !mine.contains($0) }
        func captured(_ cards: [HwatuCard], gukjin: Bool) -> MatgoTableModel.Captured {
            let score = MatgoScore.score(cards, gukjinAsPi: gukjin)
            return .init(gwang: cards.filter { $0.kind == .gwang },
                         yeol: cards.filter { $0.kind == .yeol && !($0.isGukjin && gukjin) },
                         tti: cards.filter { $0.kind == .tti },
                         pi: cards.filter { $0.kind == .pi || $0.kind == .ssangpi || $0.isGukjin && gukjin },
                         piCount: score.piCount, gukjinAsPi: gukjin, sets: score.sets.compactMap { MatgoSet(rawValue: $0.rawValue) })
        }
        deal.model.me.captured = captured(mine, gukjin: true)
        deal.model.opponent.captured = captured(theirs, gukjin: false)
        deal.model.me.score = MatgoScore.score(mine, gukjinAsPi: true).total
        deal.model.opponent.score = MatgoScore.score(theirs, gukjinAsPi: false).total
        let rest = HwatuCard.allCases.filter { !mine.contains($0) && !theirs.contains($0) }
        deal.model.hand = rest.prefix(4).map { .init(card: $0, matchesFloor: false) }
        deal.opponentCards = Array(rest.dropFirst(4).prefix(4))
        deal.model.opponentHandCount = deal.opponentCards.count
        deal.model.floor = Dictionary(grouping: rest.dropFirst(8).prefix(4), by: \.month)
            .sorted { $0.key < $1.key }.map { .init(month: $0.key, cards: $0.value) }
        deal.deck = Array(rest.dropFirst(12))
        deal.model.deckCount = deal.deck.count
        return deal
    }
}

struct MatgoFixtureScreen: View {
    let scene: MatgoFixtureScene
    @State private var lastChoice = "없음"
    @State private var model: MatgoTableModel
    @State private var showingAttribution = false
    @State private var showingGuide = false
    @State private var clock: MatgoClockReading?

    init(scene: MatgoFixtureScene) {
        self.scene = scene
        var model = scene.deal.model
        if ProcessInfo.processInfo.arguments.contains("-p22LongNames"), model.online != nil {
            model.me.name = "가나다라마바사아자차카타"
            model.opponent.name = "가나다라마바사아자차카타"
            model.me.money = 1_250_000
            model.opponent.money = 24_000_000
        }
        _model = State(initialValue: model)
        if scene.deal.model.online != nil {
            let ownSeat = scene.deal.model.mySeat
            let turn = OpeningSession.Countdown(deadline: .now.advanced(by: .seconds(18)), total: .seconds(60))
            let otherTurn = OpeningSession.Countdown(deadline: .now.advanced(by: .seconds(42)), total: .seconds(60))
            let away = OpeningSession.Countdown(deadline: .now.advanced(by: .seconds(45)), total: .seconds(180))
            _clock = State(initialValue: MatgoClockReading(
                turn: { seat in seat == ownSeat ? turn : scene == .onlineMyTurn ? otherTurn : nil },
                away: { seat in scene == .onlineAway && seat == 1 - ownSeat ? away : nil }))
        } else {
            _clock = State(initialValue: nil)
        }
    }

    static func requested(_ arguments: [String]) -> MatgoFixtureScene? {
        guard let index = arguments.firstIndex(of: "-matgoFixture"), arguments.indices.contains(index + 1) else { return nil }
        return MatgoFixtureScene(rawValue: arguments[index + 1])
    }

    var body: some View {
        content
            .environment(\.matgoReduceMotion, ProcessInfo.processInfo.arguments.contains("-matgoReduceMotion"))
            .environment(\.matgoHoldEvents, ProcessInfo.processInfo.arguments.contains("-matgoHoldEvents"))
            .frame(maxWidth: ProcessInfo.processInfo.arguments.contains("-matgoNarrow") ? 375 : .infinity)
            .overlay(alignment: .topLeading) {
                // 화면 밖 로그 대신 시험 전용 잎 요소의 접근성 값으로 선택을 남긴다.
                Color.clear.frame(width: 1, height: 1).accessibilityElement(children: .ignore)
                    .accessibilityLabel("마지막 선택").accessibilityValue(lastChoice)
                    .accessibilityIdentifier("matgo.fixture.choice")
            }
            .overlay(alignment: .topTrailing) {
                if scene == .events || scene == .motionOpponent || scene == .deckOne {
                    Button {
                        if scene == .deckOne {
                            model = model.deckCount == 0 ? MatgoFixtureScene.myTurn.deal.model : scene.lastDeckTarget
                        } else if scene == .motionOpponent {
                            model = scene.motionTarget
                        } else {
                            model.events = []
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(100))
                                model.events = scene.events
                            }
                        }
                    } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).background(Theme.felt.paper) }
                    .accessibilityLabel("사건 다시 보기").accessibilityIdentifier("matgo.fixture.replay")
                }
            }
            .frame(maxWidth: .infinity).background(Theme.felt.table)
            .task {
                if scene == .nagari, !ProcessInfo.processInfo.arguments.contains("-matgoHoldEvents") {
                    do { try await Task.sleep(for: .seconds(3.2)) } catch { return }
                    model = MatgoFixtureScene.myTurn.deal.model
                    model.nagariMultiplier = 2
                }
            }
    }

    @ViewBuilder private var content: some View {
        if scene == .menu {
            MatgoMenu(onStart: { lastChoice = "bot:\($0.rawValue)" }, onBack: { lastChoice = "back" }, onAttribution: {
                lastChoice = "attribution"
                showingAttribution = true
            }, onOnline: { lastChoice = "online" }, onGuide: { showingGuide = true })
            .sheet(isPresented: $showingGuide) { MatgoGuideView(online: true) }
            .overlay {
                if showingAttribution {
                    MatgoModal {
                        VStack(spacing: 16) {
                            Text("화투 그림 출처").font(.title2.bold()).accessibilityIdentifier("matgo.fixture.attribution")
                            MatgoButton(title: "닫기", id: "matgo.fixture.attribution.close", prominent: true) { showingAttribution = false }
                        }
                    }
                }
            }
        } else {
            MatgoTableView(model: model, actions: actions, onAgain: { lastChoice = "again" },
                           motionSpeed: scene == .motionOpponent || scene == .deckOne ? 4 : 1,
                           clock: clock, initialLeaveConfirmation: scene == .onlineLeave)
        }
    }

    private var actions: MatgoTableActions {
        MatgoTableActions(
            play: { lastChoice = "play:\($0.id):\($1)" }, bomb: { lastChoice = "bomb:\($0)" },
            drawOnly: { lastChoice = "drawOnly" }, chooseFloor: { lastChoice = "floor:\($0.id)" },
            gukjin: { lastChoice = "gukjin:\($0)" }, chongtong: { lastChoice = "chongtong:\($0)" },
            go: { lastChoice = "go" }, stop: { lastChoice = "stop" }, leave: { lastChoice = "leave" })
    }
}
