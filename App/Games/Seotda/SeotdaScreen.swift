import SwiftUI
import GameCore
import YachtBot

/// 섯다 메뉴의 앱 연결. Codex의 `SeotdaMenu`(컴퓨터 수·단계, 이어 하기, 족보, 화투 출처)가 합쳐지면 그것으로 바꾼다
/// (P20a Task 8). 그때까지는 판 세션을 시험할 수 있는 최소 자리다.
struct SeotdaMenuScreen: View {
    let container: AppContainer

    var body: some View {
        ZStack {
            FeltBackground().accessibilityHidden(true)
            VStack(spacing: 16) {
                Text(GameID.seotda.title).font(.largeTitle.weight(.heavy)).foregroundStyle(Theme.felt.ivory)
                    .accessibilityAddTraits(.isHeader)
                if container.hasSavedSeotda {
                    Button("이어 하기") { container.resumeSeotda() }.buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("seotda.menu.resume")
                }
                ForEach(1...3, id: \.self) { count in
                    Button("컴퓨터 \(count)명") { container.startSeotdaBot(computers: count, level: .normal) }
                        .buttonStyle(.bordered).accessibilityIdentifier("seotda.menu.computers.\(count)")
                }
                Button("돌아가기") { container.returnToHub() }.buttonStyle(.bordered)
            }
        }
    }
}

/// 섯다 판의 앱 연결. Codex의 `SeotdaTableView(model:onAction:onPresented:onAgain:)`가 합쳐지면 그것으로 바꾼다(Task 8).
struct SeotdaPlayScreen: View {
    let match: SeotdaLocalMatch
    let container: AppContainer

    var body: some View {
        let model = match.model
        ZStack {
            FeltBackground().accessibilityHidden(true)
            VStack(spacing: 12) {
                Text("판돈 \(Won.text(model.pot))").foregroundStyle(Theme.felt.ivory).accessibilityIdentifier("seotda.pot")
                ForEach(model.seats) { seat in
                    Text("\(seat.name) \(Won.text(seat.chips))\(seat.isTurn ? " ◀" : "")\(seat.isAlive ? "" : " 다이")")
                        .foregroundStyle(Theme.felt.ivory).accessibilityIdentifier("seotda.seat.\(seat.seat)")
                }
                Text(model.myCards.map(\.spokenName).joined(separator: ", ") + (model.myHand.map { " — \($0.name)" } ?? ""))
                    .foregroundStyle(Theme.felt.ivory).accessibilityIdentifier("seotda.myHand")
                HStack {
                    ForEach(model.buttons) { button in
                        Button(button.move.rawValue) { match.perform(.bet(button.move)) }
                            .disabled(!button.isEnabled).accessibilityIdentifier("seotda.button.\(button.move.rawValue)")
                    }
                }
                if let result = model.result {
                    Text(result.won ? "이김" : "짐").foregroundStyle(Theme.felt.ivory).accessibilityIdentifier("seotda.result")
                }
                Button("나가기") {
                    match.perform(.leave)
                    container.returnToMenu()
                }.accessibilityIdentifier("seotda.leave")
            }
        }
        .onChange(of: model.events) { _, _ in match.didFinishPresenting() }
    }
}
