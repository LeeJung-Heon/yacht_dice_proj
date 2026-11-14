import SwiftUI
import GameCore

struct SnakesMenu: View {
    let onStart: (_ computers: Int, _ map: SnakesMapChoice) -> Void
    let onBack: () -> Void
    let onGuide: () -> Void
    var resume: (subtitle: String, action: () -> Void)? = nil
    var onOnline: (() -> Void)? = nil
    @State private var computers = 1
    @State private var choice = SnakesMapChoice.map(.gym)
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let theme = Theme.felt.accented(for: .snakes)

    private var reduced: Bool { reduceMotion || ProcessInfo.processInfo.arguments.contains("-snakesReduceMotion") }

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground().accessibilityHidden(true)
                ScrollView {
                    VStack(spacing: 14) {
                        Text("뱀주사위").font(.largeTitle.weight(.heavy)).foregroundStyle(theme.ivory)
                            .accessibilityAddTraits(.isHeader).padding(.vertical, 16)
                        if let resume {
                            ModeCard(icon: "bookmark.fill", title: "이어하기", subtitle: resume.subtitle,
                                     identifier: "snakes.menu.resume", action: resume.action)
                        }
                        computerCard
                        if let onOnline {
                            ModeCard(icon: "network", title: "온라인 대전", subtitle: "로비에서 방을 찾거나 만든다",
                                     identifier: "menu.snakes.online", action: onOnline)
                        }
                        MissionMenuSection(game: .snakes)
                        ModeCard(icon: "book.closed", title: "규칙", subtitle: "",
                                 identifier: "snakes.menu.guide", action: onGuide)
                    }.padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onBack) { Image(systemName: "chevron.left").foregroundStyle(theme.ivory) }
                        .accessibilityLabel("허브로").accessibilityIdentifier("snakes.menu.back")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .environment(\.theme, theme)
        .environment(\.isNarrowScreen, typeSize.isAccessibilitySize)
        .tint(theme.brass).preferredColorScheme(.dark)
    }

    private var computerCard: some View {
        ModeCard(icon: "cpu", title: "컴퓨터 대전", subtitle: "컴퓨터 1–3명, 맵을 골라 겨룬다",
                 identifier: "menu.snakes.bot", expanded: expanded) {
            withAnimation(reduced ? nil : .easeOut(duration: 0.2)) { expanded.toggle() }
        } accessory: {
            if expanded {
                VStack(spacing: 12) {
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                    layout {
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
                            .accessibilityIdentifier("snakes.menu.computers.\(count)")
                            .accessibilityLabel("컴퓨터 \(count)명")
                            .accessibilityAddTraits(computers == count ? .isSelected : [])
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
                        ForEach(Snakes.MapID.allCases, id: \.self) { map in mapButton(.map(map)) }
                        mapButton(.random)
                    }
                    Button { onStart(computers, choice) } label: {
                        Text("시작").frame(maxWidth: .infinity, minHeight: 26).brassButton(compact: true)
                    }.buttonStyle(.plain).accessibilityIdentifier("snakes.menu.start")
                }.padding(.top, 12)
            }
        }
    }

    private func mapButton(_ item: SnakesMapChoice) -> some View {
        let map: Snakes.MapID? = if case .map(let map) = item { map } else { nil }
        let selected = choice == item
        return Button { choice = item; if case .map(let map) = item { SnakesAssets.warm(map) } } label: {
            HStack(spacing: 8) {
                Group {
                    if let map { SnakesMapThumbnail(map: map) }
                    else { Image(systemName: "shuffle").font(.system(size: 24, weight: .bold)) }
                }.frame(width: 44, height: 40).accessibilityHidden(true)
                Text(map.map(SnakesGuide.title) ?? "무작위")
                    .font(.caption.bold()).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold))
                    .opacity(selected ? 1 : 0).accessibilityHidden(true)
            }
            .padding(10).frame(maxWidth: .infinity)
            .foregroundStyle(selected ? theme.brassInk : theme.ink)
            .background(selected ? theme.brass : theme.raised, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("snakes.menu.map.\(map?.rawValue ?? "random")")
        .accessibilityLabel(map.map(SnakesGuide.title) ?? "무작위")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
