import SwiftUI

struct ArcheryMenu: View {
    let container: AppContainer
    @Environment(\.theme) private var inheritedTheme
    private var theme: Theme { inheritedTheme.accented(for: .archery) }
    @State private var names = ["나", "상대"]
    @State private var showingLocalSetup = false
    @State private var showingOnline = false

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
                        if let saved = container.savedRecord, saved.game == "archery" {
                            ModeCard(icon: "bookmark.fill", title: "이어하기", subtitle: saved.mode.title, identifier: "menu.resume") {
                                container.resumeSavedGame()
                            }
                        }
                        ModeCard(icon: "person.2", title: "로컬 2인", subtitle: "한 기기에서 번갈아 쏜다", identifier: "menu.archery.local") {
                            showingLocalSetup = true
                        }
                        ComputerModeCard(game: .archery) { container.startArcheryBot($0) }
                        ModeCard(icon: "network", title: "온라인 대전", subtitle: "방 코드로 친구와 겨룬다", identifier: "menu.archery.online") {
                            showingOnline = true
                        }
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
            .navigationDestination(isPresented: $showingOnline) { OnlineMenu(container: container, game: .archery) }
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
    }
}

/// 장면과 조작을 다음 작업에서 연결할 자리다.
struct ArcheryPlaceholder: View {
    let onReturn: () -> Void
    private let theme = Theme.felt.accented(for: .archery)
    @State private var scene = ArcheryScene()
    var body: some View {
        ZStack {
            FeltBackground()
            VStack {
                HStack {
                    Button(action: onReturn) { Image(systemName: "chevron.left") }
                        .accessibilityLabel("메뉴로").accessibilityIdentifier("header.menu")
                    Text("활쏘기").font(.title2.bold())
                    Spacer()
                }.padding()
                ArcheryFieldView(scene: scene)
            }
        }.foregroundStyle(theme.ink).environment(\.theme, theme)
    }
}
