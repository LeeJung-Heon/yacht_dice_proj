import SwiftUI

/// 카드 면과 위쪽 하이라이트, 짙은 아랫면을 그린다.
struct PaperCard: ViewModifier {
    @Environment(\.theme) private var theme
    let padding: CGFloat
    var cornerRadius: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius).fill(theme.cardBottom).offset(y: 4)
                    RoundedRectangle(cornerRadius: cornerRadius).fill(theme.paper)
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(theme.ink.opacity(0.08), lineWidth: 2.5)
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

    func body(content: Content) -> some View {
        content
            .font(.system(compact ? .subheadline : .headline, design: .rounded, weight: .heavy))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(prominent ? theme.brassInk : theme.ink)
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
            .opacity(isEnabled ? 1 : 0.45)
    }
}

extension View {
    func paperCard(padding: CGFloat = 16, cornerRadius: CGFloat = 20) -> some View {
        modifier(PaperCard(padding: padding, cornerRadius: cornerRadius))
    }
    func brassButton(prominent: Bool = true, compact: Bool = false) -> some View {
        modifier(BrassButton(prominent: prominent, compact: compact))
    }
}
