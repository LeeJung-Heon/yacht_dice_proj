import SwiftUI

/// 두 게임의 지도 선택을 같은 크기와 접근성으로 표시한다.
struct MenuMapPicker<Thumbnail: View>: View {
    let keys: [String]
    @Binding var selection: String
    let identifier: String
    let itemPrefix: String
    let title: (String) -> String
    @ViewBuilder let thumbnail: (String) -> Thumbnail
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(keys, id: \.self) { key in
                    Button { selection = key } label: {
                        VStack(spacing: 5) {
                            thumbnail(key).frame(width: 104, height: 64).clipped().accessibilityHidden(true)
                            Text(title(key)).font(.caption.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true).frame(width: 104)
                        }
                        .padding(4)
                        .background(selection == key ? theme.brass.opacity(0.25) : .clear)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(selection == key ? theme.brass : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("\(itemPrefix).\(key)")
                    .accessibilityLabel(title(key))
                    .accessibilityAddTraits(selection == key ? .isSelected : [])
                }
            }.padding(.vertical, 4)
        }.accessibilityIdentifier(identifier)
    }
}
