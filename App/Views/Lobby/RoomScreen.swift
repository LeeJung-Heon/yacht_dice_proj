import SwiftUI
import YachtBot
import GameCore

/// 대기실. 맨 위 한 줄에 제목과 조건 상자(색으로 구분), 가운데에 가로를 꽉 채운 좌석, 맨 아래에 나가기·판돈·준비(방장은 시작)가 있다.
struct RoomScreen: View {
    let container: AppContainer
    let game: GameID
    private let theme = Theme.felt
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingStake = false
    @State private var showingInvite = false
    @State private var showingTournamentRules = false
    @State private var tournamentToStart: RoomState?
    @State private var message: String?
    @State private var busy = false

    private var rooms: RoomStore { container.rooms }
    private var room: RoomState? { rooms.room }
    private var me: UUID? { container.myUid }
    private var iAmHost: Bool { room?.hostUid == me && me != nil }
    private var mySeat: RoomSeat? { room?.seat(of: me) }
    private var showingPopup: Bool { showingStake || showingInvite || tournamentToStart != nil }

    private func isTournament(_ room: RoomState) -> Bool {
        RoomCapacity.isTournament(game: game, capacity: room.capacity)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground().accessibilityHidden(true)
                if let room {
                    VStack(spacing: 0) {
                        header(room).padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 12)
                        ScrollView {
                            VStack(alignment: .leading, spacing: room.capacity > 2 ? 8 : 12) {
                                if isTournament(room) { tournamentGuide }
                                ForEach(0..<room.capacity, id: \.self) { index in
                                    let seat = room.seats.first { $0.seat == index }
                                    SeatCard(seat: seat, index: index, isHost: seat?.uid == room.hostUid && seat?.uid != nil, iAmHost: iAmHost,
                                             isMe: seat?.uid == me && me != nil, compact: room.capacity > 2, game: game,
                                             onInvite: { showingInvite = true },
                                             onAddBot: { level in act { try await rooms.addBot(level: level.rawValue) } },
                                             onRemoveBot: { act { try await rooms.removeBot(seat: index) } })
                                }
                            }
                            .padding(.horizontal, 16).padding(.bottom, 12)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        if let message {
                            Text(message).font(.footnote.weight(.semibold)).foregroundStyle(theme.error)
                                .padding(.horizontal, 16).accessibilityIdentifier("room.message")
                        }
                        // 상단 조건과 아래 세 단추는 고정하고, AX5에서도 좌석 목록만 스크롤한다.
                        bottomBar(room).padding(.horizontal, 16).padding(.vertical, 8)
                    }
                    .accessibilityHidden(showingPopup)
                } else {
                    ScrollView { RoomLoadingPlaceholder(kind: .seats).padding(16) }
                }
                if showingStake, let room {
                    DimmedPopup(onDismiss: { showingStake = false }) { stakePopup(room) }
                }
                if showingInvite {
                    DimmedPopup(onDismiss: { showingInvite = false }) {
                        InviteSearchSheet(rooms: rooms, game: game, onClose: { showingInvite = false })
                    }
                }
                if let terms = tournamentToStart {
                    DimmedPopup(onDismiss: { tournamentToStart = nil }) { tournamentConfirmation(terms) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if let balance = container.wallet.status?.balance { BalanceChip(balance: balance) }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            // 팝업 동안 잔액 툴바를 숨긴다.
            .toolbar(showingPopup ? .hidden : .visible, for: .navigationBar)
            .navigationDestination(for: WalletRoute.self) { _ in WalletScreen(wallet: container.wallet) }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .onAppear { rooms.startPolling() }
        .task { await container.wallet.refresh() }
        .task(id: room?.snakesMap) {
            if game == .snakes, let name = room?.snakesMap, let map = Snakes.MapID(rawValue: name) {
                try? await SnakesAssets.preload(["tokens", map.rawValue])
            }
        }
        .onDisappear { rooms.stopPolling() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { rooms.startPolling() } else { rooms.stopPolling() } }
        // 방이 닫혔거나 내가 빠졌으면 로비로, 판이 열리면 그 판으로 간다.
        .onChange(of: room) { old, value in
            if value == nil || value?.seat(of: me) == nil { container.showLobby(game); return }
            if old == nil, scenePhase == .active { rooms.startPolling() }
            if let terms = tournamentToStart, value != terms {
                tournamentToStart = nil
                message = "대기실이 바뀌었다. 조건을 확인하고 다시 시작하자."
            }
            // 손님은 방장이 시작해 판이 생기는 순간 그 판을 연다.
            if old?.isPlaying == false, value?.isPlaying == true, value?.currentMatch != nil || value?.currentTournament != nil, !iAmHost {
                Task { await container.followRoomMatch() }
            }
        }
    }

    private var tournamentGuide: some View {
        let metrics = ConcentricCard(innerRadius: 12, inset: 12)
        return VStack(alignment: .leading, spacing: 10) {
            Text("4명이 모이면 대진을 무작위로 정해 준결승 둘을 동시에 둔다.")
                .font(.footnote.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("room.tournament.guide")
            Button { showingTournamentRules.toggle() } label: {
                HStack(spacing: 8) {
                    Text(showingTournamentRules ? "규칙 접기" : "규칙 보기")
                    Spacer(minLength: 0)
                    Image(systemName: showingTournamentRules ? "chevron.up" : "chevron.down").accessibilityHidden(true)
                }
                .font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                .padding(.horizontal, 10).frame(minHeight: 44)
                .background(LobbyPalette.field, in: RoundedRectangle(cornerRadius: metrics.innerRadius))
            }
            .buttonStyle(.plain).accessibilityIdentifier("room.tournament.rules")
            .accessibilityValue(showingTournamentRules ? "펼침" : "접힘")
            .accessibilityHint("판돈과 관전, 기권 규칙을 보거나 접는다")
            if showingTournamentRules {
                tournamentRule("사람이 건 판돈은 우승자가 모두 가져간다.", id: "prize")
                tournamentRule("컴퓨터는 판돈을 내지 않는다.", id: "bots")
                tournamentRule("컴퓨터가 우승하면 사람 가운데 가장 높이 오른 사람이 받는다.", id: "botWinner")
                tournamentRule("준결승에서 지면 결승을 관전할 수 있다.", id: "watch")
                tournamentRule("판에서 나가면 기권이다.", id: "leave")
            }
        }
        .padding(metrics.inset).frame(maxWidth: .infinity, alignment: .leading)
        .background(LobbyPalette.card, in: RoundedRectangle(cornerRadius: metrics.outerRadius))
    }

    private func tournamentRule(_ text: String, id: String) -> some View {
        Text(text).font(.footnote.weight(.medium)).foregroundStyle(theme.inkSecondary)
            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("room.tournament.rule.\(id)")
    }

    private func tournamentConfirmation(_ terms: RoomState) -> some View {
        let humans = terms.seats.filter { !$0.isBot }.count
        let pot = terms.stake * humans
        return VStack(alignment: .leading, spacing: 12) {
            Text("토너먼트를 시작할까?").font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("room.tournament.confirm.title")
            Text("판돈 🪙 \(Won.text(terms.stake))씩, 우승자가 🪙 \(Won.text(pot))을 가져간다")
                .font(.body.weight(.heavy)).foregroundStyle(theme.brass).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("판돈 \(Won.text(terms.stake))씩, 우승자가 \(Won.text(pot))을 가져간다")
                .accessibilityIdentifier("room.tournament.confirm.prize")
            Text("사람 \(humans)명 · 컴퓨터 \(terms.seats.count - humans)명")
                .font(.footnote.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("room.tournament.confirm.seats")
            Text("컴퓨터는 판돈을 내지 않는다. 컴퓨터가 우승하면 사람 가운데 가장 높이 오른 사람이 받는다.")
                .font(.footnote.weight(.medium)).foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            (dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))) {
                Button { tournamentToStart = nil } label: {
                    Text("취소").frame(maxWidth: .infinity).brassButton(prominent: false)
                }
                .buttonStyle(.plain).accessibilityIdentifier("room.tournament.confirm.cancel")
                Button {
                    tournamentToStart = nil
                    guard room == terms, iAmHost, terms.canStart, !terms.isPlaying else {
                        message = "대기실이 바뀌었다. 조건을 확인하고 다시 시작하자."
                        return
                    }
                    act { try await container.startRoom() }
                } label: {
                    Text("시작한다").frame(maxWidth: .infinity).brassButton(prominent: true)
                }
                .buttonStyle(.plain).disabled(busy).accessibilityIdentifier("room.tournament.confirm.start")
                .accessibilityHint("확인한 판돈으로 토너먼트를 시작한다")
            }
        }
    }

    private func header(_ room: RoomState) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        return VStack(alignment: .leading, spacing: 8) {
            layout {
                Text(room.title).font(.headline.weight(.heavy)).foregroundStyle(theme.brassInk).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.brass, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("room.title")
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    if room.locked {
                        chip("🔒", LobbyPalette.lockedFill).accessibilityLabel("비밀번호 방").accessibilityIdentifier("room.lock")
                    }
                    chip("\(room.seats.count)/\(room.capacity)", LobbyPalette.count)
                        .accessibilityLabel("\(room.seats.count)/\(room.capacity)명").accessibilityIdentifier("room.count")
                    chip(Image(systemName: game.filledIcon), LobbyPalette.game).accessibilityLabel(game.title).accessibilityIdentifier("room.game")
                    if RoomCapacity.isTournament(game: game, capacity: room.capacity) {
                        chip("🏆", LobbyPalette.tournament).accessibilityLabel("토너먼트").accessibilityIdentifier("room.tournament")
                    }
                }
            }
            if game == .archery {
                Text(room.archeryVenue.flatMap(ArcheryVenue.init(rawValue:))?.title ?? "무작위")
                    .font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("room.archeryVenue")
            }
            if game == .snakes {
                Text(SnakesRoomMap.title(room.snakesMap)).font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(LobbyPalette.field, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("room.snakesMap")
            }
        }
    }

    private func chip(_ text: String, _ color: Color) -> some View {
        Text(text).font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(theme.ink)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 8).background(color, in: RoundedRectangle(cornerRadius: 10))
    }

    private func chip(_ image: Image, _ color: Color) -> some View {
        image.font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
            .fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 8).background(color, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private func bottomBar(_ room: RoomState) -> some View {
        // 섯다와 맞고의 큰 글자에서는 두 금액에 한 줄 전체를 주고 행동 단추를 아래에 둔다.
        let large = dynamicTypeSize.isAccessibilitySize
        let tournament = isTournament(room)
        if game == .seotda || (game == .matgo && large) {
            VStack(spacing: 8) {
                stakeButton(room)
                HStack(spacing: 8) {
                    leaveButton.frame(maxWidth: .infinity)
                    primaryButton(room)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    leaveButton
                    stakeButton(room)
                    if !large && !tournament { primaryButton(room) }
                }
                if tournament {
                    HStack(spacing: 12) {
                        if !room.isPlaying, room.seats.count < room.capacity {
                            Text("\(room.capacity - room.seats.count)자리 남았다")
                                .font(.caption.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("room.tournament.remaining")
                        }
                        primaryButton(room).frame(maxWidth: .infinity)
                    }
                } else if large { primaryButton(room).frame(maxWidth: .infinity) }
            }
        }
    }

    private var leaveButton: some View {
        Button { act { await rooms.leave(); container.showLobby(game) } } label: {
            Text("나가기").brassButton(prominent: false, compact: true)
        }
        .buttonStyle(.plain).accessibilityIdentifier("room.leave")
        .accessibilityHint("대기실에서 나가 로비로 돌아간다")
    }

    private func stakeButton(_ room: RoomState) -> some View {
        Button { showingStake = true } label: {
            if game == .seotda {
                SeotdaStakeLabel(stake: room.stake).font(.caption.weight(.heavy)).foregroundStyle(theme.brass)
                    .padding(8).frame(maxWidth: .infinity, minHeight: 44)
                    .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 12))
            } else if game == .matgo {
                MatgoStakeLabel(stake: room.stake).font(.caption.weight(.heavy)).foregroundStyle(theme.brass)
                    .padding(8).frame(maxWidth: .infinity, minHeight: 44)
                    .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 12))
            } else {
                Text("🪙 \(Won.text(room.stake))").font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(theme.brass)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.brass, lineWidth: 1.5))
            }
        }
        .buttonStyle(.plain).disabled(!iAmHost || room.isPlaying)
        .accessibilityLabel(game == .seotda ? SeotdaStakeLabel.reading(room.stake) : game == .matgo ? MatgoStakeLabel.reading(room.stake) : "판돈 \(Won.text(room.stake))")
        .accessibilityHint(iAmHost ? (game == .matgo ? "누르면 점당 금액을 바꾼다" : "누르면 판돈을 바꾼다") : "")
        .accessibilityIdentifier("room.stake")
    }

    @ViewBuilder private func primaryButton(_ room: RoomState) -> some View {
        if room.isPlaying, room.currentMatch != nil || room.currentTournament != nil, mySeat != nil {
            // 사람끼리 판이나 토너먼트를 도중에 나와 대기실에 왔으면 그리로 다시 들어간다.
            Button { Task { await container.followRoomMatch() } } label: {
                Text(isTournament(room) ? "토너먼트로 돌아가기" : "판으로")
                    .lineLimit(isTournament(room) ? 2 : 1).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize || isTournament(room) ? .infinity : nil)
                    .brassButton(prominent: true, compact: true)
            }
            .buttonStyle(.plain).accessibilityIdentifier("room.rejoin")
        } else if iAmHost {
            Button {
                if isTournament(room) { tournamentToStart = room }
                else { act { try await container.startRoom() } }
            } label: {
                Text("시작").frame(maxWidth: dynamicTypeSize.isAccessibilitySize || isTournament(room) ? .infinity : nil).brassButton(prominent: true, compact: true)
            }
            .buttonStyle(.plain).disabled(busy || !room.canStart || room.isPlaying).accessibilityIdentifier("room.start")
            .accessibilityHint(room.canStart ? (isTournament(room) ? "판돈을 확인하고 토너먼트를 시작한다" : "모인 사람과 판을 시작한다") : "사람이 모이고 모두 준비하면 시작할 수 있다")
        } else {
            let ready = mySeat?.ready ?? false
            Button { act { try await rooms.setReady(!ready) } } label: {
                Text(ready ? "준비 완료" : "준비").frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil)
                    .brassButton(prominent: !ready, compact: true)
            }
            .buttonStyle(.plain).disabled(busy || room.isPlaying).accessibilityIdentifier("room.ready")
            .accessibilityAddTraits(ready ? [.isSelected] : [])
            .accessibilityHint(ready ? "누르면 준비를 푼다" : "누르면 준비를 마친다")
        }
    }

    private func stakePopup(_ room: RoomState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(game == .matgo ? "점당" : "판돈").font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            if game != .matgo && game != .seotda {
                Text("판돈을 바꾸면 모두 다시 준비해야 한다.").font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
            }
            StakePicker(available: container.wallet.status?.balance, selection: Binding(get: { room.stake }, set: { stake in
                showingStake = false
                act { try await rooms.setStake(stake) }
            }), idPrefix: "room.stake.chip", game: game)
        }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await work(); message = nil } catch { message = error.localizedDescription }
            busy = false
        }
    }
}
