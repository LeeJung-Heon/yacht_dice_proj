import SwiftUI
import GameCore

struct SnakesMenu: View {
    let onStart: (_ computers: Int,_ map: SnakesMapChoice) -> Void
    let onBack: () -> Void
    let onGuide: () -> Void
    var resume: (subtitle: String,action: () -> Void)? = nil
    var onOnline: (() -> Void)? = nil
    @State private var computers = 1
    @State private var choice = SnakesMapChoice.map(.gym)
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button(action: onBack) { Image(systemName: "chevron.left").frame(width: 44,height: 44) }
                    .accessibilityLabel("돌아가기").accessibilityIdentifier("snakes.menu.back")
                Spacer(minLength: 0)
                Text("뱀주사위").font(.title2.bold())
                Spacer(minLength: 0)
                Button(action: onGuide) { Image(systemName: "questionmark.circle").frame(width: 44,height: 44) }
                    .accessibilityLabel("규칙").accessibilityIdentifier("snakes.menu.guide")
            }.buttonStyle(.plain).font(.system(size: 21,weight: .semibold))
            ScrollView {
                VStack(alignment: .leading,spacing: 12) {
                    if let onOnline {
                        ModeCard(icon: "network", title: "온라인 대전", subtitle: "로비",
                                 identifier: "menu.snakes.online", action: onOnline)
                            .environment(\.theme, Theme.felt)
                    }
                    Text("컴퓨터").font(.headline.bold()).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 8) {
                        ForEach(1...3,id: \.self) { count in
                            Button { computers = count } label: {
                                HStack(spacing: 4) {
                                    Text("\(count)명")
                                    if computers == count { Image(systemName: "checkmark").font(.system(size: 16,weight: .bold)) }
                                }.font(typeSize.isAccessibilitySize ? .caption2.bold() : .headline.bold()).frame(maxWidth: .infinity,minHeight: 48).padding(.vertical,4)
                                    .background(computers == count ? SnakesStyle.gold : SnakesStyle.well,in: RoundedRectangle(cornerRadius: 18))
                            }.buttonStyle(.plain).accessibilityIdentifier("snakes.menu.computers.\(count)")
                                .accessibilityLabel("컴퓨터 \(count)명").accessibilityValue(computers == count ? "선택됨" : "")
                        }
                    }
                    Text("맵").font(.headline.bold()).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(),spacing: 10),count: typeSize.isAccessibilitySize ? 1 : 2),spacing: 10) {
                        ForEach(Snakes.MapID.allCases,id: \.self) { map in mapButton(.map(map)) }
                        mapButton(.random)
                    }
                    if let resume {
                        Button(action: resume.action) {
                            HStack(spacing: 10) {
                                Image(systemName: "bookmark.fill").foregroundStyle(SnakesStyle.green)
                                VStack(alignment: .leading,spacing: 4) {
                                    Text("이어 하기").font(.headline.bold())
                                    Text(resume.subtitle).font(.caption).fixedSize(horizontal: false,vertical: true)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                            }.padding(14).background(SnakesStyle.well,in: RoundedRectangle(cornerRadius: 24))
                        }.buttonStyle(.plain).accessibilityIdentifier("snakes.menu.resume")
                    }
                }.padding(.horizontal,4).padding(.bottom,4)
            }.scrollBounceBehavior(.basedOnSize)
            SnakesButton(title: "시작",id: "snakes.menu.start",prominent: true) { onStart(computers,choice) }
        }.padding(.horizontal,16).padding(.top,6).padding(.bottom,12)
            .foregroundStyle(SnakesStyle.ink).background(SnakesStyle.paper.ignoresSafeArea()).preferredColorScheme(.light)
            .preference(key: LightGameSurfacePreference.self,value: true)
    }

    private func mapButton(_ item: SnakesMapChoice) -> some View {
        let map: Snakes.MapID? = if case .map(let map) = item { map } else { nil }
        let selected = choice == item
        return Button { choice = item } label: {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                Group {
                    if let map { SnakesMapThumbnail(map: map) }
                    else { Image(systemName: "shuffle").font(.system(size: 32,weight: .bold)).foregroundStyle(SnakesStyle.green).frame(maxWidth: .infinity,maxHeight: .infinity) }
                }.frame(width: typeSize.isAccessibilitySize ? 90 : nil,height: 60).accessibilityHidden(true)
                HStack(spacing: 4) {
                    Text(map.map(SnakesGuide.title) ?? "무작위").font(.caption.bold()).fixedSize(horizontal: false,vertical: true)
                    if selected { Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(SnakesStyle.green) }
                }.frame(maxWidth: .infinity)
            }.padding(10).frame(maxWidth: .infinity)
                .background(selected ? Color(red: 0.96,green: 0.91,blue: 0.72) : .white.opacity(0.75),in: RoundedRectangle(cornerRadius: 24))
        }.buttonStyle(.plain).accessibilityIdentifier("snakes.menu.map.\(map?.rawValue ?? "random")")
            .accessibilityValue(selected ? "선택됨" : "")
    }
}
