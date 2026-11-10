import SwiftUI
import YachtBot

struct SeotdaMenu: View {
    let onStart: (_ computers: Int, _ level: BotDifficulty) -> Void
    let onBack: () -> Void
    let onGuide: () -> Void
    let onAttribution: () -> Void
    var resume: (subtitle: String, action: () -> Void)? = nil
    var onOnline: (() -> Void)? = nil
    @State private var computers = 1
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let theme = SeotdaStyle.theme

    private var reduced: Bool { reduceMotion || ProcessInfo.processInfo.arguments.contains("-seotdaReduceMotion") }

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground().accessibilityHidden(true)
                ScrollView {
                    VStack(spacing: 14) {
                        Text("섯다").font(.largeTitle.weight(.heavy)).foregroundStyle(theme.ivory)
                            .accessibilityAddTraits(.isHeader).padding(.vertical, 16)
                        if let resume {
                            ModeCard(icon: "bookmark.fill", title: "이어하기", subtitle: resume.subtitle,
                                     identifier: "seotda.menu.resume", action: resume.action)
                        }
                        computerCard
                        if let onOnline {
                            ModeCard(icon: "network", title: "온라인 대전", subtitle: "로비에서 방을 찾거나 만든다",
                                     identifier: "menu.seotda.online", action: onOnline)
                        }
                        MissionMenuSection(game: .seotda)
                        ModeCard(icon: "book.closed", title: "족보와 규칙", subtitle: "",
                                 identifier: "seotda.menu.guide", action: onGuide)
                        ModeCard(icon: "photo.on.rectangle", title: "화투 그림 출처", subtitle: "",
                                 identifier: "seotda.menu.attribution", action: onAttribution)
                    }.padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onBack) { Image(systemName: "chevron.left").foregroundStyle(theme.ivory) }
                        .accessibilityLabel("허브로").accessibilityIdentifier("seotda.menu.back")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .environment(\.theme, theme)
        .environment(\.isNarrowScreen, typeSize.isAccessibilitySize)
        .tint(theme.brass).preferredColorScheme(.dark)
    }

    private var computerCard: some View {
        ModeCard(icon: "cpu", title: "컴퓨터 대전", subtitle: "컴퓨터 1–3명과 겨룬다",
                 identifier: "menu.seotda.bot", expanded: expanded) {
            withAnimation(reduced ? nil : .easeOut(duration: 0.2)) { expanded.toggle() }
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
                            .accessibilityIdentifier("seotda.menu.computers.\(count)")
                            .accessibilityLabel("컴퓨터 \(count)명")
                            .accessibilityAddTraits(computers == count ? .isSelected : [])
                        }
                    }
                    choiceLayout {
                        ForEach(BotDifficulty.allCases, id: \.self) { level in
                            Button { onStart(computers, level) } label: {
                                Label(level.displayName, systemImage: difficultyIcon(level))
                                    .frame(maxWidth: .infinity, minHeight: 26)
                                    .brassButton(prominent: level == .normal, compact: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("seotda.menu.level.\(level.rawValue)")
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

    private func difficultyIcon(_ level: BotDifficulty) -> String {
        switch level { case .easy: "tortoise.fill"; case .normal: "hare.fill"; case .hard: "brain" }
    }
}
