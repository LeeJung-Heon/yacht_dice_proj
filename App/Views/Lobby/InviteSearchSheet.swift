import SwiftUI

/// 빈자리의 "초대"가 여는 팝업. 닉네임을 입력하면 앞글자가 같은 계정이 닉네임#번호·사진·그 게임 승률로 뜨고, 보내면 그 줄이 "보냄"이 된다.
struct InviteSearchSheet: View {
    let rooms: RoomStore
    let game: GameID
    let onClose: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isNarrowScreen) private var narrowScreen
    private var compact: Bool { narrowScreen && dynamicTypeSize.isAccessibilitySize }
    @State private var query = ""
    @State private var hits: [AccountHit] = []
    @State private var searched = false
    @State private var sent: Set<UUID> = []
    @State private var message: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("초대하기").font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("invite.search.heading")
                Spacer(minLength: 8)
                Button(action: onClose) {
                    Image(systemName: "xmark").font(compact ? .system(size: 20, weight: .heavy) : .subheadline.weight(.heavy)).foregroundStyle(theme.inkSecondary)
                        .frame(width: compact ? 44 : 32, height: compact ? 44 : 32).background(LobbyPalette.field, in: Circle())
                }
                .buttonStyle(.plain).accessibilityLabel("닫기").accessibilityIdentifier("invite.close")
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.inkSecondary).accessibilityHidden(true)
                TextField("닉네임", text: $query)
                    .font(.body.weight(.semibold)).foregroundStyle(theme.ink)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                    .focused($focused)
                    .accessibilityIdentifier("invite.search")
                    .accessibilityLabel("닉네임 검색").accessibilityHint("닉네임의 앞글자를 입력하면 찾는다")
            }
            .padding(10)
            .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 12))
            ForEach(hits) { hit in row(hit) }
            if searched, hits.isEmpty, !query.isEmpty {
                RoomEmptyMessage(title: "찾는 닉네임이 없다", symbol: "magnifyingglass", artworkLabel: "빈 검색 결과", identifier: "invite.search.empty")
            }
            if let message {
                Text(message).font(.footnote.weight(.semibold)).foregroundStyle(theme.error).accessibilityIdentifier("invite.message")
            }
        }
        .onAppear { focused = true }
        .onSubmit { focused = false }
        // 입력이 잠시 멈추면 찾는다. 지운 글자는 목록도 비운다.
        .task(id: query) {
            let text = query.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { hits = []; searched = false; return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let result = await rooms.search(text, game: game)
            guard !Task.isCancelled else { return }
            hits = result
            searched = true
        }
    }

    private func row(_ hit: AccountHit) -> some View {
        let done = sent.contains(hit.uid)
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            HStack(spacing: 10) {
                AvatarView(style: hit.avatarStyle, photo: nil, size: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.displayName).font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                    Text(winRateText(wins: hit.wins, games: hit.games)).font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(hit.displayName), \(winRateText(wins: hit.wins, games: hit.games))")
            .accessibilityIdentifier("invite.hit.\(hit.uid.uuidString)")
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 6) }
            Button {
                Task {
                    do { try await rooms.invite(hit.uid); sent.insert(hit.uid); message = nil } catch { message = error.localizedDescription }
                }
            } label: {
                Text(done ? "보냄" : "초대").brassButton(prominent: !done, compact: true)
            }
            .buttonStyle(.plain).disabled(done)
            .accessibilityLabel("\(hit.displayName)에게 " + (done ? "초대 보냄" : "초대"))
            .accessibilityHint(done ? "" : "지금 대기실로 초대를 보낸다")
            .accessibilityIdentifier("invite.hit.\(hit.uid.uuidString).send")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LobbyPalette.card, in: RoundedRectangle(cornerRadius: compact ? ConcentricCards.button(inset: 10).outerRadius : 12))
    }
}
