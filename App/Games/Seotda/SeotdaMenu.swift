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
    @State private var level: BotDifficulty = .normal
    @Environment(\.dynamicTypeSize) private var typeSize
    private let theme = SeotdaStyle.theme

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground().accessibilityHidden(true)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 14) {
                            Image(systemName: "rectangle.fill.on.rectangle.fill").foregroundStyle(theme.brass)
                            Text("섯다").foregroundStyle(theme.ink)
                        }.font(.largeTitle.bold()).padding(.vertical, 14).accessibilityAddTraits(.isHeader)
                        Text("컴퓨터").font(.headline)
                        choiceLayout {
                            ForEach(1...3, id: \.self) { count in
                                choice("\(count)", id: "seotda.menu.computers.\(count)", selected: computers == count) { computers = count }
                                    .accessibilityLabel("컴퓨터 \(count)명")
                            }
                        }
                        choiceLayout {
                            ForEach(BotDifficulty.allCases, id: \.self) { value in
                                choice(value.displayName, id: "seotda.menu.level.\(value.rawValue)", selected: level == value) { level = value }
                            }
                        }
                        SeotdaButton(title: "시작", id: "seotda.menu.start", prominent: true) { onStart(computers, level) }
                        if let onOnline {
                            ModeCard(icon: "network", title: "온라인 대전", subtitle: "로비에서 방을 찾거나 만든다", identifier: "menu.seotda.online", action: onOnline)
                        }
                        if let resume {
                            Button(action: resume.action) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Label("이어 하기", systemImage: "bookmark.fill").font(.headline)
                                    Text(resume.subtitle).font(.subheadline)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
                                    .background(theme.paper, in: RoundedRectangle(cornerRadius: 24))
                            }.buttonStyle(.plain).accessibilityIdentifier("seotda.menu.resume")
                        }
                        SeotdaButton(title: "족보", id: "seotda.menu.guide", action: onGuide)
                        SeotdaButton(title: "화투 그림 출처", id: "seotda.menu.attribution", action: onAttribution)
                    }.padding(16)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onBack) { Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityLabel("허브로").accessibilityIdentifier("seotda.menu.back")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .foregroundStyle(theme.ink).tint(theme.brass).preferredColorScheme(.dark)
    }

    private var choiceLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
    }

    private func choice(_ title: String, id: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if selected { Image(systemName: "checkmark").font(.caption.bold()) }
                Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 44).padding(8)
            .foregroundStyle(selected ? theme.brassInk : theme.ink)
            .background(selected ? theme.brass : theme.paper, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
