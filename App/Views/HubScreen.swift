import SwiftUI

/// 시작 화면. 게임 타일 다섯과 진행 중인 판·전적 카드.
struct HubScreen: View {
    let container: AppContainer
    private let theme = Theme.felt
    @State private var showingSettings = false
    @State private var showingLogin = false
    @State private var showingNickname = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        // 큰 글자에서는 제목과 프로필 단추를 두 줄로 나눠 번호가 화면 밖으로 밀리지 않게 한다.
                        let header = dynamicTypeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
                        header {
                            Text("게임 테이블").font(.system(.largeTitle, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Spacer(minLength: 0)
                            VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 6) {
                                HStack(spacing: 8) {
                                    if container.account.isSignedIn {
                                        InviteBadgeButton(count: container.rooms.invites.count) { Task { await container.openInvites() } }
                                    }
                                    ProfileButton(account: container.account) { showingLogin = true }
                                }
                                // 초대 아이콘이 붙어도 닉네임#번호는 줄이지 않고 제목이 대신 줄어든다.
                                .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                                if let status = container.wallet.status { BalanceChip(balance: status.balance) }
                            }
                        }
                        .padding(.vertical, 8)

                        if container.wallet.status != nil { AttendanceCard(wallet: container.wallet) }

                        if let notice = container.account.notice {
                            Text(notice).font(.footnote.weight(.heavy)).foregroundStyle(theme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .paperCard(padding: 12)
                                .accessibilityIdentifier("account.notice")
                                .task {
                                    try? await Task.sleep(for: .seconds(4))
                                    container.account.notice = nil
                                }
                        }

                        if let room = container.rooms.room, let game = GameID(rawValue: room.game) {
                            ModeCard(icon: "person.2.fill", title: "대기실 · \(room.title)", subtitle: "\(game.title) · \(room.seats.count)/\(room.capacity)명",
                                     identifier: "hub.room", prominent: true) { container.showRoom(game) }
                        }

                        if let saved = container.savedRecord, let game = GameID(rawValue: saved.game) {
                            ModeCard(icon: "bookmark.fill", title: "이어하기 · \(game.title)", subtitle: saved.mode.title,
                                     identifier: "hub.resume", prominent: true) { container.resumeSavedGame() }
                        }

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                                 count: dynamicTypeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                            ForEach(GameID.allCases.filter { $0 != .archery }, id: \.self) { game in
                                Button { container.showMenu(game) } label: {
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack(alignment: .top) {
                                            gameBadge(game)
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 16, weight: .heavy))
                                                .foregroundStyle(theme.inkSecondary)
                                                .padding(.top, 10)
                                                .accessibilityHidden(true)
                                        }
                                        Text(game.title).font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                                        Text(game.isAvailable ? game.subtitle : "준비 중").font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 146, alignment: .topLeading)
                                    .paperCard(ConcentricCards.hub)
                                    .opacity(game.isAvailable ? 1 : 0.55)
                                }
                                .buttonStyle(.plain)
                                .disabled(!game.isAvailable)
                                .accessibilityIdentifier("hub.\(game.rawValue)")
                                .accessibilityLabel("\(game.title)\(game.isAvailable ? "" : ", 준비 중")")
                            }
                        }

                        Button { container.showMenu(.archery) } label: {
                            HStack(spacing: 14) {
                                gameBadge(.archery)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(GameID.archery.title).font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                                    Text(GameID.archery.subtitle).font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.system(size: 16, weight: .heavy))
                                    .foregroundStyle(theme.inkSecondary).accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .paperCard(ConcentricCards.hub)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("hub.archery").accessibilityLabel(GameID.archery.title)

                        RecordsCard(container: container)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .task { await container.bootstrap() }
            // 허브가 보이는 동안 받은 초대를 30초마다 다시 읽어 숫자 배지를 고친다.
            .task(id: container.account.isSignedIn) {
                guard container.account.isSignedIn else { return }
                while !Task.isCancelled {
                    await container.rooms.loadInvites()
                    try? await Task.sleep(for: .seconds(30))
                }
            }
            .navigationDestination(for: RecordsRoute.self) { _ in RecordsScreen(container: container) }
            .navigationDestination(for: ProfileRoute.self) { _ in ProfileScreen(container: container) }
            .navigationDestination(for: WalletRoute.self) { _ in WalletScreen(wallet: container.wallet) }
            .navigationDestination(for: AdminRoute.self) { _ in AdminScreen(profiles: container.profiles) }
            .navigationDestination(isPresented: Binding(get: { container.showAdmin }, set: { container.showAdmin = $0 })) {
                AdminScreen(profiles: container.profiles)
            }
            .sheet(isPresented: $showingLogin, onDismiss: {
                if container.account.needsNickname { showingNickname = true }
            }) { LoginSheet(account: container.account) }
            .sheet(isPresented: $showingNickname) { NicknameSheet(account: container.account) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingSettings = true } label: { Image(systemName: "gearshape.fill").foregroundStyle(theme.ivory) }
                        .accessibilityIdentifier("menu.settings").accessibilityLabel("설정")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingSettings) { SettingsSheet() }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
    }

    /// 타일 왼쪽 위 모서리를 차지하므로 밑층·면·빛줄 모두 타일과 동심인 반지름을 쓴다.
    private func gameBadge(_ game: GameID) -> some View {
        Image(systemName: game.filledIcon)
            .font(.system(size: 28, weight: .heavy))
            .foregroundStyle(GameAccent.of(game).ink.color)
            .frame(width: 48, height: 48)
            .background {
                RoundedRectangle(cornerRadius: ConcentricCards.hub.innerRadius)
                    .fill(GameAccent.of(game).deep.color).offset(y: 3)
                RoundedRectangle(cornerRadius: ConcentricCards.hub.innerRadius)
                    .fill(GameAccent.of(game).fill.color)
                RoundedRectangle(cornerRadius: ConcentricCards.hub.innerRadius)
                    .strokeBorder(theme.ink.opacity(0.2), lineWidth: 2.5)
                    .mask(alignment: .top) { Rectangle().frame(height: 12) }
            }
    }
}

/// 허브의 "전체 보기"가 미는 목적지. 값 하나뿐이라 빈 구조체다.
struct RecordsRoute: Hashable {}

/// 게임별 승·패·무와 최근 세 판. 전체는 `RecordsScreen`이 보여준다.
struct RecordsCard: View {
    let container: AppContainer
    private let theme = Theme.felt

    private var records: [RecordRow] { container.records.records }
    private var recent: [RecentMatch] { container.records.recent }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("전적").font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                Spacer()
                NavigationLink(value: RecordsRoute()) {
                    Text("전체 보기").font(.caption.weight(.semibold)).foregroundStyle(theme.brass)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("hub.records.all")
            }

            if records.isEmpty {
                Label("아직 전적이 없다", systemImage: "trophy.fill").font(.callout.weight(.medium)).foregroundStyle(theme.inkSecondary)
            } else {
                ForEach(records, id: \.game) { row in
                    HStack {
                        Text(GameID(rawValue: row.game)?.title ?? row.game).font(.body.weight(.medium)).foregroundStyle(theme.ink)
                        Spacer()
                        Text("승 \(row.wins) · 패 \(row.losses) · 무 \(row.draws)")
                            .font(.callout.weight(.medium).monospacedDigit()).foregroundStyle(theme.inkSecondary)
                    }
                }
            }

            if !recent.isEmpty {
                Divider().overlay(theme.paperLine)
                ForEach(recent.prefix(3), id: \.id) { match in
                    RecentRow(match: match)
                }
            }

            gameCenterLine
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperCard(padding: 14, fill: theme.plate)
        .environment(\.theme, theme)
        .accessibilityIdentifier("hub.records")
    }

    @ViewBuilder
    private var gameCenterLine: some View {
        switch container.gameCenter.authState {
        case .authenticated(_, let name):
            Label("Game Center · \(name)", systemImage: "person.crop.circle.fill")
                .font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
        case .unavailable:
            Text("Game Center 미로그인 — 전적은 이 기기에만 남는다")
                .font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
        case .unknown:
            EmptyView()
        }
    }
}

/// 최근 매치 한 줄: 게임 · 상대 · 결과. 전적 화면은 끝난 날짜까지 보여준다.
struct RecentRow: View {
    let match: RecentMatch
    var showsDate = false
    private let theme = Theme.felt

    var body: some View {
        HStack(spacing: 8) {
            Text(GameID(rawValue: match.game)?.title ?? match.game)
                .font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
            Text(match.opponent).font(.body.weight(.medium)).foregroundStyle(theme.ink).lineLimit(1)
            if showsDate, let finishedAt = match.finishedAt {
                Text(finishedAt.formatted(.dateTime.month().day()))
                    .font(.caption2.weight(.medium)).foregroundStyle(theme.inkSecondary)
            }
            Spacer()
            Text(match.result)
                .font(.caption.weight(.semibold))
                .foregroundStyle(match.result == "승" ? theme.brassInk : theme.inkSecondary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(match.result == "승" ? theme.brass : theme.raised))
        }
        .accessibilityElement(children: .combine)
    }
}
