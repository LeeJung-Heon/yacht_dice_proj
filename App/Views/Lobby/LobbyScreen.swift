import SwiftUI

/// 게임별 로비. 열린 방을 2×3 상자로 보이고, 아이콘 필터로 거르며, 팝업으로 방을 만든다.
/// 로그인과 닉네임은 들어올 때 묻는다. 방 목록과 초대로 함께 둘 사람을 찾는다.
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
                FeltBackground().accessibilityHidden(true)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        topRow
                        if let row = resumable { resumeCard(row) }
                        if let mine = rooms.room, mine.game == game.rawValue {
                            myRoomCard(mine)
                        }
                        LobbyFilterBar(filters: Binding(get: { rooms.filters }, set: { rooms.filters = $0 }))
                            // 글자 없는 아이콘이 고정 폭 단추 밖으로 커지지 않게 한다.
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        if rooms.lobbyPhase == .idle || rooms.lobbyPhase == .loading {
                            RoomLoadingPlaceholder(kind: .lobby)
                        } else if emptyLobbyVisible {
                            emptyLobby
                        } else {
                            if rooms.lobbyPhase == .failed { failedLobby }
                            if !rooms.lobby.isEmpty { roomGrid }
                        }
                        if let message {
                            Text(message).font(.footnote.weight(.semibold)).foregroundStyle(theme.error).accessibilityIdentifier("lobby.message")
                        }
                        if !emptyLobbyVisible { createButton.padding(.top, 4) }
                    }
                    .padding(16)
                }
                .refreshable { await reload() }
                .accessibilityHidden(showingCreate || passwordRoom != nil)
                if showingCreate {
                    DimmedPopup(onDismiss: { showingCreate = false }) {
                        CreateRoomSheet(game: game, available: balance, defaultTitle: defaultTitle, onCancel: { showingCreate = false }) { title, stake, capacity, password, snakesMap, archeryVenue in
                            do {
                                try await rooms.create(game: game, title: title, stake: stake, capacity: capacity, password: password, snakesMap: snakesMap, archeryVenue: archeryVenue)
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
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            // 방 만들기·비밀번호 팝업 동안 뒤로 툴바를 숨긴다.
            .toolbar(showingCreate || passwordRoom != nil ? .hidden : .visible, for: .navigationBar)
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

    private var emptyLobbyVisible: Bool { rooms.lobby.isEmpty && rooms.lobbyPhase == .loaded }

    private var roomGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2),
                  spacing: 10) {
            ForEach(rooms.lobby) { room in
                Button { tap(room) } label: { RoomCard(room: room, game: game) }
                    .buttonStyle(.plain).disabled(room.tone == .full)
                    .accessibilityIdentifier("lobby.room.\(room.id.uuidString.lowercased())")
                    .accessibilityHint(room.isFull ? "빈자리가 없어 들어갈 수 없다" : room.locked ? "비밀번호를 입력하고 들어간다" : "이 방의 대기실로 들어간다")
            }
        }
    }

    private var createButton: some View {
        Button { showingCreate = true } label: {
            Label("방 만들기", systemImage: "plus.circle.fill").frame(maxWidth: .infinity).brassButton(prominent: true)
        }
        .buttonStyle(.plain).accessibilityIdentifier("lobby.create")
    }

    private var emptyLobby: some View {
        VStack(spacing: 16) {
            RoomEmptyMessage(title: rooms.lobbyIsFilteredEmpty ? "조건에 맞는 방이 없다" : "열린 방이 없다",
                             symbol: "die.face.5.fill", artworkLabel: "빈 탁자", identifier: "lobby.empty")
            if rooms.lobbyIsFilteredEmpty {
                Button { rooms.filters = LobbyFilters(openSeat: false, noPassword: false, affordable: false) } label: {
                    Text("필터 풀기").frame(maxWidth: .infinity).brassButton(prominent: false)
                }
                .buttonStyle(.plain).accessibilityIdentifier("lobby.filters.clear")
            }
            createButton
        }
        .paperCard(ConcentricCards.button(inset: 16), fill: LobbyPalette.card)
    }

    private var failedLobby: some View {
        VStack(spacing: 16) {
            RoomEmptyMessage(title: "목록을 읽지 못했다", symbol: "wifi.exclamationmark", artworkLabel: "연결 끊김", identifier: "lobby.error")
            Button { Task { await reload() } } label: {
                Text("다시 읽기").frame(maxWidth: .infinity).brassButton(prominent: true)
            }
            .buttonStyle(.plain).accessibilityIdentifier("lobby.retry")
        }
        .paperCard(ConcentricCards.button(inset: 16), fill: LobbyPalette.card)
    }

    private var topRow: some View {
        // 잔액을 줄임표로 줄이지 않고, 한 줄에 안 들어갈 때만 아래로 옮긴다.
        ViewThatFits(in: .horizontal) {
            HStack {
                lobbyTitle.fixedSize()
                Spacer()
                if let balance { BalanceChip(balance: balance).fixedSize() }
            }
            VStack(alignment: .leading, spacing: 8) {
                lobbyTitle
                if let balance { BalanceChip(balance: balance).fixedSize() }
            }
        }
    }

    private var lobbyTitle: some View {
        Text("열린 방").font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
            .accessibilityAddTraits(.isHeader).accessibilityIdentifier("lobby.heading")
    }

    @ViewBuilder private func myRoomCard(_ room: RoomState) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            // 큰 글자에서는 그림과 제목을 나눠 그림이 카드 모서리나 글자를 덮지 않게 한다.
            Button { container.showRoom(game) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "person.2.fill").font(.system(size: 24, weight: .heavy))
                            .accessibilityHidden(true)
                        Text("대기실").font(.headline.weight(.heavy))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 20, weight: .heavy))
                            .accessibilityHidden(true)
                    }
                    Text(room.title).font(.headline.weight(.heavy))
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("lobby.myRoom.title")
                    ViewThatFits(in: .horizontal) {
                        Text("\(room.seats.count)/\(room.capacity)명 · 앉아 있는 방").fixedSize()
                        Text("\(room.seats.count)/\(room.capacity)명\n앉아 있는 방").fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption.weight(.medium))
                }
                .foregroundStyle(theme.brassInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .paperCard(padding: 14, cornerRadius: 22, fill: theme.brass, bottom: theme.brassDeep, highlight: theme.ink.opacity(0.18))
            }
            .buttonStyle(.plain).accessibilityIdentifier("lobby.myRoom")
        } else {
            ModeCard(icon: "person.2.fill", title: "대기실 · \(room.title)", subtitle: "\(room.seats.count)/\(room.capacity)명 · 앉아 있는 방",
                     identifier: "lobby.myRoom", prominent: true) { container.showRoom(game) }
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
