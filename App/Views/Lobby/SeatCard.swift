import SwiftUI
import YachtBot

/// 대기실 좌석 상자. 가로를 꽉 채우고 닉네임·승률·준비 상태를 보인다. 빈자리에는 초대·컴퓨터 단추가 있다.
struct SeatCard: View {
    let seat: RoomSeat?
    let index: Int
    let isHost: Bool
    let iAmHost: Bool
    let isMe: Bool
    var onInvite: () -> Void = {}
    var onAddBot: (BotDifficulty) -> Void = { _ in }
    var onRemoveBot: () -> Void = {}
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if let seat { filled(seat) } else { empty }
        }
        .frame(maxWidth: .infinity, minHeight: 60)
    }

    private func filled(_ seat: RoomSeat) -> some View {
        // 큰 글자에서는 이름·승률·상태를 줄마다 두어 닉네임이 잘리지 않게 한다.
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if seat.isBot {
                Image(systemName: "cpu").font(.title3.weight(.bold)).foregroundStyle(theme.brassInk)
                    .frame(width: 36, height: 36).background(theme.brass, in: Circle())
            } else {
                AvatarView(style: seat.avatarStyle ?? 0, photo: nil, size: 36)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(seat.displayName + (isHost ? " 👑" : "")).font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.8)
                Text(seat.isBot ? "늘 준비 완료" : seat.winRateText).font(.caption.weight(.semibold)).foregroundStyle(theme.inkSecondary)
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 6) }
            Text(status(seat)).font(.caption.weight(.heavy))
                .foregroundStyle(seat.ready || isHost ? Color(red: 0.81, green: 0.96, blue: 0.87) : theme.inkSecondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(seat.ready || isHost ? LobbyPalette.count : LobbyPalette.well, in: Capsule())
            if seat.isBot && iAmHost {
                Button(action: onRemoveBot) { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkSecondary) }
                    .buttonStyle(.plain).accessibilityLabel("컴퓨터 빼기").accessibilityIdentifier("room.seat.\(index).removeBot")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isMe ? LobbyPalette.fieldDeep.opacity(0.55) : LobbyPalette.card, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityLabel([seat.displayName, isHost ? "방장" : nil, seat.isBot ? nil : seat.winRateText, status(seat)]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("room.seat.\(index)")
    }

    private func status(_ seat: RoomSeat) -> String {
        if isHost { return "방장" }
        if !seat.present { return "연결 끊김" }
        return seat.ready ? "준비 완료" : "준비 중"
    }

    private var empty: some View {
        HStack(spacing: 8) {
            Text("빈자리").font(.subheadline.weight(.heavy)).foregroundStyle(theme.inkSecondary)
            Spacer()
            Button(action: onInvite) { Text("초대").font(.caption.weight(.heavy)).foregroundStyle(theme.ink)
                .padding(.horizontal, 10).padding(.vertical, 6).background(LobbyPalette.field, in: Capsule()) }
                .buttonStyle(.plain).accessibilityIdentifier("room.seat.\(index).invite")
            if iAmHost {
                Menu {
                    ForEach(BotDifficulty.allCases, id: \.self) { level in
                        Button(level.displayName) { onAddBot(level) }.accessibilityIdentifier("room.bot.\(level.rawValue)")
                    }
                } label: {
                    Text("컴퓨터").font(.caption.weight(.heavy)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 10).padding(.vertical, 6).background(LobbyPalette.field, in: Capsule())
                }
                .accessibilityIdentifier("room.seat.\(index).bot")
            }
        }
        .padding(12)
        .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("room.seat.\(index)")
    }
}
