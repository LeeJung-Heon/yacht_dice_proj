import SwiftUI
import YachtBot

/// 판 시작과 출처 화면 연결은 앱 조립 단계에서 주입한다.
struct MatgoMenu: View {
    let onStart: (BotDifficulty) -> Void
    let onBack: () -> Void
    let onAttribution: () -> Void
    let onOnline: () -> Void
    let onGuide: () -> Void
    /// 저장된 맞고 판이 있으면 이어하기 카드를 보인다(제목은 판의 모드 이름).
    var resume: (subtitle: String, action: () -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground().accessibilityHidden(true)
                ScrollView {
                    VStack(spacing: 14) {
                        Text("맞고").font(.largeTitle.weight(.heavy)).foregroundStyle(Theme.felt.ivory)
                            .accessibilityAddTraits(.isHeader).padding(.vertical, 16)
                        if let resume {
                            ModeCard(icon: "bookmark.fill", title: "이어하기", subtitle: resume.subtitle, identifier: "menu.resume",
                                     action: resume.action)
                        }
                        ForEach(BotDifficulty.allCases, id: \.self) { difficulty in
                            ModeCard(icon: icon(difficulty), title: difficulty.displayName,
                                     subtitle: "🪙 \(MatgoStyle.money(reward(difficulty)))",
                                     identifier: "menu.matgo.bot.\(difficulty.rawValue)") {
                                onStart(difficulty)
                            }
                            .accessibilityLabel("컴퓨터 대전, \(difficulty.displayName), 보상 \(MatgoStyle.money(reward(difficulty)))")
                        }
                        ModeCard(icon: "network", title: "온라인 대전", subtitle: "로비에서 방을 찾거나 만든다",
                                 identifier: "menu.matgo.online", action: onOnline)
                        MissionMenuSection(game: .matgo)
                        ModeCard(icon: "book.closed", title: "족보와 규칙", subtitle: "",
                                 identifier: "menu.matgo.guide", action: onGuide)
                        ModeCard(icon: "photo.on.rectangle", title: "화투 그림 출처", subtitle: "",
                                 identifier: "menu.matgo.attribution", action: onAttribution)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onBack) { Image(systemName: "chevron.left").foregroundStyle(Theme.felt.ivory) }
                        .accessibilityIdentifier("menu.back").accessibilityLabel("허브로")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .environment(\.theme, MatgoStyle.theme)
        // 기존 카드의 고정 폭 아이콘이 AX5에서 면 밖으로 자라지 않게 한다.
        .environment(\.isNarrowScreen, typeSize.isAccessibilitySize)
        .tint(MatgoStyle.theme.brass).preferredColorScheme(.dark)
    }

    private func icon(_ difficulty: BotDifficulty) -> String {
        switch difficulty { case .easy: "tortoise.fill"; case .normal: "hare.fill"; case .hard: "brain" }
    }

    private func reward(_ difficulty: BotDifficulty) -> Int {
        switch difficulty { case .easy: 5_000; case .normal: 15_000; case .hard: 25_000 }
    }
}
