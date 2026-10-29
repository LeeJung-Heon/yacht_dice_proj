import SwiftUI
import YachtBot

/// 대기실. 맨 위 한 줄에 제목과 조건 상자(색으로 구분), 가운데에 가로를 꽉 채운 좌석, 맨 아래에 나가기·판돈·준비(방장은 시작)가 있다.
struct RoomScreen: View {
    let container: AppContainer
    let game: GameID
    private let theme = Theme.felt
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingStake = false
    @State private var showingInvite = false
    @State private var message: String?
    @State private var busy = false

    private var rooms: RoomStore { container.rooms }
    private var room: RoomState? { rooms.room }
    private var me: UUID? { container.myUid }
    private var iAmHost: Bool { room?.hostUid == me && me != nil }
    private var mySeat: RoomSeat? { room?.seat(of: me) }

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground().accessibilityHidden(true)
                if let room {
                    VStack(spacing: 0) {
                        header(room).padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 12)
                        ScrollView {
                            VStack(alignment: .leading, spacing: room.capacity > 2 ? 8 : 12) {
                                ForEach(0..<room.capacity, id: \.self) { index in
                                    let seat = room.seats.first { $0.seat == index }
                                    SeatCard(seat: seat, index: index, isHost: seat?.uid == room.hostUid && seat?.uid != nil, iAmHost: iAmHost,
                                             isMe: seat?.uid == me && me != nil, compact: room.capacity > 2,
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
                    .accessibilityHidden(showingStake || showingInvite)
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
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if let balance = container.wallet.status?.balance { BalanceChip(balance: balance) }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            // 판돈·초대 팝업 동안 잔액 툴바를 숨긴다.
            .toolbar(showingStake || showingInvite ? .hidden : .visible, for: .navigationBar)
            .navigationDestination(for: WalletRoute.self) { _ in WalletScreen(wallet: container.wallet) }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .onAppear { rooms.startPolling() }
        .task { await container.wallet.refresh() }
        .onDisappear { rooms.stopPolling() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { rooms.startPolling() } else { rooms.stopPolling() } }
        // 방이 닫혔거나 내가 빠졌으면 로비로, 판이 열리면 그 판으로 간다.
        .onChange(of: room) { old, value in
            if value == nil || value?.seat(of: me) == nil { container.showLobby(game); return }
            if old == nil, scenePhase == .active { rooms.startPolling() }
            // 손님은 방장이 시작해 판이 생기는 순간 그 판을 연다.
            if old?.isPlaying == false, value?.isPlaying == true, value?.currentMatch != nil || value?.currentTournament != nil, !iAmHost {
                Task { await container.followRoomMatch() }
            }
        }
    }

    private func header(_ room: RoomState) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        return layout {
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

    private func bottomBar(_ room: RoomState) -> some View {
        // 큰 글자에서는 나가기·판돈을 한 줄에, 시작(준비)을 그 아래 한 줄에 둔다.
        let large = dynamicTypeSize.isAccessibilitySize
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                leaveButton
                stakeButton(room)
                if !large { primaryButton(room) }
            }
            if large { primaryButton(room).frame(maxWidth: .infinity) }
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
            Text("🪙 \(Won.text(room.stake))").font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(theme.brass)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.brass, lineWidth: 1.5))
        }
        .buttonStyle(.plain).disabled(!iAmHost || room.isPlaying)
        .accessibilityLabel("판돈 \(Won.text(room.stake))").accessibilityHint(iAmHost ? "누르면 판돈을 바꾼다" : "")
        .accessibilityIdentifier("room.stake")
    }

    @ViewBuilder private func primaryButton(_ room: RoomState) -> some View {
        if room.isPlaying, room.currentMatch != nil || room.currentTournament != nil, mySeat != nil {
            // 사람끼리 판이나 토너먼트를 도중에 나와 대기실에 왔으면 그리로 다시 들어간다.
            Button { Task { await container.followRoomMatch() } } label: {
                Text("판으로").frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil).brassButton(prominent: true, compact: true)
            }
            .buttonStyle(.plain).accessibilityIdentifier("room.rejoin")
        } else if iAmHost {
            Button { act { try await container.startRoom() } } label: {
                Text("시작").frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil).brassButton(prominent: true, compact: true)
            }
            .buttonStyle(.plain).disabled(busy || !room.canStart || room.isPlaying).accessibilityIdentifier("room.start")
            .accessibilityHint(room.canStart ? "모인 사람과 판을 시작한다" : "사람이 모이고 모두 준비하면 시작할 수 있다")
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
            Text("판돈").font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("판돈을 바꾸면 모두 다시 준비해야 한다.").font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
            StakePicker(available: container.wallet.status?.balance, selection: Binding(get: { room.stake }, set: { stake in
                showingStake = false
                act { try await rooms.setStake(stake) }
            }), idPrefix: "room.stake.chip")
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
