import SwiftUI
import GameCore

/// 햇살 과수원. 시안에서 직접 그린 벡터는 에셋의 Orchard 폴더에 모았다.
enum AppleStyle {
    static let badge = Image(.orchardBadge).resizable()
    static let fruit = Image(.orchardApple).resizable()
    static let basket = Image(.orchardBasket).resizable()
    static let trophy = Image(.orchardTrophy).resizable()

    static let ink = RGB(hex: 0xFFFFFF)
    static let field = RGB(hex: 0xD2F398)
    static let empty = RGB(hex: 0xA3CF62)
    static let score = RGB(hex: 0x24613B)
    static let panel = RGB(hex: 0x174F36)
    static let number = RGB(hex: 0xFFF5D7)
    static let secondary = RGB(hex: 0x326747)
    static let primary = RGB(hex: 0xC52336)
    static let veil = RGB(hex: 0x123B25).color.opacity(0.72)
    static let warning = RGB(hex: 0x98223C)
    static let yellow = RGB(hex: 0xFFECA3)
    static let track = RGB(hex: 0x0B3626)
    static let urgentTrack = RGB(hex: 0x671125)
    static let progress = RGB(hex: 0xC0EF72)

    static var disconnected: some View {
        Image(systemName: "wifi.slash")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(yellow.color)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(track.color, in: Circle())
    }

    /// 선택한 영역과 합 표시를 같은 색으로 묶고 합 옆에 기호도 붙인다.
    struct Selection {
        let tone: RGB
        let wash: RGB
        let symbol: String

        init(sum: Int) {
            if sum < AppleGame.target {
                tone = RGB(hex: 0x3C458A)
                wash = RGB(hex: 0xE4E8FF)
                symbol = "ellipsis"
            } else if sum == AppleGame.target {
                tone = RGB(hex: 0x005344)
                wash = RGB(hex: 0xFFF6A9)
                symbol = "checkmark"
            } else {
                tone = RGB(hex: 0x86234B)
                wash = RGB(hex: 0xFFE0E7)
                symbol = "xmark"
            }
        }
    }

    static func landscape(sky: CGFloat, grass: CGFloat) -> some View {
        VStack(spacing: 0) {
            Image(.orchardSky).resizable().frame(height: sky)
            Spacer(minLength: 0)
            // 작은 화면에서는 꽃을 납작하게 누르지 않고 풀밭의 아래쪽을 잘라 낸다.
            GeometryReader { proxy in
                Image(.orchardGrass).resizable()
                    .frame(height: max(grass, proxy.size.width * 0.24))
            }
            .frame(height: grass)
            .clipped()
        }
        .background(field.color)
        .accessibilityHidden(true)
    }

    static func plaque(_ fill: RGB, raised: Bool = true) -> some View {
        Capsule().fill(fill.color)
            .shadow(color: RGB(hex: 0x103C2A).color.opacity(raised ? 1 : 0), radius: 0, y: 4)
            .shadow(color: RGB(hex: 0x3D5926).color.opacity(raised ? 0.17 : 0), radius: 6, y: 5)
    }
}
