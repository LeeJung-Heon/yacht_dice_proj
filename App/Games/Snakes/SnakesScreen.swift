import SwiftUI
import GameCore

/// 뱀주사위 메뉴의 앱 연결. 컴퓨터 수·맵으로 새 경기를 열고, 저장된 경기가 있으면 이어 하기를 보인다.
/// 지금은 자리 단추이고 Codex의 `SnakesMenu`로 바꾼다(Task 6).
struct SnakesMenuScreen: View {
    let container: AppContainer
    @State private var computers = 1
    @State private var map: SnakesMapChoice = .map(.gym)

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(GameID.snakes.title).font(.largeTitle.bold())
                Picker("컴퓨터", selection: $computers) {
                    ForEach(1...3, id: \.self) { Text("컴퓨터 \($0)명").tag($0).accessibilityIdentifier("snakes.menu.computers.\($0)") }
                }
                .pickerStyle(.segmented)
                VStack(spacing: 8) {
                    ForEach(Snakes.MapID.allCases, id: \.self) { id in
                        Button(SnakesGuide.title(id)) { map = .map(id) }
                            .accessibilityIdentifier("snakes.menu.map.\(id.rawValue)")
                            .accessibilityAddTraits(map == .map(id) ? .isSelected : [])
                    }
                    Button("무작위") { map = .random }
                        .accessibilityIdentifier("snakes.menu.map.random")
                        .accessibilityAddTraits(map == .random ? .isSelected : [])
                }
                Button("시작") { container.startSnakesBot(computers: computers, map: map) }
                    .accessibilityIdentifier("snakes.menu.start")
                if let saved = container.savedSnakes {
                    Button("이어 하기 · \(saved.subtitle)") { container.resumeSnakes() }
                        .accessibilityIdentifier("snakes.menu.resume")
                }
                Button("돌아가기") { container.returnToHub() }
                    .accessibilityIdentifier("snakes.menu.back")
            }
            .padding(24)
        }
    }
}

/// 뱀주사위 판의 앱 연결. 새 경기는 가위바위보로 선을 정한 뒤 판이 열리고, 화면이 사건 재생을 마치면 판 세션에 알려 컴퓨터가 굴리며,
/// 나가면 지고 메뉴로 간다. 지금은 모형 값을 글로만 보이는 자리 판이고 Codex의 `SnakesTableView`로 바꾼다(Task 6).
struct SnakesPlayScreen: View {
    let match: SnakesLocalMatch
    let container: AppContainer

    var body: some View {
        ZStack {
            if let model = match.model {
                SnakesPlaceholderTable(model: model, onAction: { action in
                    match.perform(action)
                    if case .leave = action { container.returnToMenu() }
                }, onAgain: { container.snakesAgain() })
                .onChange(of: model.events) { match.didFinishPresenting() }
            } else {
                FeltBackground().accessibilityHidden(true)
            }
        }
        .openingLayer(match.model == nil ? match.opening : nil, seatNames: match.players.map(\.name), firstLabels: ("선", "후"))
        .overlay {
            if match.model == nil, let multi = match.multiOpening {
                MultiOpeningView(presentation: multi.presentation,
                                 onThrow: { hand in Task { await match.throwHand(hand) } },
                                 onChoose: { clockwise in Task { await match.chooseDirection(clockwise: clockwise) } })
            }
        }
    }
}

/// 자리 판 화면: 모형의 맵·칸·차례·눈을 글로 보이고 굴리기·팝업 닫기·나가기·한 판 더 단추를 둔다.
private struct SnakesPlaceholderTable: View {
    let model: SnakesTableModel
    let onAction: (SnakesTableAction) -> Void
    let onAgain: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(SnakesGuide.title(model.map)).font(.title2.bold())
            ForEach(model.seats) { seat in
                Text("\(seat.name) \(seat.cell)칸\(seat.isTurn ? " · 차례" : "")")
                    .accessibilityIdentifier("snakes.seat.\(seat.seat).cell")
            }
            if let dice = model.dice {
                Text("\(dice.a)와 \(dice.b), 합 \(dice.sum)").accessibilityIdentifier("snakes.dice")
            }
            if let waves = model.wavesIn { Text("파도까지 \(waves)바퀴").accessibilityIdentifier("snakes.wavesIn") }
            if model.showsIntro {
                VStack(spacing: 8) {
                    Text(SnakesGuide.rule(model.map))
                    Button("시작") { onAction(.dismissIntro) }.accessibilityIdentifier("snakes.intro.start")
                }
                .accessibilityIdentifier("snakes.intro")
            }
            Button("굴리기") { onAction(.roll) }.disabled(!model.canRoll).accessibilityIdentifier("snakes.roll")
            if let result = model.result {
                VStack(spacing: 8) {
                    Text(result.won ? "이김" : "짐")
                    if let reward = result.reward { Text("\(reward)원 받음") }
                    Button("한 판 더", action: onAgain).accessibilityIdentifier("snakes.result.again")
                }
                .accessibilityIdentifier("snakes.result")
            }
            Button("나가기") { onAction(.leave) }.accessibilityIdentifier("snakes.leave")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("snakes.table")
    }
}
