import SwiftUI
import GameCore

/// 실행 인자에서만 여는 장면이다. 판 세션을 바꾸지 않고 화면의 콜백을 확인한다.
struct SnakesFixtureScreen: View {
    let scene: String
    private let clock: SnakesClockReading?
    @State private var lobby: AppContainer?
    @State private var model: SnakesTableModel
    @State private var choice = ""
    @State private var ready = false
    @State private var prewarmed = true
    @State private var guide = false
    @State private var metrics = SnakesSceneMetrics()

    init(scene: String) {
        self.scene = scene
        #if DEBUG
        _prewarmed = State(initialValue: !ProcessInfo.processInfo.arguments.contains("-snakesPrewarm"))
        #endif
        clock = SnakesFixtureScene(rawValue: scene)?.clock
        _lobby = State(initialValue: scene == "menu" && ProcessInfo.processInfo.arguments.contains("-fakeLobby")
                       ? AppContainer(arguments: ProcessInfo.processInfo.arguments) : nil)
        _model = State(initialValue: (SnakesFixtureScene(rawValue: scene) ?? .twoMyTurn).model(arguments: ProcessInfo.processInfo.arguments))
    }

    static func requested(_ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "-snakesFixture"),arguments.indices.contains(index+1) else { return nil }
        let value = arguments[index+1]
        return ["menu", "invite", "invite-random"].contains(value) || SnakesFixtureScene(rawValue: value) != nil ? value : nil
    }

    var body: some View {
        Group {
            if !prewarmed {
                SnakesStyle.paper.ignoresSafeArea()
            } else if scene.hasPrefix("invite") {
                FeltBackground().overlay {
                    DimmedPopup(onDismiss: { choice = "close" }) {
                        RoomInviteCard(invite: RoomInvite(id: UUID(), roomId: FixtureRoomBackend.roomID, fromName: "하늘",
                                                         title: "뱀주사위 한 판", game: "snakes", seated: 2, capacity: 4, stake: 10_000,
                                                         snakesMap: scene == "invite-random" ? "random" : "ice"),
                                       available: 100_000, onDecline: { choice = "decline" }, onAccept: { choice = "accept" })
                    }
                }
            } else if let lobby, case .lobby = lobby.status {
                LobbyScreen(container: lobby, game: .snakes)
            } else if let lobby, case .room = lobby.status {
                RoomScreen(container: lobby, game: .snakes)
            } else if scene == "menu" {
                SnakesMenu(onStart: { computers,map in
                    let key = if case .map(let id) = map { id.rawValue } else { "random" }
                    choice = "start:\(computers):\(key)"
                },onBack: { choice = "back" },onGuide: { guide = true },resume: ("컴퓨터 1명 · 구름 정글짐",{ choice = "resume" }),
                   onOnline: lobby.map { container in { choice = "online"; container.showLobby(.snakes) } } ?? { choice = "online" })
                    .sheet(isPresented: $guide) { SnakesGuideView(map: nil) }
            } else {
                SnakesTableView(model: model,onAction: { action in
                    switch action {
                    case .roll: choice = "roll"
                    case .leave: choice = "leave"
                    case .dismissIntro:
                        choice = "dismissIntro"; model.showsIntro = false
                        model.canRoll = model.seats.first { $0.seat == model.mySeat }?.isTurn == true
                    }
                },onPresented: { ready = true },onAgain: { choice = "again" },clock: clock)
            }
        }
        .task {
            #if DEBUG
            if !prewarmed {
                try? await SnakesAssets.preload(["tokens", model.map.rawValue])
                prewarmed = true
            }
            if ProcessInfo.processInfo.arguments.contains("-snakesLoadIncoming") {
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                model.seats[0].cell = 27
                model.events = [.walked(seat: 0, path: [5, 6]), .climbed(seat: 0, from: 6, to: 27)]
            }
            #endif
        }
        .environment(\.snakesSceneMetrics,ProcessInfo.processInfo.arguments.contains("-snakesMeasureFrames") ? metrics : nil)
        .overlay(alignment: .topLeading) {
            VStack {
                Color.clear.frame(width: 1,height: 1).accessibilityElement(children: .ignore)
                    .accessibilityLabel("마지막 선택").accessibilityValue(choice).accessibilityIdentifier("snakes.fixture.choice")
                if ready {
                    Color.clear.frame(width: 1,height: 1).accessibilityElement(children: .ignore)
                        .accessibilityLabel("재생 완료").accessibilityIdentifier("snakes.fixture.ready")
                }
                if !metrics.report.isEmpty {
                    Color.clear.frame(width: 1,height: 1).accessibilityElement(children: .ignore)
                        .accessibilityLabel("장면 계측").accessibilityValue(metrics.report).accessibilityIdentifier("snakes.fixture.metrics")
                }
            }.allowsHitTesting(false)
        }
    }
}
