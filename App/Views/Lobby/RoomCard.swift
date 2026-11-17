import SwiftUI

/// 로비의 방 상자다. 금색은 바로 들어갈 수 있는 방, 보라는 비밀번호 방, 회색은 꽉 찬 방을 나타낸다.
struct RoomCard: View {
    let room: LobbyRoom
    let game: GameID
    @Environment(\.theme) private var theme

    private var tournament: Bool { RoomCapacity.isTournament(game: game, capacity: room.capacity) }

    private var border: Color {
        switch room.tone { case .open: theme.brass; case .locked: LobbyPalette.locked; case .full: LobbyPalette.full }
    }

    private var fill: Color {
        guard game == .seotda || game == .snakes else { return LobbyPalette.card }
        return switch room.tone {
        case .open: LobbyPalette.card
        case .locked: LobbyPalette.lockedFill
        case .full: LobbyPalette.full
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text((room.locked ? "🔒 " : "") + room.title)
                .font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                .lineLimit(2).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if game == .archery {
                Text(room.archeryVenue.flatMap(ArcheryVenue.init(rawValue:))?.title ?? "무작위")
                    .font(.caption.weight(.semibold)).foregroundStyle(theme.inkSecondary)
            }
            if game == .snakes {
                Text(SnakesRoomMap.title(room.snakesMap)).font(.caption.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if game == .seotda {
                SeotdaStakeLabel(stake: room.stake).font(.caption.weight(.heavy)).foregroundStyle(theme.brass)
            } else if game == .matgo {
                MatgoStakeLabel(stake: room.stake).font(.caption.weight(.heavy)).foregroundStyle(theme.brass)
            } else {
                Text("🪙 \(Won.text(room.stake))").font(.caption.weight(.heavy)).foregroundStyle(theme.brass)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Image(systemName: game.filledIcon).font(.caption.weight(.bold)).foregroundStyle(theme.ink)
                    .padding(.horizontal, 6).padding(.vertical, 3).background(LobbyPalette.well, in: Capsule())
                if tournament { Text("🏆").font(.caption.weight(.bold)) }
                Spacer(minLength: 0)
                Text("\(room.seated)/\(room.capacity)명").font(.caption.weight(.heavy)).monospacedDigit().foregroundStyle(theme.ink)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(LobbyPalette.well, in: Capsule())
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .background(fill, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            if game != .seotda && game != .snakes { RoundedRectangle(cornerRadius: 14).strokeBorder(border, lineWidth: 2) }
        }
        .opacity(room.tone == .full ? 0.55 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([room.title, "\(room.seated)/\(room.capacity)명", game == .seotda ? SeotdaStakeLabel.reading(room.stake) : game == .matgo ? MatgoStakeLabel.reading(room.stake) : "판돈 \(Won.text(room.stake))",
                             game == .snakes ? SnakesRoomMap.title(room.snakesMap) : nil,
                             game == .archery ? (room.archeryVenue.flatMap(ArcheryVenue.init(rawValue:))?.title ?? "무작위") : nil,
                             tournament ? "토너먼트" : nil, room.locked ? "비밀번호 방" : nil,
                             room.tone == .full ? "꽉 찬 방" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }
}
