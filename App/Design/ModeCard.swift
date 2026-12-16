import SwiftUI

/// 메뉴의 모드 카드. 카드 전체가 버튼이다.
struct ModeCard<Accessory: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.isNarrowScreen) private var narrowScreen
    @Environment(\.dynamicTypeSize) private var typeSize
    private var compact: Bool { narrowScreen && typeSize.isAccessibilitySize }
    let icon: String
    let title: String
    let subtitle: String
    /// 카드 안 버튼의 접근성 식별자. 컨테이너에 걸면 탭이 버튼에 닿지 않는다.
    var identifier: String? = nil
    var expanded = false
    var prominent = false
    var minimumButtonHeight: CGFloat? = nil
    let action: () -> Void
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 14) {
                    Image(systemName: icon)
                        .font(compact ? .system(size: 28, weight: .heavy) : .title2.weight(.heavy))
                        .symbolVariant(.fill)
                        .foregroundStyle(prominent ? theme.brassInk : theme.brass)
                        .frame(width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(prominent ? theme.brassInk : theme.ink)
                        Text(subtitle).font(.caption.weight(.medium)).foregroundStyle(prominent ? theme.brassInk : theme.inkSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(compact ? .system(size: 14, weight: .heavy) : .caption.weight(.heavy))
                        .foregroundStyle(prominent ? theme.brassInk : theme.inkSecondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
                .frame(minHeight: minimumButtonHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier ?? "")
            .accessibilityValue(expanded ? "펼침" : "")
            accessory()
        }
        // 펼치면 아래 모서리에 난이도 단추가 놓여 단추와 동심인 반지름으로 바꾼다.
        .paperCard(padding: 14, cornerRadius: expanded ? ConcentricCards.button(inset: 14).outerRadius : 22,
                   fill: prominent ? theme.brass : nil,
                   bottom: prominent ? theme.brassDeep : nil,
                   highlight: prominent ? theme.ink.opacity(0.18) : nil)
    }
}

extension ModeCard where Accessory == EmptyView {
    init(icon: String, title: String, subtitle: String, identifier: String? = nil, prominent: Bool = false,
         minimumButtonHeight: CGFloat? = nil, action: @escaping () -> Void) {
        self.init(icon: icon, title: title, subtitle: subtitle, identifier: identifier, expanded: false, prominent: prominent,
                  minimumButtonHeight: minimumButtonHeight, action: action) { EmptyView() }
    }
}
