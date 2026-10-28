import SwiftUI

/// 게임별 로비. 열린 방을 2×3 상자로 보이고, 아이콘 필터로 거르며, 팝업으로 방을 만든다.
/// 로그인과 닉네임은 들어올 때 묻고, 방 코드 화면(예전 앱 친구의 방)은 오른쪽 위 "코드"로 간다.
struct LobbyScreen: View {
    let container: AppContainer
    let game: GameID
    private let theme = Theme.felt
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingCreate = false
    @State private var passwordRoom: LobbyRoom?
    @State private var message: String?
    @State private var showingLogin = false
    @State private var showingNickname = false
    @State private var showingCode = false

    private var rooms: RoomStore { container.rooms }
    private var account: AccountSession { container.account }
    private var balance: Int? { container.wallet.status?.balance }
    private var resumable: MatchRow? {
        guard let uid = container.supabase.uid else { return nil }
        if case .resume(let row) = onlineMenuCards(matches: container.supabase.myMatches, game: game, uid: uid).first { return row }
        return nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground().accessibilityIdentifier("lobby.screen")
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        topRow
                        if let row = resumable { resumeCard(row) }
                        if let mine = rooms.room, mine.game == game.rawValue {
                            ModeCard(icon: "person.2.fill", title: "대기실 · \(mine.title)", subtitle: "\(mine.seats.count)/\(mine.capacity)명 · 앉아 있는 방",
                                     identifier: "lobby.myRoom", prominent: true) { container.showRoom(game) }
                        }
                        LobbyFilterBar(filters: Binding(get: { rooms.filters }, set: { rooms.filters = $0 }))
                        if rooms.lobby.isEmpty {
                            Text("열린 방이 없다. 방을 만들어 보자.").font(.callout.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                                .frame(maxWidth: .infinity, minHeight: 120).accessibilityIdentifier("lobby.empty")
                        } else {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2),
                                      spacing: 10) {
                                ForEach(rooms.lobby) { room in
                                    Button { tap(room) } label: { RoomCard(room: room, game: game) }
                                        .buttonStyle(.plain).disabled(room.tone == .full)
                                        .accessibilityIdentifier("lobby.room.\(room.id.uuidString.lowercased())")
                                }
                            }
                        }
                        if let message {
                            Text(message).font(.footnote.weight(.semibold)).foregroundStyle(theme.error).accessibilityIdentifier("lobby.message")
                        }
                        Button { showingCreate = true } label: {
                            Label("방 만들기", systemImage: "plus.circle.fill").frame(maxWidth: .infinity).brassButton(prominent: true)
                        }
                        .buttonStyle(.plain).padding(.top, 4)
                        .accessibilityIdentifier("lobby.create")
                    }
                    .padding(16)
                }
                .refreshable { await reload() }
                if showingCreate {
                    DimmedPopup(onDismiss: { showingCreate = false }) {
                        CreateRoomSheet(game: game, available: balance, defaultTitle: defaultTitle, onCancel: { showingCreate = false }) { title, stake, capacity, password in
                            do {
                                try await rooms.create(game: game, title: title, stake: stake, capacity: capacity, password: password)
                                showingCreate = false
                                container.showRoom(game)
                                return nil
                            } catch { return error.localizedDescription }
                        }
                    }
                }
                if let room = passwordRoom {
                    DimmedPopup(onDismiss: { passwordRoom = nil }) {
                        PasswordPrompt(title: room.title, onCancel: { passwordRoom = nil }) { password in
                            do {
                                try await rooms.join(room.id, password: password)
                                passwordRoom = nil
                                container.showRoom(game)
                                return nil
                            } catch { return error.localizedDescription }
                        }
                    }
                }
            }
            .navigationTitle("\(game.title) 로비")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { container.showMenu(game) } label: { Image(systemName: "chevron.left").foregroundStyle(theme.ivory) }
                        .accessibilityIdentifier("lobby.back").accessibilityLabel("게임 메뉴로")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingCode = true } label: { Text("코드").font(.subheadline.weight(.heavy)).foregroundStyle(theme.ivory) }
                        .accessibilityIdentifier("lobby.code").accessibilityLabel("방 코드로 들어가기")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            // 방 만들기·비밀번호 팝업 동안 뒤로·코드 툴바를 숨긴다.
            .toolbar(showingCreate || passwordRoom != nil ? .hidden : .visible, for: .navigationBar)
            .navigationDestination(isPresented: $showingCode) { OnlineMenu(container: container, game: game) }
            .navigationDestination(for: WalletRoute.self) { _ in WalletScreen(wallet: container.wallet) }
            .sheet(isPresented: $showingLogin, onDismiss: {
                if !account.isSignedIn { container.showMenu(game) } else if account.needsNickname { showingNickname = true }
            }) { LoginSheet(account: account) }
            .sheet(isPresented: $showingNickname, onDismiss: { if account.needsNickname { container.showMenu(game) } }) {
                NicknameSheet(account: account)
            }
            // 로그인·닉네임을 마치면 다시 들어가 목록 읽기를 시작한다.
            .task(id: account.isSignedIn && !account.needsNickname) { await enter() }
            .onChange(of: rooms.filters) { _, _ in Task { await reload() } }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
    }

    private var topRow: some View {
        HStack {
            Text("열린 방").font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
            Spacer()
            if let balance { BalanceChip(balance: balance) }
        }
    }

    private var defaultTitle: String {
        "\(account.displayName.map { String($0.split(separator: "#").first ?? "") } ?? "나")의 방"
    }

    private func resumeCard(_ row: MatchRow) -> some View {
        Button { _ = container.openSupabaseMatch(row) } label: {
            Label("진행 중인 판 이어하기", systemImage: "play.circle.fill").frame(maxWidth: .infinity).brassButton(prominent: false)
        }
        .buttonStyle(.plain).accessibilityIdentifier("online.resume")
    }

    private func tap(_ room: LobbyRoom) {
        message = nil
        if room.locked { passwordRoom = room; return }
        Task {
            do { try await rooms.join(room.id, password: nil); container.showRoom(game) }
            catch { message = error.localizedDescription; await reload() }
        }
    }

    private func reload() async { await rooms.loadLobby(game: game, balance: balance) }

    /// 로그인·닉네임을 확인하고, 화면이 보이는 동안 5초마다 목록을 다시 읽는다.
    private func enter() async {
        if !account.isFixture { await container.supabase.restoreSession() }
        if !account.isSignedIn { showingLogin = true; return }
        if account.needsNickname { showingNickname = true; return }
        await container.wallet.refresh()
        if !account.isFixture { await container.supabase.reloadMatches() }
        while !Task.isCancelled {
            await reload()
            try? await Task.sleep(for: .seconds(5))
        }
    }
}
