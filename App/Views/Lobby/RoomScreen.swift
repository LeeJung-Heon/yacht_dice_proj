import SwiftUI

/// 대기실. 작업 8에서 좌석·아래 단추를 채운다.
struct RoomScreen: View {
    let container: AppContainer
    let game: GameID
    private let theme = Theme.felt

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground()
                VStack(spacing: 12) {
                    Text(container.rooms.room?.title ?? "대기실").font(.title2.weight(.heavy)).foregroundStyle(theme.ink)
                        .accessibilityIdentifier("room.title")
                    Button {
                        Task { await container.rooms.leave(); container.showLobby(game) }
                    } label: { Text("나가기").brassButton(prominent: false) }
                        .buttonStyle(.plain).accessibilityIdentifier("room.leave")
                }
            }
            .accessibilityIdentifier("room.screen")
        }
        .environment(\.theme, theme)
    }
}
