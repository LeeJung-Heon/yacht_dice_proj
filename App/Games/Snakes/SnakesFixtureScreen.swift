import SwiftUI
import GameCore

/// 실행 인자에서만 여는 장면이다. 판 세션을 바꾸지 않고 화면의 콜백을 확인한다.
struct SnakesFixtureScreen: View {
    let scene: String
    @State private var model: SnakesTableModel
    @State private var choice = ""
    @State private var ready = false
    @State private var guide = false
    @State private var metrics = SnakesSceneMetrics()

    init(scene: String) {
        self.scene = scene
        _model = State(initialValue: (SnakesFixtureScene(rawValue: scene) ?? .twoMyTurn).model)
    }

    static func requested(_ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "-snakesFixture"),arguments.indices.contains(index+1) else { return nil }
        let value = arguments[index+1]
        return value == "menu" || SnakesFixtureScene(rawValue: value) != nil ? value : nil
    }

    var body: some View {
        Group {
            if scene == "menu" {
                SnakesMenu(onStart: { computers,map in
                    let key = if case .map(let id) = map { id.rawValue } else { "random" }
                    choice = "start:\(computers):\(key)"
                },onBack: { choice = "back" },onGuide: { guide = true },resume: ("컴퓨터 1명 · 구름 정글짐",{ choice = "resume" }),
                   onOnline: { choice = "online" })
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
                },onPresented: { ready = true },onAgain: { choice = "again" })
            }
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
