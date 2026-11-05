import SwiftUI
import GameCore

/// 실행 인자만으로 여는 장면이다. 앱 세션과 무관하게 실제 화면의 콜백을 확인한다.
struct SeotdaFixtureScreen: View {
    let scene: String
    @State private var model: SeotdaTableModel
    @State private var pendingModel: SeotdaTableModel?
    @State private var choice = ""
    @State private var ready = false
    @State private var showingGuide = false
    @State private var showingAttribution = false

    init(scene: String) {
        self.scene = scene
        let pair = Self.makeModels(scene)
        _model = State(initialValue: pair.initial)
        _pendingModel = State(initialValue: pair.target)
    }

    static func requested(_ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "-seotdaFixture"), arguments.indices.contains(index + 1) else { return nil }
        let value = arguments[index + 1]
        return ["menu", "showdown-folded"].contains(value) || SeotdaFixtureScene(rawValue: value) != nil ? value : nil
    }

    private static func makeModels(_ scene: String) -> (initial: SeotdaTableModel, target: SeotdaTableModel?) {
        guard scene == "showdown-folded" else {
            return ((SeotdaFixtureScene(rawValue: scene) ?? .twoMyTurn).model, nil)
        }
        let prefix: [HwatuCard] = [.m03Gwang, .m02Yeol, .m05Yeol, .m08Gwang, .m06Yeol]
        var state = Seotda.start(chips: [200_000, 200_000, 200_000], ante: 10_000, dealer: 0, clockwise: true,
                                 deck: prefix + Seotda.deck.filter { !prefix.contains($0) }, rng: 7)
        for move in [Seotda.Move.check, .die, .check, .check] { state = Seotda.apply(move, to: state) }
        var initial = SeotdaSession.model(state, mySeat: 0, players: SeotdaFixtureScene.players(3))
        initial.events = []
        let final = SeotdaSession.model(Seotda.apply(.check, to: state), mySeat: 0, players: SeotdaFixtureScene.players(3))
        return (initial, final)
    }

    var body: some View {
        Group {
            if scene == "menu" {
                SeotdaMenu(onStart: { choice = "start:\($0):\($1.rawValue)" }, onBack: { choice = "back" },
                           onGuide: { showingGuide = true }, onAttribution: { showingAttribution = true },
                           resume: ("컴퓨터", { choice = "resume" }))
                    .sheet(isPresented: $showingGuide) { SeotdaGuideView(myHand: nil) }
                    .sheet(isPresented: $showingAttribution) { NavigationStack { HwatuCreditsView() } }
            } else {
                SeotdaTableView(model: model, onAction: { action in
                    switch action { case .bet(let move): choice = "bet:\(move.rawValue)"; case .leave: choice = "leave" }
                }, onPresented: {
                    if let pendingModel {
                        self.pendingModel = nil
                        model = pendingModel
                    } else { ready = true }
                }, onAgain: { choice = "again" })
                .safeAreaInset(edge: .bottom) {
                    if scene == "second-round" {
                        Button("다음 판") {
                            ready = false
                            var next = SeotdaFixtureScene.secondRound.model
                            next.handNumber = model.handNumber + 1
                            model = next
                        }.accessibilityIdentifier("seotda.fixture.next")
                    }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            VStack {
                Color.clear.frame(width: 1, height: 1).accessibilityElement(children: .ignore)
                    .accessibilityLabel("마지막 선택").accessibilityValue(choice).accessibilityIdentifier("seotda.fixture.choice")
                if ready {
                    Color.clear.frame(width: 1, height: 1).accessibilityElement(children: .ignore)
                        .accessibilityLabel("재생 완료").accessibilityIdentifier("seotda.fixture.ready")
                }
            }
        }
    }
}
