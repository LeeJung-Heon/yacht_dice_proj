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

/// 패 그림 담당의 HwatuCardView가 합쳐지면 이 보기의 본문만 바꾼다.
/// 현재는 월 숫자와 종류 기호로 구별하는 자리표시다.
struct MatgoCardFace: View {
    var card: HwatuCard?
    var asPi = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack {
                RoundedRectangle(cornerRadius: width * 0.08)
                    .fill(card == nil ? MatgoStyle.theme.brass : Theme.felt.ivory)
                if let card {
                    VStack(spacing: 2) {
                        Text("\(card.month)").font(.system(size: width * 0.32, weight: .black, design: .rounded))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Spacer(minLength: 0)
                        Image(systemName: symbol(card)).font(.system(size: width * 0.43, weight: .bold))
                        Spacer(minLength: 0)
                        if card.kind == .ssangpi || asPi {
                            HStack(spacing: 3) { Circle(); Circle() }.frame(width: width * 0.3, height: width * 0.11)
                        }
                    }
                    .padding(width * 0.12)
                    .foregroundStyle(MatgoStyle.theme.brassInk)
                } else {
                    Image(systemName: "suit.diamond.fill")
                        .font(.system(size: width * 0.5)).foregroundStyle(MatgoStyle.theme.brassInk)
                }
            }
        }
        .aspectRatio(92.0 / 144, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.map { $0.spokenName + (asPi ? ", 쌍피로 씀" : "") } ?? "패 뒷면")
    }

    private func symbol(_ card: HwatuCard) -> String {
        switch card.kind {
        case .gwang: "sun.max.fill"
        case .yeol: "bird.fill"
        case .tti: "bookmark.fill"
        case .ssangpi: "leaf.fill"
        case .pi: "leaf"
        }
    }
}

/// 외곽 반경은 단추 반경과 안쪽 여백의 합이다.
struct MatgoButton: View {
    var title: String
    var id: String
    var prominent = false
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(enabled && prominent ? MatgoStyle.theme.brassInk : Theme.felt.ink)
                .background(enabled && prominent ? MatgoStyle.theme.brass : Theme.felt.raised,
                            in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
    }
}
