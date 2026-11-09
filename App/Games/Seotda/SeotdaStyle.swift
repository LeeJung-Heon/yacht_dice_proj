import SwiftUI
import GameCore

enum SeotdaStyle {
    static let theme = Theme.felt.accented(for: .seotda)
    static func money(_ value: Int) -> String { MatgoStyle.money(value) }
    static func title(_ move: Seotda.Move) -> String {
        switch move { case .die: "다이"; case .check: "체크"; case .call: "콜"; case .ttadang: "따당"; case .half: "하프" }
    }
    static func myHandSpoken(_ hand: SeotdaHand) -> String { "내 패 " + spoken(hand) }
    static func myCardSpoken(_ card: HwatuCard?, index: Int) -> String {
        "내 패 \(index == 0 ? "첫째" : "둘째") 장, \(card?.spokenName ?? "덮임")"
    }
    static func netMoney(_ net: Int) -> String { "\(net > 0 ? "+" : net < 0 ? "−" : "")🪙 \(money(abs(net)))" }
    static func netSpoken(_ net: Int) -> String { "\(money(abs(net)))\(net > 0 ? " 얻음" : net < 0 ? " 잃음" : "")" }
    static func spoken(_ hand: SeotdaHand) -> String { "\(hand.name), 28단계 가운데 \(hand.step)단계" }
}

struct SeotdaButton: View {
    let title: String
    let id: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44).padding(10)
                .foregroundStyle(prominent ? SeotdaStyle.theme.brassInk : Theme.felt.ink)
                .background(prominent ? SeotdaStyle.theme.brass : Theme.felt.raised, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }
}

/// 뒤집기의 전반은 뒷면, 후반은 앞면이다. 접근성 이름은 바깥의 조작 요소가 제공한다.
struct SeotdaCardFace: View, Animatable {
    let card: HwatuCard?
    nonisolated var reveal: Double
    nonisolated var animatableData: Double { get { reveal } set { reveal = newValue } }

    var body: some View {
        HwatuCardView(card: reveal >= 0.5 ? card : nil)
            .rotation3DEffect(.degrees(reveal < 0.5 ? reveal * 180 : (reveal - 1) * 180), axis: (x: 0, y: 1, z: 0))
            .accessibilityHidden(true)
    }
}

struct SeotdaAnchors: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func seotdaAnchor(_ key: String) -> some View {
        anchorPreference(key: SeotdaAnchors.self, value: .bounds) { [key: $0] }
    }
}
