import SwiftUI
import GameCore
import YachtBot

/// 사과 게임 메뉴. 혼자 하기, 컴퓨터 대전(1–3명, 모두 같은 세기), 온라인 대전이 있고 이어 하기는 없다.
struct AppleMenu: View {
    let onStart: (_ computers: [BotDifficulty]) -> Void
    let onBack: () -> Void
    /// 혼자 하기 최고 기록(기본 판). 없으면 보이지 않는다.
    var best: Int? = nil
    /// 온라인 대전(로비)으로 간다. 없으면 카드를 보이지 않는다.
    var onOnline: (() -> Void)? = nil
    @State private var computers = 1
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let theme = Theme.felt.accented(for: .apple)

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground().accessibilityHidden(true)
                ScrollView {
                    VStack(spacing: 14) {
                        Text(GameID.apple.title).font(.largeTitle.weight(.heavy)).foregroundStyle(theme.ivory)
                            .accessibilityAddTraits(.isHeader).padding(.vertical, 16)
                        ModeCard(icon: "person.fill", title: "혼자 하기", subtitle: "\(AppleGame.defaultSeconds)초 동안 많이 지운다",
                                 identifier: "apple.menu.solo", minimumButtonHeight: 44) { onStart([]) } accessory: {
                            if let best {
                                Text("최고 기록 \(best)점")
                                    .font(.subheadline.weight(.heavy)).monospacedDigit()
                                    .lineLimit(1).minimumScaleFactor(0.7)
                                    .foregroundStyle(theme.brass)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, 50).padding(.top, 5)
                                    .accessibilityIdentifier("apple.menu.best")
                            }
                        }
                        computerCard
                        if let onOnline {
                            ModeCard(icon: "network", title: "온라인 대전", subtitle: "로비에서 방을 찾거나 만든다",
                                     identifier: "menu.apple.online", minimumButtonHeight: 44, action: onOnline)
                        }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onBack) { Image(systemName: "chevron.left").foregroundStyle(theme.ivory) }
                        .accessibilityLabel("허브로").accessibilityIdentifier("apple.menu.back")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .environment(\.theme, theme)
        .environment(\.isNarrowScreen, typeSize.isAccessibilitySize)
        .tint(theme.brass).preferredColorScheme(.dark)
    }

    private var computerCard: some View {
        ModeCard(icon: "cpu", title: "컴퓨터 대전", subtitle: "컴퓨터 1–3명과 점수를 겨룬다",
                 identifier: "menu.apple.bot", expanded: expanded, minimumButtonHeight: 44) {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { expanded.toggle() }
        } accessory: {
            if expanded {
                VStack(spacing: 12) {
                    choiceLayout {
                        ForEach(1...3, id: \.self) { count in
                            Button { computers = count } label: {
                                HStack(spacing: 6) {
                                    if computers == count { Image(systemName: "checkmark") }
                                    Text("\(count)명")
                                }
                                .frame(maxWidth: .infinity, minHeight: 26)
                                .brassButton(prominent: computers == count, compact: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("apple.menu.computers.\(count)")
                            .accessibilityLabel("컴퓨터 \(count)명")
                            .accessibilityAddTraits(computers == count ? .isSelected : [])
                        }
                    }
                    choiceLayout {
                        ForEach(BotDifficulty.allCases, id: \.self) { level in
                            Button { onStart(Array(repeating: level, count: computers)) } label: {
                                Text(level.displayName)
                                    .frame(maxWidth: .infinity, minHeight: 26)
                                    .brassButton(prominent: level == .normal, compact: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("apple.menu.level.\(level.rawValue)")
                            .accessibilityLabel("컴퓨터 대전, \(level.displayName)")
                        }
                    }
                }.padding(.top, 12)
            }
        }
    }

    private var choiceLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
    }
}
