import SwiftUI

struct ArcheryMenu: View {
    let container: AppContainer
    @Environment(\.theme) private var inheritedTheme
    private var theme: Theme { inheritedTheme.accented(for: .archery) }
    @AppStorage("archery.venue") private var selectedVenue = "random"
    @State private var previewVenue = ArcheryVenue.allCases.randomElement()!
    @State private var names = ["나", "상대"]
    @State private var showingLocalSetup = false

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        VStack(spacing: 6) {
                            Text("활쏘기").font(.system(.largeTitle, design: .rounded, weight: .heavy)).foregroundStyle(theme.ivory)
                            Text("세 라운드 · 각 아홉 발").font(.caption.weight(.semibold)).foregroundStyle(theme.brass)
                        }.padding(.top, 8).padding(.bottom, 10)
                        venuePicker
                        if let saved = container.savedRecord, saved.game == "archery" {
                            ModeCard(icon: "bookmark.fill", title: "이어하기", subtitle: saved.mode.title, identifier: "menu.resume") {
                                container.resumeSavedGame()
                            }
                        }
                        ModeCard(icon: "person.2", title: "로컬 2인", subtitle: "한 기기에서 번갈아 쏜다", identifier: "menu.archery.local") {
                            showingLocalSetup = true
                        }
                        ComputerModeCard(game: .archery) { container.startArcheryBot($0) }
                        ModeCard(icon: "network", title: "온라인 대전", subtitle: "로비에서 방을 찾거나 만든다", identifier: "menu.archery.online") {
                            container.showLobby(.archery)
                        }
                        MissionMenuSection(game: .archery)
                    }.padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { container.returnToHub() } label: { Image(systemName: "chevron.left").foregroundStyle(theme.ivory) }
                        .accessibilityIdentifier("menu.back").accessibilityLabel("허브로")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingLocalSetup) {
                NavigationStack {
                    Form {
                        TextField("나", text: $names[0]).accessibilityIdentifier("menu.archery.name.0")
                        TextField("상대", text: $names[1]).accessibilityIdentifier("menu.archery.name.1")
                    }
                    .scrollContentBackground(.hidden)
                    .background { FeltBackground() }
                    .navigationTitle("로컬 2인")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("시작") {
                                showingLocalSetup = false
                                container.startArcheryLocal(names: names.map { $0.trimmingCharacters(in: .whitespaces).isEmpty ? "플레이어" : $0 })
                            }.accessibilityIdentifier("menu.archery.local.start")
                        }
                        ToolbarItem(placement: .cancellationAction) { Button("취소") { showingLocalSetup = false } }
                    }
                }
            }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .preferredColorScheme(.dark)
        // 판을 고르는 동안 들판 텍스처를 메인 스레드 밖에서 미리 그려 두어 첫 판을 열 때 그리지 않는다.
        .task(id: selectedVenue) {
            await ArcheryFieldTextures.prepare()
            try? await ArcheryAssets.prepare(venue: ArcheryVenue(rawValue: selectedVenue) ?? previewVenue)
        }
    }

    private var venuePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                venueButton(nil)
                ForEach(ArcheryVenue.allCases, id: \.self) { venueButton($0) }
            }.padding(.vertical, 4)
        }
        .accessibilityIdentifier("menu.archery.venues")
    }

    private func venueButton(_ venue: ArcheryVenue?) -> some View {
        let key = venue?.rawValue ?? "random"
        return Button { selectedVenue = key } label: {
            VStack(spacing: 5) {
                if let venue, let url = Bundle.main.url(forResource: "\(venue.rawValue)-thumb", withExtension: "jpg"),
                   let image = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 104, height: 64).clipped()
                } else {
                    Image(systemName: "shuffle").frame(width: 104, height: 64).background(theme.leather)
                }
                Text(venue?.title ?? "무작위").font(.caption.weight(.semibold))
            }.padding(4).background(selectedVenue == key ? theme.brass.opacity(0.25) : .clear)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selectedVenue == key ? theme.brass : .clear, lineWidth: 2))
        }.buttonStyle(.plain).accessibilityIdentifier("menu.archery.venue.\(key)")
            .accessibilityAddTraits(selectedVenue == key ? .isSelected : [])
    }
}
