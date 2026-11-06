import SwiftUI

/// 받은 초대의 수락·거절 팝업. 보낸 사람·방 제목·게임·인원·판돈을 보이고, 쓸 수 있는 돈이 판돈보다 적으면 수락을 막는다.
/// 초대 아이콘이나 초대 알림이 열고, 어느 화면 위에서든 뜬다.
struct InvitePopup: View {
    let container: AppContainer
    @Environment(\.theme) private var theme
    @State private var busy = false
    @State private var message: String?

    private var invite: RoomInvite? { container.shownInvite }

    var body: some View {
        DimmedPopup(onDismiss: { container.closeInvites() }) {
            if let invite {
                RoomInviteCard(invite: invite, available: container.wallet.status?.balance, busy: busy, message: message,
                               onDecline: { act { try await container.respondInvite(invite, accept: false) } },
                               onAccept: { act { try await container.respondInvite(invite, accept: true) } })
            } else { empty }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoomEmptyMessage(title: "받은 초대가 없다", symbol: "envelope.open.fill", artworkLabel: "빈 초대장", identifier: "invite.empty")
            Button { container.closeInvites() } label: { Text("닫기").frame(maxWidth: .infinity).brassButton(prominent: false, compact: true) }
                .buttonStyle(.plain).accessibilityIdentifier("invite.close")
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

/// 받은 초대의 내용과 행동을 그린다. 실제 팝업과 고정 장면이 같은 화면을 쓴다.
struct RoomInviteCard: View {
    let invite: RoomInvite
    let available: Int?
    var busy = false
    var message: String?
    let onDecline: () -> Void
    let onAccept: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isNarrowScreen) private var narrowScreen

    var body: some View {
        let game = GameID(rawValue: invite.game)
        let short = available.map { $0 < StakeRules.minimumBalance(for: game, stake: invite.stake) } ?? false
        let large = dynamicTypeSize.isAccessibilitySize
        let compact = large && narrowScreen
        let chips = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        let buttons = large ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(invite.fromName)\(compact ? "\n" : " ")님의 초대")
                    .font(.system(compact ? .caption : .title3, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(invite.title).font(.headline.weight(.heavy)).foregroundStyle(theme.brassInk).lineLimit(2)
                    .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.brass, in: RoundedRectangle(cornerRadius: 10))
                if game == .snakes {
                    Text(SnakesRoomMap.title(invite.snakesMap)).font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                chips {
                    if let game {
                        chip(Text(Image(systemName: game.filledIcon)) + Text(" \(game.title)"), LobbyPalette.game)
                    }
                    chip(Text("\(invite.seated)/\(invite.capacity)"), LobbyPalette.count)
                    if game != .matgo && game != .seotda { chip(Text("🪙 \(Won.text(invite.stake))"), LobbyPalette.well) }
                }
                if game == .seotda {
                    SeotdaStakeLabel(stake: invite.stake).font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 10))
                } else if game == .matgo {
                    MatgoStakeLabel(stake: invite.stake).font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(invite.fromName) 님의 초대, \(invite.title), \(game?.title ?? invite.game), \(invite.seated)/\(invite.capacity)명, " + (game == .seotda ? SeotdaStakeLabel.reading(invite.stake) : game == .matgo ? MatgoStakeLabel.reading(invite.stake) : "판돈 \(Won.text(invite.stake))") + (game == .snakes ? ", \(SnakesRoomMap.title(invite.snakesMap))" : ""))
            .accessibilityIdentifier("invite.popup")
            .accessibilityAddTraits(.isHeader)
            if short {
                Text(game == .matgo || game == .seotda ? "잔액 부족" : "쓸 수 있는 돈이 판돈보다 적어 수락할 수 없다.").font(.footnote.weight(.semibold)).foregroundStyle(theme.error)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("invite.short")
            }
            if let message {
                Text(message).font(.footnote.weight(.semibold)).foregroundStyle(theme.error).accessibilityIdentifier("invite.message")
            }
            buttons {
                Button(action: onDecline) {
                    Text("거절").frame(maxWidth: .infinity).brassButton(prominent: false, compact: true)
                }
                .buttonStyle(.plain).disabled(busy).accessibilityIdentifier("invite.decline")
                .accessibilityHint("초대를 거절하고 닫는다")
                Button(action: onAccept) {
                    Text("수락").frame(maxWidth: .infinity).brassButton(prominent: true, compact: true)
                }
                .buttonStyle(.plain).disabled(busy || short).accessibilityIdentifier("invite.accept")
                .accessibilityHint("초대받은 대기실로 들어간다")
            }
        }
    }

    private func chip(_ text: Text, _ color: Color) -> some View {
        text.font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 10).padding(.vertical, 8).background(color, in: RoundedRectangle(cornerRadius: 10))
    }

}
