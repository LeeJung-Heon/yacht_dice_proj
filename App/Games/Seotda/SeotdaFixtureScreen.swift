import SwiftUI
import GameCore

/// 실행 인자만으로 여는 장면이다. 앱 세션과 무관하게 실제 화면의 콜백을 확인한다.
struct SeotdaFixtureScreen: View {
    let scene: String
    private let clock: SeotdaClockReading?
    @State private var lobby: AppContainer?
    @State private var model: SeotdaTableModel
    @State private var pendingModel: SeotdaTableModel?
    @State private var choice = ""
    @State private var ready = false
    @State private var showingGuide = false
    @State private var showingAttribution = false

    init(scene: String) {
        self.scene = scene
        clock = SeotdaFixtureScene(rawValue: scene)?.clock
        // 섯다는 판돈 × 50이 있어야 앉으므로, 로비 장면의 고정 지갑은 1만·2만 원 판을 고를 수 있는 120만 원으로 둔다
        // (`-fakeWalletBalance`를 따로 주면 그 값을 쓴다).
        let arguments = ProcessInfo.processInfo.arguments
        let lobbyArguments = arguments.contains("-fakeWalletBalance") ? arguments : arguments + ["-fakeWalletBalance", "1200000"]
        _lobby = State(initialValue: scene == "menu" && arguments.contains("-fakeLobby") ? AppContainer(arguments: lobbyArguments) : nil)
        let pair = Self.makeModels(scene)
        _model = State(initialValue: pair.initial)
        _pendingModel = State(initialValue: pair.target)
    }

    static func requested(_ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "-seotdaFixture"), arguments.indices.contains(index + 1) else { return nil }
        let value = arguments[index + 1]
        return ["menu", "showdown-folded", "my-ttaeng", "my-special", "invite", "invite-short"].contains(value) || SeotdaFixtureScene(rawValue: value) != nil ? value : nil
    }

    private static func makeModels(_ scene: String) -> (initial: SeotdaTableModel, target: SeotdaTableModel?) {
        if scene == "my-ttaeng" || scene == "my-special" {
            let cards: [HwatuCard] = scene == "my-ttaeng" ? [.m09Yeol, .m01Gwang, .m09Cheongdan, .m08Gwang]
                                                        : [.m04Yeol, .m01Gwang, .m07Yeol, .m08Gwang]
            var state = Seotda.start(chips: [200_000, 200_000], ante: 10_000, dealer: 0, clockwise: true,
                                     deck: cards + Seotda.deck.filter { !cards.contains($0) }, rng: 7)
            for _ in 0..<2 { state = Seotda.apply(.check, to: state) }
            var model = SeotdaSession.model(state, mySeat: 0, players: SeotdaFixtureScene.players(2))
            model.events = []
            return (model, nil)
        }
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
            if scene.hasPrefix("invite") {
                FeltBackground().overlay {
                    DimmedPopup(onDismiss: { choice = "close" }) {
                        RoomInviteCard(invite: RoomInvite(id: UUID(), roomId: FixtureRoomBackend.roomID, fromName: "하늘",
                                                         title: "섯다 한 판", game: "seotda", seated: 1, capacity: 2, stake: 10_000),
                                       // 판돈 1만 원 방에 앉는 데 필요한 50만 원을 경계로 수락할 수 있는 장면과 없는 장면을 가른다.
                                       available: StakeRules.minimumBalance(for: .seotda, stake: 10_000) - (scene == "invite-short" ? 1 : 0),
                                       onDecline: { choice = "decline" }, onAccept: { choice = "accept" })
                    }
                }
            } else if let lobby, case .lobby = lobby.status {
                LobbyScreen(container: lobby, game: .seotda)
            } else if let lobby, case .room = lobby.status {
                RoomScreen(container: lobby, game: .seotda)
            } else if scene == "menu" {
                SeotdaMenu(onStart: { choice = "start:\($0):\($1.rawValue)" }, onBack: { choice = "back" },
                           onGuide: { showingGuide = true }, onAttribution: { showingAttribution = true },
                           resume: ("컴퓨터", { choice = "resume" }), onOnline: { choice = "online"; lobby?.showLobby(.seotda) })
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
                }, onAgain: { choice = "again" }, clock: clock)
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
