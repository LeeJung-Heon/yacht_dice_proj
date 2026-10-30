import GameCore
import SwiftUI

/// 실행 인자로만 여는 패 그림 검토 화면이다. 게임 메뉴에는 노출하지 않는다.
struct HwatuGalleryScreen: View {
    @State private var selected = false

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 28) {
                        HStack(alignment: .bottom, spacing: 16) {
                            Button { selected.toggle() } label: {
                                HwatuCardView(card: .m01Gwang, state: selected ? .lifted : .normal)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("hwatu.state.normal")
                            HwatuCardView(card: .m01Gwang, state: .lifted)
                                .accessibilityIdentifier("hwatu.state.lifted")
                            HwatuCardView(card: .m09Yeol, state: .playable, badge: .ssangpi)
                                .accessibilityIdentifier("hwatu.state.playable")
                            HwatuCardView(card: .m01Gwang, state: .dimmed)
                                .accessibilityIdentifier("hwatu.state.dimmed")
                            HwatuCardView(badge: .init(text: "20", spokenName: "20장"))
                                .accessibilityIdentifier("hwatu.state.back")
                        }
                        .frame(maxWidth: 384)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                                 count: geometry.size.width >= 400 ? 8 : 6), spacing: 12) {
                            ForEach(HwatuCard.allCases) { card in
                                HwatuCardView(card: card)
                                    .accessibilityIdentifier("hwatu.card.\(card.rawValue)")
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 16)
                }
            }
            .background { FeltBackground() }
            .navigationTitle("화투 패")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
