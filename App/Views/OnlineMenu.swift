import SwiftUI
import Supabase

/// 온라인 대전 화면. 닉네임, 방 만들기(코드 표시·대기), 코드 입력, 진행 중인 매치.
/// Supabase 방 코드 방식이다. Game Center 코드는 유료 계정을 만든 뒤 쓰도록 남겨 두었다.
struct OnlineMenu: View {
    let container: AppContainer
    /// 이 화면이 만들고 여는 게임. 방을 만들 때 서버 `matches.game`에 그대로 간다.
    let game: GameID

    @State private var fixture = OnlineMenuFixture.from(ProcessInfo.processInfo.arguments)
    private var uid: UUID? { fixture?.uid ?? service.uid }
    private var rows: [MatchRow] { fixture?.rows ?? service.myMatches }
    private var cards: [OnlineMenuCard] { uid.map { onlineMenuCards(matches: rows, game: game, uid: $0) } ?? [] }
    private var activeMatch: MatchRow? {
        if case .resume(let row) = cards.first { return row }
        return nil
    }
    private var authState: SupabaseService.AuthState {
        if let fixture { return .signedIn(uid: fixture.uid) }
        // 고정 계정 인자로 그린 화면은 서버에 붙지 않고 로그인한 것으로 본다.
        if account.isFixture { return account.isSignedIn ? .signedIn(uid: Self.fixtureUID) : .signedOut }
        return service.authState
    }
    private static let fixtureUID = UUID(uuidString: "00000000-0000-4000-8000-00000000f1f1")!

    private let theme = Theme.felt
    @ScaledMetric(relativeTo: .largeTitle) private var roomCodeSize = 40
    @State private var showingLogin = false
    @State private var showingNickname = false
    @Environment(\.dismiss) private var dismiss
    @State private var codeInput = ""
    @State private var waitingRoom: MatchRow?
    @State private var busy = false
    @State private var message: String?
    @State private var waitTask: Task<Void, Never>?
    /// 입장 진행 팝업의 문구. nil이면 팝업이 없다.
    @State private var entryStatus: String?
    @State private var stake = 100_000
    /// 코드로 엿본 방. 있으면 코드 입력 대신 참가 확인 카드를 보인다.
    @State private var peeked: RoomPeek?

    private var service: SupabaseService { container.supabase }
    private var account: AccountSession { container.account }
    /// 온라인 방에는 계정의 `닉네임#번호`로 앉는다. 서버도 같은 이름으로 덮어쓴다.
    private var accountName: String { account.displayName ?? "나" }
    private var ready: Bool { account.isSignedIn && !account.needsNickname }
    private var available: Int? { container.wallet.status?.balance }

    var body: some View {
        ZStack {
            FeltBackground()
            ScrollView {
                VStack(spacing: 14) {
                    statusRow.paperCard(padding: 14)

                    if case .signedIn = authState, ready {
                        if let active = activeMatch {
                            resumeCard(active)
                        } else {
                            accountCard
                            if let room = waitingRoom { waitingCard(room) }
                            else {
                                if cards.contains(.create) { createCard }
                                if cards.contains(.join) {
                                    if let peeked {
                                        JoinConfirmCard(peek: peeked, available: available, busy: busy,
                                                        onAccept: { Task { await joinRoom() } }, onCancel: { self.peeked = nil; codeInput = "" })
                                    } else { joinCard }
                                }
                            }
                            matchesCard
                        }
                    }

                    if let message = message ?? container.onlineError {
                        Text(message).foregroundStyle(theme.error).font(.footnote.weight(.medium)).paperCard(padding: 12)
                            .accessibilityIdentifier("online.message")
                    }
                }
                .padding(16)
            }
            if let entryStatus {
                entryOverlay(entryStatus)
            }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .preferredColorScheme(.dark)
        .navigationTitle("온라인 대전 · \(game.title)")
        .toolbarBackground(.hidden, for: .navigationBar)
        .sheet(isPresented: $showingLogin, onDismiss: {
            if !account.isSignedIn { dismiss() }
            else if account.needsNickname { showingNickname = true }
            else { Task { await service.reloadMatches(); resumeWaitingRoomIfAny() } }
        }) { LoginSheet(account: account) }
        .sheet(isPresented: $showingNickname, onDismiss: {
            if account.needsNickname { dismiss() }
        }) { NicknameSheet(account: account) }
        // 지갑을 읽으면 쓸 수 있는 판돈 중 기본값을 고르고, 잔액이 줄어 고른 판돈을 못 쓰면 다시 고른다.
        .onChange(of: available, initial: true) { _, value in
            if let value, stake > value, let fallback = StakePicker.defaultStake(available: value) { stake = fallback }
        }
        .task { await container.wallet.refresh() }
        .task {
            if fixture != nil {
                resumeWaitingRoomIfAny(); return
            }
            if account.isFixture {
                if !account.isSignedIn { showingLogin = true } else if account.needsNickname { showingNickname = true }
                return
            }
            await service.restoreSession()
            if !account.isSignedIn { showingLogin = true; return }
            if account.needsNickname { showingNickname = true; return }
            resumeWaitingRoomIfAny()
            // 상대가 턴을 끝내면 앱이 닫혀 있어도 알림이 오도록 이 기기를 등록한다
            if service.uid != nil, !ProcessInfo.processInfo.arguments.contains("-noPush") {
                await PushRegistration.shared.requestAndRegister(service: service)
            }
        }
        .refreshable { if fixture == nil { await service.reloadMatches() } }
        .onChange(of: activeMatch?.id) { _, id in
            if id != nil { waitTask?.cancel(); waitingRoom = nil }
            else { resumeWaitingRoomIfAny() }
        }
        .onDisappear { waitTask?.cancel() }
    }

    // MARK: - 카드

    @ViewBuilder
    private var statusRow: some View {
        switch authState {
        case .unknown:
            Label("서버에 연결하는 중…", systemImage: "hourglass").font(.body.weight(.medium))
                .foregroundStyle(theme.inkSecondary)
                .accessibilityIdentifier("online.status")
        case .signedIn:
            Label("연결됨", systemImage: "checkmark.circle.fill").font(.body.weight(.medium))
                .foregroundStyle(theme.ink)
                .accessibilityIdentifier("online.status")
        case .signedOut:
            Label("로그인이 필요하다", systemImage: "person.crop.circle.badge.exclamationmark").font(.body.weight(.medium))
                .foregroundStyle(theme.inkSecondary)
                .accessibilityIdentifier("online.status")
        case .unavailable(let reason):
            VStack(alignment: .leading, spacing: 4) {
                Label("서버에 연결할 수 없다", systemImage: "exclamationmark.triangle.fill").font(.body.weight(.medium)).foregroundStyle(theme.ink)
                Text(reason).font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
            }
            .accessibilityIdentifier("online.status")
        }
    }

    private var accountCard: some View {
        HStack {
            Text("내 이름").font(.body.weight(.medium)).foregroundStyle(theme.inkSecondary)
            Spacer(minLength: 8)
            AccountNameText(name: accountName).font(.body.weight(.heavy)).foregroundStyle(theme.ink)
        }
        .paperCard(padding: 14)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("내 이름 \(accountName)")
        .accessibilityIdentifier("online.account")
    }

    private var createCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("방 만들기").font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
            Text("코드를 상대에게 알려주면 상대가 들어오는 순간 게임이 시작된다.").font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
            HStack {
                Text("판돈").font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                Spacer(minLength: 8)
                if let available { Text("잔액 \(Won.text(available))").font(.caption.weight(.heavy)).foregroundStyle(theme.brass) }
            }
            StakePicker(available: available, selection: $stake)
            Text("이긴 사람이 진 사람의 판돈을 가져간다. 비기면 그대로 돌려받는다.").font(.caption2.weight(.medium)).foregroundStyle(theme.inkSecondary)
            Button {
                Task { await createRoom() }
            } label: {
                Label(available == nil ? "지갑을 불러오는 중" : "\(Won.text(stake))으로 방 만들기", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity).brassButton(prominent: true)
            }
            .buttonStyle(.plain)
            .disabled(busy || available.map { stake > $0 } ?? true)
            .accessibilityIdentifier("online.create")
        }
        .paperCard(ConcentricCards.button(inset: 14))
    }

    private var joinCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("코드로 들어가기").font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
            HStack(spacing: 10) {
                TextField("6자리 코드", text: $codeInput)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.plain)
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(theme.ink)
                    .onChange(of: codeInput) { _, value in codeInput = String(value.filter(\.isNumber).prefix(6)) }
                    .accessibilityIdentifier("online.code")
                Button {
                    Task { await peekRoom() }
                } label: {
                    Text("들어가기").brassButton(prominent: false, compact: true)
                }
                .buttonStyle(.plain)
                .disabled(busy || !MatchRow.isValidCode(codeInput))
                .accessibilityIdentifier("online.join")
            }
        }
        // 들어가기 단추가 오른쪽 아래 모서리를 차지한다.
        .paperCard(ConcentricCards.button(inset: 14))
    }

    private func waitingCard(_ room: MatchRow) -> some View {
        VStack(spacing: 10) {
            Text("상대를 기다리는 중").font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
            Text(room.code)
                .font(.system(size: roomCodeSize, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier("online.roomCode")
                .accessibilityLabel("방 코드 \(room.code.map(String.init).joined(separator: " "))")
            Text("이 코드를 상대에게 알려준다. 상대가 들어오면 바로 시작된다.").font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
            ProgressView().tint(theme.brass)
            Button("방 닫기") {
                Task { await cancelRoom(room) }
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.brass)
            .accessibilityIdentifier("online.cancelWait")
        }
        .frame(maxWidth: .infinity)
        .paperCard(padding: 16)
    }

    private var matchesCard: some View {
        // 대기 방은 위 카드가 보여주므로 목록에는 진행 중인 판만 둔다
        let playing: [MatchRow] = cards.compactMap { card in
            if case .match(let row, _) = card { return row }
            return nil
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("진행 중인 매치").font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
            if playing.isEmpty {
                Text("없음").font(.body.weight(.medium)).foregroundStyle(theme.inkSecondary)
            }
            ForEach(playing, id: \.id) { row in
                HStack(spacing: 8) {
                    Button {
                        open(row)
                    } label: {
                        HStack {
                            Text(GameID(rawValue: row.game)?.title ?? row.game)
                                .font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                            Text(opponentName(of: row)).font(.body.weight(.medium)).foregroundStyle(theme.ink)
                            Spacer()
                            Text(row.isAbandoned ? "상대가 떠남" : isMyTurn(row) ? "내 차례" : "상대 차례")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(!row.isAbandoned && isMyTurn(row) ? theme.brassInk : theme.inkSecondary)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(!row.isAbandoned && isMyTurn(row) ? theme.brass : theme.raised))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if cards.contains(.match(row, canDelete: true)) {
                        Button { Task { await delete(row) } } label: {
                            Image(systemName: "trash.fill").foregroundStyle(theme.inkSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("이 매치 삭제")
                        .accessibilityIdentifier("online.delete.\(row.id)")
                    }
                }
            }
        }
        .paperCard(padding: 14)
    }

    private func resumeCard(_ row: MatchRow) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("진행 중인 경기").font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
            Text("\(GameID(rawValue: row.game)?.title ?? row.game) · \(opponentName(of: row))")
                .font(.body.weight(.semibold)).foregroundStyle(theme.ink)
            Button { open(row) } label: {
                Text("돌아가기").frame(maxWidth: .infinity).brassButton(prominent: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(GameID(rawValue: row.game)?.title ?? row.game), \(opponentName(of: row)), 돌아가기")
            .accessibilityIdentifier("online.resume")
        }.paperCard(ConcentricCards.button(inset: 14))
    }

    private func delete(_ row: MatchRow) async {
        if fixture != nil { fixture?.rows.removeAll { $0.id == row.id }; return }
        do { try await service.deleteMatch(id: row.id) }
        catch { message = error.localizedDescription }
    }

    private func entryOverlay(_ text: String) -> some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().tint(theme.brass).scaleEffect(1.3)
                Text(text)
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
            }
            .paperCard(padding: 24)
            .padding(40)
        }
        .accessibilityIdentifier("online.entry")
        .accessibilityLabel(text)
    }

    // MARK: - 동작

    private func createRoom() async {
        guard fixture == nil else { return }
        busy = true
        defer { busy = false }
        message = nil
        do {
            let room = try await service.createRoom(name: accountName, game: game.rawValue,
                                                    player: service.linkedPlayer, stake: stake)
            waitingRoom = room
            waitForGuest(room)
        } catch {
            message = "방을 만들지 못했다: \(error.localizedDescription)"
        }
    }

    /// 앱을 나갔다 와도 내 대기 방이 있으면 다시 코드를 보여주고 기다린다.
    private func resumeWaitingRoomIfAny() {
        guard activeMatch == nil, waitingRoom == nil, let uid = uid,
              let room = rows.first(where: { $0.isWaiting && $0.hostUid == uid && $0.game == game.rawValue })
        else { return }
        waitingRoom = room
        waitForGuest(room)
    }

    /// 게스트가 들어오면 행이 UPDATE된다. Realtime으로 받되, 연결이 늦거나 끊겼을 때를 대비해 2초마다 한 번씩 직접 읽는다.
    private func waitForGuest(_ room: MatchRow) {
        waitTask?.cancel()
        guard fixture == nil else { return }
        let client = service.client
        waitTask = Task {
            let idText = room.id.uuidString.lowercased()
            let channel = client.channel("wait-\(idText)")
            let updates = channel.postgresChange(UpdateAction.self, schema: "public", table: "matches",
                                                 filter: "id=eq.\(idText)")
            let subscribed = (try? await channel.subscribeWithError()) != nil
            defer { Task { await channel.unsubscribe() } }

            await withTaskGroup(of: MatchRow?.self) { group in
                if subscribed {
                    group.addTask {
                        for await update in updates {
                            if Task.isCancelled { return nil }
                            if let updated = try? update.decodeRecord(as: MatchRow.self, decoder: JSONDecoder()),
                               updated.guestUid != nil { return updated }
                        }
                        return nil
                    }
                }
                group.addTask {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(2))
                        if let fresh = try? await service.fetchMatch(id: room.id), fresh.guestUid != nil { return fresh }
                    }
                    return nil
                }
                for await result in group {
                    if let joined = result, !Task.isCancelled, activeMatch == nil {
                        group.cancelAll()
                        await enterGame(joined, announcing: "\(joined.guestName ?? "상대") 입장 — 게임을 시작한다")
                        return
                    }
                }
            }
        }
    }

    private func cancelRoom(_ room: MatchRow) async {
        if fixture != nil { fixture?.rows.removeAll { $0.id == room.id }; waitingRoom = nil; return }
        waitTask?.cancel()
        do {
            try await service.deleteMatch(id: room.id)
            waitingRoom = nil
        } catch { message = error.localizedDescription }
        await service.reloadMatches()
    }

    /// 들어가기 전에 방장·게임·판돈을 확인 카드로 보인다. 다른 게임의 방이면 카드 없이 알린다.
    private func peekRoom() async {
        busy = true
        defer { busy = false }
        message = nil
        do {
            let peek = try await container.wallet.peekRoom(code: codeInput)
            if peek.game != game.rawValue { message = SupabaseService.ServiceError.gameMismatch.localizedDescription; return }
            peeked = peek
        } catch {
            message = "들어가지 못했다: 코드를 확인하거나 방이 이미 찼는지 본다"
        }
    }

    private func joinRoom() async {
        guard fixture == nil else { return }
        busy = true
        defer { busy = false }
        message = nil
        entryStatus = "입장 중…"
        do {
            let row = try await service.joinRoom(code: codeInput, name: accountName, game: game.rawValue,
                                                player: service.linkedPlayer, stake: peeked?.stake)
            peeked = nil
            await enterGame(row, announcing: "\(row.hostName)의 방에 들어왔다 — 게임을 시작한다")
        } catch {
            entryStatus = nil
            message = (error as? SupabaseService.ServiceError)?.localizedDescription
                ?? "들어가지 못했다: 코드를 확인하거나 방이 이미 찼는지 본다"
        }
    }

    /// 입장 팝업을 잠깐 보여준 뒤 게임을 연다. 화면이 갑자기 바뀌지 않게 한 박자 둔다.
    private func enterGame(_ row: MatchRow, announcing text: String) async {
        entryStatus = text
        try? await Task.sleep(for: .milliseconds(1100))
        guard !Task.isCancelled, activeMatch == nil || activeMatch?.id == row.id else { entryStatus = nil; return }
        waitingRoom = nil
        entryStatus = nil
        if !container.openSupabaseMatch(row) {
            message = container.onlineError
        }
    }

    private func open(_ row: MatchRow) {
        if let fixture { container.openFakeOnlineClock(row: row, localUid: fixture.uid); return }
        if row.isWaiting {
            waitingRoom = row
            waitForGuest(row)
            return
        }
        if !container.openSupabaseMatch(row) {
            message = container.onlineError
        }
    }

    private func opponentName(of row: MatchRow) -> String {
        guard let uid = uid else { return "상대" }
        if row.hostUid == uid { return row.guestName ?? "상대 기다리는 중" }
        return row.hostName
    }

    private func isMyTurn(_ row: MatchRow) -> Bool {
        guard let uid = uid, row.guestUid != nil else { return false }
        let mySeat = row.hostUid == uid ? 0 : 1
        // 방금 게스트가 들어온 행은 호스트가 아직 한 번도 publish하지 않아 turn_seat이 비어 있다.
        // 그 순간의 차례는 항상 좌석 0(호스트)이다.
        let seat = row.turnSeat ?? 0
        return seat == mySeat
    }
}
