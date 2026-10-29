import SwiftUI

/// 로비·대기실의 구분 색. 선 대신 색으로 가른다.
enum LobbyPalette {
    static let card = Color(red: 0.23, green: 0.11, blue: 0.09)
    static let field = Color(red: 0.25, green: 0.13, blue: 0.11)
    static let fieldDeep = Color(red: 0.42, green: 0.23, blue: 0.13)
    static let well = Color(red: 0.11, green: 0.04, blue: 0.03)
    static let locked = Color(red: 0.61, green: 0.55, blue: 0.88)
    static let lockedFill = Color(red: 0.36, green: 0.29, blue: 0.61)
    static let count = Color(red: 0.18, green: 0.42, blue: 0.29)
    static let game = Color(red: 0.42, green: 0.29, blue: 0.18)
    static let tournament = Color(red: 0.48, green: 0.31, blue: 0.12)
    static let full = Color(red: 0.29, green: 0.21, blue: 0.19)
}

/// 화면 전체를 어둡게 덮고 가운데에 카드를 띄우는 팝업. 바깥을 누르면 닫힌다.
struct DimmedPopup<Content: View>: View {
    let onDismiss: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
                // 닫기·취소 단추와 탈출 동작이 있으므로 장식 덮개를 다시 읽지 않는다.
                .accessibilityHidden(true)
            // 짧으면 가운데에, 화면보다 길면 맨 위부터 보이도록 최소 높이를 화면 높이로 둔다.
            GeometryReader { geometry in
                ScrollView {
                    content
                        .padding(16)
                        .background(theme.paper, in: RoundedRectangle(cornerRadius: ConcentricCards.button(inset: 16).outerRadius))
                        .contentShape(RoundedRectangle(cornerRadius: ConcentricCards.button(inset: 16).outerRadius))
                        .onTapGesture {} // 카드 안의 빈 부분을 눌러도 팝업이 닫히지 않는다.
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: 520)
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                        .background {
                            // ScrollView가 덮개의 탭을 받으므로, 그 안의 빈 영역도 닫기에 연결한다.
                            Color.clear.contentShape(Rectangle()).onTapGesture(perform: onDismiss)
                                .accessibilityHidden(true)
                        }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onDismiss)
        .transition(.opacity)
    }
}
