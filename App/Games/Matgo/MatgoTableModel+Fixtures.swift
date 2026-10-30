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

    var deal: MatgoFixtureDeal {
        let baseHand: [HwatuCard] = [.m01Pi1, .m02Hongdan, .m03Pi1, .m04Yeol, .m05Pi1,
                                     .m06Cheongdan, .m07Pi1, .m08Gwang, .m09Pi1, .m10Yeol]
        let floorCards: [HwatuCard] = self == .floor12
            ? [.m01Gwang, .m02Yeol, .m03Gwang, .m04Chodan, .m05Yeol, .m06Yeol,
               .m07Chodan, .m08Yeol, .m09Cheongdan, .m10Cheongdan, .m11Gwang, .m12Gwang]
            : [.m01Gwang, .m02Yeol, .m03Gwang, .m04Chodan, .m05Yeol, .m06Yeol, .m07Chodan, .m08Yeol]
        let hand = self == .drawOnly ? Array(baseHand.prefix(4)) : baseHand
        let used = Set(hand + floorCards)
        let rest = HwatuCard.allCases.filter { !used.contains($0) }
        let opponent = Array(rest.prefix(10))
        let deck = Array(rest.dropFirst(10))
        let myTurn = self != .opponentTurn
        let model = MatgoTableModel(
            mySeat: 0,
            opponent: .init(name: "컴퓨터", avatarStyle: 2, money: nil, score: 0, goCount: 0,
                            isTurn: !myTurn, captured: .init(), shakes: 0),
            me: .init(name: "나", avatarStyle: 0, money: 960_000, score: 0, goCount: 0,
                      isTurn: myTurn, captured: .init(), shakes: 0),
            opponentHandCount: opponent.count, opponentShown: [],
            floor: floorCards.map { .init(month: $0.month, cards: [$0]) }, deckCount: deck.count,
            hand: hand.map { card in .init(card: card, matchesFloor: myTurn && floorCards.contains { $0.month == card.month }) },
            isMyTurn: myTurn, drawOnlyTurns: self == .drawOnly ? 2 : 0, prompt: .none,
            events: [], secondsLeft: nil, nagariMultiplier: 1, result: nil)
        return MatgoFixtureDeal(model: model, opponentCards: opponent, deck: deck)
    }
}

struct MatgoFixtureScreen: View {
    let scene: MatgoFixtureScene
    @State private var lastChoice = "없음"

    static func requested(_ arguments: [String]) -> MatgoFixtureScene? {
        guard let index = arguments.firstIndex(of: "-matgoFixture"), arguments.indices.contains(index + 1) else { return nil }
        return MatgoFixtureScene(rawValue: arguments[index + 1])
    }

    var body: some View {
        MatgoTableView(model: scene.deal.model, actions: actions)
            .environment(\.matgoReduceMotion, ProcessInfo.processInfo.arguments.contains("-matgoReduceMotion"))
            .frame(maxWidth: ProcessInfo.processInfo.arguments.contains("-matgoNarrow") ? 375 : .infinity)
            .overlay(alignment: .topLeading) {
                // 화면 밖 로그 대신 시험 전용 잎 요소의 접근성 값으로 선택을 남긴다.
                Color.clear.frame(width: 1, height: 1).accessibilityElement(children: .ignore)
                    .accessibilityLabel("마지막 선택").accessibilityValue(lastChoice)
                    .accessibilityIdentifier("matgo.fixture.choice")
            }
            .frame(maxWidth: .infinity).background(Theme.felt.table)
    }

    private var actions: MatgoTableActions {
        MatgoTableActions(
            play: { lastChoice = "play:\($0.id):\($1)" }, bomb: { lastChoice = "bomb:\($0)" },
            drawOnly: { lastChoice = "drawOnly" }, chooseFloor: { lastChoice = "floor:\($0.id)" },
            gukjin: { lastChoice = "gukjin:\($0)" }, chongtong: { lastChoice = "chongtong:\($0)" },
            go: { lastChoice = "go" }, stop: { lastChoice = "stop" }, leave: { lastChoice = "leave" })
    }
}
