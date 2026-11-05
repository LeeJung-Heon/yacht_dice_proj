import SwiftUI
import GameCore
import YachtBot

/// 섯다 메뉴의 앱 연결. 컴퓨터 수·단계로 새 경기를 열고, 저장된 경기가 있으면 이어 하기 카드를 보인다.
struct SeotdaMenuScreen: View {
    let container: AppContainer
    @State private var showingCredits = false
    @State private var showingGuide = false

    private var resume: (subtitle: String, action: () -> Void)? {
        guard let saved = container.savedSeotda else { return nil }
        return (saved.subtitle, { container.resumeSeotda() })
    }

    var body: some View {
        SeotdaMenu(onStart: { container.startSeotdaBot(computers: $0, level: $1) }, onBack: { container.returnToHub() },
                   onGuide: { showingGuide = true }, onAttribution: { showingCredits = true }, resume: resume)
            .sheet(isPresented: $showingCredits) {
                NavigationStack { HwatuCreditsView() }.environment(\.theme, Theme.felt).preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showingGuide) { SeotdaGuideView(myHand: nil) }
    }
}

/// 섯다 판의 앱 연결. 화면이 사건 재생을 마치면 판 세션에 알려 컴퓨터가 두고, 나가면 지고 메뉴로 간다.
struct SeotdaPlayScreen: View {
    let match: SeotdaLocalMatch
    let container: AppContainer

    var body: some View {
        SeotdaTableView(model: match.model, onAction: { action in
            match.perform(action)
            if case .leave = action { container.returnToMenu() }
        }, onPresented: { match.didFinishPresenting() }, onAgain: {
            let computers = match.levels.compactMap { $0 }
            container.startSeotdaBot(computers: computers.count, level: computers.first ?? .normal)
        })
    }
}
