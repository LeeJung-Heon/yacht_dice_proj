import SwiftUI
import YachtBot

/// 대기실 좌석 상자. 가로를 꽉 채우고 닉네임·승률·준비 상태를 보인다. 빈자리에는 초대·컴퓨터 단추가 있다.
struct SeatCard: View {
    let seat: RoomSeat?
    let index: Int
    let isHost: Bool
    let iAmHost: Bool
    let isMe: Bool
    var compact = false
    var game: GameID? = nil
    var onInvite: () -> Void = {}
    var onAddBot: (BotDifficulty) -> Void = { _ in }
    var onRemoveBot: () -> Void = {}
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingSafety = false

    private var cardMetrics: ConcentricCard { ConcentricCard(innerRadius: compact ? 16 : 18, inset: compact ? 10 : 12) }
    private var avatarSize: CGFloat { compact ? 32 : 36 }

    var body: some View {
        Group {
            if let seat { filled(seat) } else { empty }
        }
        .accessibilityElement(children: .contain)
    }

    private func filled(_ seat: RoomSeat) -> some View {
        // 큰 글자에서는 이름·승률·상태를 줄마다 두어 닉네임이 잘리지 않게 한다.
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: compact ? 6 : 10))
        return layout {
            HStack {
                if seat.isBot {
                    Image(systemName: "cpu").font(.system(size: avatarSize * 0.55, weight: .bold)).foregroundStyle(theme.brassInk)
                        .frame(width: avatarSize, height: avatarSize).background(theme.brass, in: Circle()).accessibilityHidden(true)
                } else {
                    AvatarView(style: seat.avatarStyle ?? 0, photo: nil, size: avatarSize).accessibilityHidden(true)
                }
                if dynamicTypeSize.isAccessibilitySize, safetyTarget(seat) != nil {
                    Spacer()
                    moreButton(seat)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(seat.displayName(for: game) + (isHost ? " 👑" : "")).font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.8)
                Text(seat.isBot ? "늘 준비 완료" : seat.winRateText).font(.caption.weight(.semibold)).foregroundStyle(theme.inkSecondary)
            }
            .accessibilityHidden(true)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 6) }
            Text(status(seat)).font(.caption.weight(.heavy))
                .foregroundStyle(seat.ready || isHost ? Color(red: 0.81, green: 0.96, blue: 0.87) : theme.inkSecondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(seat.ready || isHost ? LobbyPalette.count : LobbyPalette.well, in: Capsule())
                .fixedSize().accessibilityHidden(true)
            if seat.isBot && iAmHost {
                Button(action: onRemoveBot) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary).frame(width: 44, height: 44)
                }
                    .buttonStyle(.plain).accessibilityLabel("컴퓨터 빼기").accessibilityIdentifier("room.seat.\(index).removeBot")
                    .accessibilityHint("\(index + 1)번 자리의 컴퓨터를 뺀다")
            }
            if !dynamicTypeSize.isAccessibilitySize, safetyTarget(seat) != nil { moreButton(seat) }
        }
        .padding(cardMetrics.inset)
        .frame(maxWidth: .infinity, minHeight: compact ? 56 : 60, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: cardMetrics.outerRadius)
                .fill(isMe ? LobbyPalette.fieldDeep.opacity(0.55) : LobbyPalette.card)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(["\(index + 1)번 자리", seat.displayName(for: game), isMe ? "내 자리" : nil, seat.isBot ? nil : seat.winRateText, status(seat)]
                    .compactMap { $0 }.joined(separator: ", "))
                .accessibilityIdentifier("room.seat.\(index)")
                .accessibilitySortPriority(1)
        }
        .safetyMenu(uid: safetyTarget(seat), isPresented: $showingSafety)
    }

    private func safetyTarget(_ seat: RoomSeat) -> UUID? { isMe || seat.isBot ? nil : seat.uid }

    private func moreButton(_ seat: RoomSeat) -> some View {
        Button { showingSafety = true } label: {
            Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.ink)
                .frame(width: 44, height: 44)
                .background(LobbyPalette.field, in: RoundedRectangle(cornerRadius: cardMetrics.innerRadius))
        }
        .buttonStyle(.plain).accessibilityLabel("\(seat.displayName) 신고·차단")
        .accessibilityHint("신고할 내용이나 차단을 고른다")
        .accessibilityIdentifier("room.seat.\(index).more")
    }

    private func status(_ seat: RoomSeat) -> String {
        if isHost { return "방장" }
        if !seat.present { return "연결 끊김" }
        return seat.ready ? "준비 완료" : "준비 중"
    }

    private var empty: some View {
        (dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
            Text("빈자리").font(.subheadline.weight(.heavy)).foregroundStyle(theme.inkSecondary)
                .accessibilityHidden(true)
            if !dynamicTypeSize.isAccessibilitySize { Spacer() }
            HStack(spacing: 8) {
                Button(action: onInvite) { Text("초대").font(.caption.weight(.heavy)).foregroundStyle(theme.ink)
                    .padding(.horizontal, 10).frame(minHeight: 44)
                    .background(LobbyPalette.field, in: RoundedRectangle(cornerRadius: cardMetrics.innerRadius)) }
                    .buttonStyle(.plain).accessibilityIdentifier("room.seat.\(index).invite")
                    .accessibilityLabel("\(index + 1)번 자리 초대").accessibilityHint("닉네임을 찾아 이 방으로 초대한다")
                // 사과 게임 방에는 컴퓨터 좌석이 없다(서버가 실시간으로 지울 수 없다).
                if iAmHost && game != .apple {
                    if game == .snakes {
                        Button { onAddBot(.normal) } label: { botLabel }
                            .buttonStyle(.plain).accessibilityIdentifier("room.seat.\(index).bot")
                            .accessibilityLabel("\(index + 1)번 자리에 컴퓨터 추가")
                    } else {
                        Menu {
                            ForEach(BotDifficulty.allCases, id: \.self) { level in
                                Button(level.displayName) { onAddBot(level) }.accessibilityIdentifier("room.bot.\(level.rawValue)")
                            }
                        } label: { botLabel }
                        .accessibilityIdentifier("room.seat.\(index).bot")
                        .accessibilityLabel("\(index + 1)번 자리에 컴퓨터 추가").accessibilityHint("컴퓨터의 단계를 고른다")
                    }
                }
            }
        }
        .padding(cardMetrics.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: cardMetrics.outerRadius).fill(LobbyPalette.well)
                .accessibilityElement(children: .ignore).accessibilityLabel("\(index + 1)번 자리, 빈자리")
                .accessibilityIdentifier("room.seat.\(index)")
                .accessibilitySortPriority(1)
        }
    }

    private var botLabel: some View {
        Text("컴퓨터").font(.caption.weight(.heavy)).foregroundStyle(theme.ink)
            .padding(.horizontal, 10).frame(minHeight: 44)
            .background(LobbyPalette.field, in: RoundedRectangle(cornerRadius: cardMetrics.innerRadius))
    }
}
