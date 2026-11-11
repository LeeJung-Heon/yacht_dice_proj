import SwiftUI

/// 방에서 빠진 까닭과 금액을 로비 위에서 확인한다.
struct RoomNoticePopup: View {
    let notice: RoomNotice
    let dismiss: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var titleFocused: Bool

    private var large: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        DimmedPopup(onDismiss: dismiss) {
            VStack(alignment: .leading, spacing: 14) {
                Text(RoomNotice.alertTitle)
                    .font((large ? Font.headline : .title3).weight(.heavy)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("room.notice.title")
                    .accessibilityFocused($titleFocused)
                Text(notice.reason == "funds" ? "보유금이 이 방의 최대 판돈보다 적다" : notice.message)
                    .font(large ? .caption : .subheadline).foregroundStyle(theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(notice.title) · \(GameID(rawValue: notice.game)?.title ?? notice.game)")
                    .font((large ? Font.caption : .headline).weight(.semibold)).foregroundStyle(theme.brassInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.brass, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("room.notice.room")
                if notice.reason == "funds" {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("필요한 돈 🪙 \(Won.text(notice.required))")
                            .accessibilityIdentifier("room.notice.required")
                        Text("내 돈 🪙 \(Won.text(notice.balance))")
                            .accessibilityIdentifier("room.notice.balance")
                    }
                    .font((large ? Font.caption : .subheadline).weight(.semibold)).monospacedDigit().foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 12))
                }
                Button(action: dismiss) {
                    Text("확인").frame(maxWidth: .infinity).brassButton(prominent: true)
                }
                .buttonStyle(.plain).accessibilityIdentifier("room.notice.ok")
            }
        }
        .task { titleFocused = true }
    }
}
