import SwiftUI
import GameCore

struct SeotdaGuideView: View {
    let myHand: SeotdaHand?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    private let theme = SeotdaStyle.theme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    Text("족보").font(.largeTitle.bold()).frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("seotda.guideSheet")
                    ForEach(SeotdaGuide.ladder) { row in
                        ladderRow(row)
                    }
                    ForEach(SeotdaGuide.specials) { row in
                        let selected = myHand?.special == row.special
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                if selected { Image(systemName: "arrow.right.circle.fill").accessibilityHidden(true) }
                                Text(row.name).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                    .accessibilityIdentifier("seotda.guide.special.\(row.special.rawValue)")
                                .accessibilityLabel("\(row.name), \(row.cards.map(\.spokenName).joined(separator: ", "))")
                            }
                            cards(row.cards, width: 44)
                            Text(row.detail).font(.body).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                        .foregroundStyle(selected ? theme.brassInk : theme.ink)
                        .background(selected ? theme.brass : theme.paper, in: RoundedRectangle(cornerRadius: 24))
                    }
                }.padding(16)
            }
            .background(theme.table)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { dismiss() }.accessibilityIdentifier("seotda.guide.close")
                }
            }
        }
        .foregroundStyle(theme.ink).tint(theme.brass).preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    private func ladderRow(_ row: SeotdaGuide.Row) -> some View {
        let selected = myHand.map { SeotdaGuide.position(of: $0) == row.step } ?? false
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            HStack(spacing: 8) {
                Text("\(row.step)").font(.headline.monospacedDigit())
                if selected { Image(systemName: "arrow.right.circle.fill").accessibilityHidden(true) }
            }
            .foregroundStyle(selected ? theme.brassInk : theme.inkSecondary)
            cards(row.cards, width: 30)
            Text(row.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("\(row.name), 28단계 가운데 \(row.step)단계, \(row.cards.map(\.spokenName).joined(separator: ", "))")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("seotda.guide.step.\(row.step)")
        }
        .padding(14)
        .foregroundStyle(selected ? theme.brassInk : theme.ink)
        .background(selected ? theme.brass : theme.paper, in: RoundedRectangle(cornerRadius: 22))
    }

    private func cards(_ cards: [HwatuCard], width: CGFloat) -> some View {
        HStack(spacing: 5) {
            ForEach(cards, id: \.self) { card in HwatuCardView(card: card).frame(width: width) }
        }.accessibilityHidden(true)
    }
}
