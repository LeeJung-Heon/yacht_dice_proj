import SwiftUI
import GameCore

enum MatgoStyle {
    static let accent = GameAccent(fill: RGB(hex: 0xF38DA8), ink: RGB(hex: 0x46192B), deep: RGB(hex: 0xA74867))
    static let theme = Theme(palette: Theme.felt.palette.accented(with: accent), isDark: true, accent: accent)

    static func money(_ amount: Int) -> String {
        let amount = abs(amount)
        guard amount >= 10_000, amount < 100_000_000, amount % 10_000 != 0 else { return Won.text(amount) }
        return "\(amount / 10_000)만 \((amount % 10_000).formatted(.number.locale(Locale(identifier: "ko_KR"))))원"
    }
}

private struct MatgoReduceMotionKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// 고정 장면에서도 시스템 설정과 같은 정적 전환을 확인한다.
    var matgoReduceMotion: Bool {
        get { self[MatgoReduceMotionKey.self] }
        set { self[MatgoReduceMotionKey.self] = newValue }
    }
}

/// 판의 패 한 장. 그림은 Codex B의 `HwatuCardView`(다듬은 위키미디어 화투)를 쓰고, 들어 올림·강조는 판 화면이 겉에서 그린다.
struct MatgoCardFace: View {
    var card: HwatuCard?
    var asPi = false
    @Environment(\.matgoMovingCards) private var movingCards

    var body: some View {
        HwatuCardView(card: card, badge: asPi ? .ssangpi : nil)
            .aspectRatio(92.0 / 144, contentMode: .fit)
            .anchorPreference(key: MatgoAnchors.self, value: .bounds) { anchor in
                card.map { ["card.\($0.id)": anchor] } ?? [:]
            }
            .opacity(card.map { movingCards.contains($0) } == true ? 0 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(card.map { $0.spokenName + (asPi ? ", 쌍피로 씀" : "") } ?? "패 뒷면")
    }
}

/// 외곽 반경은 단추 반경과 안쪽 여백의 합이다.
struct MatgoButton: View {
    var title: String
    var id: String
    var prominent = false
    var compact = false
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 12).padding(.vertical, compact ? 0 : 8)
                .foregroundStyle(enabled && prominent ? MatgoStyle.theme.brassInk : Theme.felt.ink)
                .background(enabled && prominent ? MatgoStyle.theme.brass : Theme.felt.raised,
                            in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
    }
}
