import SwiftUI

/// 빈 탁자와 초대에 같은 크기의 작은 그림을 쓴다. 그림과 문구에만 식별자를 붙인다.
struct RoomEmptyMessage: View {
    let title: String
    let symbol: String
    let artworkLabel: String
    let identifier: String
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                HStack(spacing: 76) {
                    VStack(spacing: 16) { Circle(); Circle() }
                    VStack(spacing: 16) { Circle(); Circle() }
                }
                .foregroundStyle(LobbyPalette.field).frame(width: 112, height: 56).accessibilityHidden(true)
                RoundedRectangle(cornerRadius: 18).fill(LobbyPalette.fieldDeep)
                    .frame(width: 96, height: 64).accessibilityHidden(true)
                Image(systemName: symbol).font(.system(size: 32, weight: .semibold)).foregroundStyle(theme.brass)
                    .accessibilityLabel(artworkLabel).accessibilityIdentifier(identifier + ".art")
            }
            .frame(width: 112, height: 76)
            Text(title).font(.headline.weight(.heavy)).foregroundStyle(theme.ink)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier(identifier)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 처음 읽는 동안 방 상자나 좌석의 자리를 남긴다. 동작 줄이기에서는 밝기가 고정된다.
struct RoomLoadingPlaceholder: View {
    enum Kind { case lobby, seats }
    let kind: Kind
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || ProcessInfo.processInfo.arguments.contains("-roomStateReduceMotion") }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(kind == .lobby ? "방 목록을 읽는 중이다" : "대기실을 읽는 중이다")
                .font(.subheadline.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(kind == .lobby ? "lobby.loading" : "room.loading")
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { context in
                placeholders
                    .opacity(reduceMotion ? 0.85 : 0.72 + 0.12 * sin(context.date.timeIntervalSinceReferenceDate * .pi / 1.2))
            }
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var placeholders: some View {
        if kind == .lobby {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(0..<6) { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        Capsule().fill(LobbyPalette.field).frame(height: 12)
                        Capsule().fill(LobbyPalette.fieldDeep).frame(width: 56, height: 10)
                        Spacer(minLength: 0)
                    }
                    .padding(12).frame(height: 104)
                    .background(LobbyPalette.card, in: RoundedRectangle(cornerRadius: 24))
                }
            }
        } else {
            VStack(spacing: 12) {
                ForEach(0..<4) { _ in
                    HStack(spacing: 12) {
                        Circle().fill(LobbyPalette.field).frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 8) {
                            Capsule().fill(LobbyPalette.field).frame(width: 120, height: 12)
                            Capsule().fill(LobbyPalette.fieldDeep).frame(width: 76, height: 10)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12).frame(maxWidth: .infinity)
                    .background(LobbyPalette.card, in: RoundedRectangle(cornerRadius: 30))
                }
            }
        }
    }
}
