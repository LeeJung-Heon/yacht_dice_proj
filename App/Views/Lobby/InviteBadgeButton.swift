import SwiftUI

/// 허브 머리말의 초대 아이콘. 받은 초대가 있으면 숫자 배지가 붙고, 누르면 수락·거절 팝업이 뜬다.
struct InviteBadgeButton: View {
    let count: Int
    let action: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.isNarrowScreen) private var narrowScreen
    @Environment(\.dynamicTypeSize) private var typeSize
    private var compact: Bool { narrowScreen && typeSize.isAccessibilitySize }

    var body: some View {
        Button(action: action) {
            Text("✉️").font(compact ? .system(size: 26) : .title3)
                .frame(width: 44, height: 44)
                .background(LobbyPalette.card, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text("\(count)").font(compact ? .system(size: 12, weight: .heavy) : .caption2.weight(.heavy)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                            .background(theme.error, in: Capsule())
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count == 0 ? "초대 없음" : "초대 \(count)개")
        .accessibilityIdentifier("hub.invites")
    }
}
