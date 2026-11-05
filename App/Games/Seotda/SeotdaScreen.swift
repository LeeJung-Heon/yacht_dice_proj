import SwiftUI
import GameCore

/// 섯다 메뉴의 앱 연결. Codex의 `SeotdaMenu`(컴퓨터 수·단계, 이어 하기, 족보, 화투 출처)가 합쳐지면
/// 이 화면이 그것에 판 열기·이어 하기·돌아가기를 넣는다(P20a Task 7). 그때까지는 돌아가기만 있는 자리다.
struct SeotdaMenuScreen: View {
    let container: AppContainer

    var body: some View {
        ZStack {
            FeltBackground().accessibilityHidden(true)
            VStack(spacing: 16) {
                Text(GameID.seotda.title).font(.largeTitle.weight(.heavy)).foregroundStyle(Theme.felt.ivory)
                    .accessibilityAddTraits(.isHeader)
                Button("돌아가기") { container.returnToHub() }.buttonStyle(.borderedProminent)
            }
        }
    }
}
