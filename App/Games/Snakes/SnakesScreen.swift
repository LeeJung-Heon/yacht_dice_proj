import SwiftUI

/// 뱀주사위 메뉴의 자리. Codex가 컴퓨터 수·맵 고르기·이어 하기·규칙이 있는 메뉴(`SnakesMenu`)로 바꾸고, 컴퓨터 판 연결은 Task 5에서 잇는다.
struct SnakesMenuScreen: View {
    let container: AppContainer

    var body: some View {
        VStack(spacing: 24) {
            Text(GameID.snakes.title).font(.largeTitle.bold())
            Button("돌아가기") { container.returnToHub() }
                .accessibilityIdentifier("snakes.menu.back")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
