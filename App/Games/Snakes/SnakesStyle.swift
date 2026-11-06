import SwiftUI
import GameCore

/// 시안의 밝은 종이와 맵별 재질색을 화면에서도 잇는다.
enum SnakesStyle {
    static let paper = Color(hex: 0xFAF8EE)
    static let ink = Color(hex: 0x344039)
    static let secondary = Color(hex: 0x63735D)
    static let well = Color(hex: 0xE8ECD7)
    static let green = Color(hex: 0x405E3C)
    static let gold = Color(hex: 0xD3B26D)

    static func color(_ seat: Int) -> Color {
        Color(hex: [0xD3B26D, 0x82A4ED, 0x65C49A, 0xBD91DF][max(0, min(3, seat))])
    }
    static func symbol(_ token: SnakesToken) -> String {
        switch token { case .circle: "circle.fill"; case .square: "square.fill"; case .triangle: "triangle.fill"; case .diamond: "diamond.fill" }
    }
    static func tokenName(_ token: SnakesToken) -> String {
        switch token { case .circle: "원"; case .square: "네모"; case .triangle: "세모"; case .diamond: "마름모" }
    }
    static func money(_ value: Int) -> String { value.formatted(.number.locale(Locale(identifier: "ko_KR"))) + "원" }
}

struct SnakesButton: View {
    let title: String
    let id: String
    var prominent = false
    var enabled = true
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            Text(title).font(typeSize.isAccessibilitySize ? .caption2.bold() : .headline.bold()).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44).padding(10)
                .foregroundStyle(prominent ? Color.white : SnakesStyle.ink)
                .background(prominent ? SnakesStyle.green : SnakesStyle.well, in: RoundedRectangle(cornerRadius: 20))
                .opacity(enabled ? 1 : 0.45)
        }.buttonStyle(.plain).disabled(!enabled).accessibilityIdentifier(id)
    }
}

private extension Color {
    init(hex: UInt32) { self = RGB(hex: hex).color }
}
