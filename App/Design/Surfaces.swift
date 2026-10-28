import SwiftUI

/// 카드 면과 위쪽 하이라이트, 짙은 아랫면을 그린다.
struct PaperCard: ViewModifier {
    @Environment(\.theme) private var theme
    let padding: CGFloat
    var cornerRadius: CGFloat = 20
    var fill: Color? = nil
    var bottom: Color? = nil
    var highlight: Color? = nil

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius).fill(bottom ?? theme.cardBottom).offset(y: 4)
                    RoundedRectangle(cornerRadius: cornerRadius).fill(fill ?? theme.paper)
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(highlight ?? theme.ink.opacity(0.08), lineWidth: 2.5)
                        .mask(alignment: .top) { Rectangle().frame(height: 16) }
                }
                .shadow(color: .black.opacity(0.25), radius: 8, y: 5)
            }
    }
}

/// 강조색과 짙은 아랫면을 갖는 둥근 단추를 그린다.
struct BrassButton: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let prominent: Bool
    var compact = false
    var foreground: Color? = nil
    var disabledOpacity: Double = 0.45

    func body(content: Content) -> some View {
        content
            .font(.system(compact ? .subheadline : .headline, design: .rounded, weight: .heavy))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(foreground ?? (prominent ? theme.brassInk : theme.ink))
            .padding(.horizontal, compact ? 10 : 20)
            .padding(.vertical, compact ? 9 : 12)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(prominent ? theme.brassDeep : theme.cardBottom).offset(y: 4)
                    RoundedRectangle(cornerRadius: 20)
                        .fill(prominent ? theme.brass : theme.raised)
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(theme.ink.opacity(prominent ? 0.18 : 0.08), lineWidth: 2.5)
                        .mask(alignment: .top) { Rectangle().frame(height: 14) }
                }
            }
            .opacity(isEnabled ? 1 : disabledOpacity)
    }
}

extension View {
    func paperCard(padding: CGFloat = 16, cornerRadius: CGFloat = 20,
                   fill: Color? = nil, bottom: Color? = nil, highlight: Color? = nil) -> some View {
        modifier(PaperCard(padding: padding, cornerRadius: cornerRadius,
                           fill: fill, bottom: bottom, highlight: highlight))
    }
    /// 모서리를 차지하는 안쪽 도형과 동심이 되도록 여백과 반지름을 함께 받는다.
    func paperCard(_ card: ConcentricCard, fill: Color? = nil, bottom: Color? = nil, highlight: Color? = nil) -> some View {
        paperCard(padding: card.inset, cornerRadius: card.outerRadius, fill: fill, bottom: bottom, highlight: highlight)
    }
    func brassButton(prominent: Bool = true, compact: Bool = false,
                     foreground: Color? = nil, disabledOpacity: Double = 0.45) -> some View {
        modifier(BrassButton(prominent: prominent, compact: compact,
                             foreground: foreground, disabledOpacity: disabledOpacity))
    }
}
