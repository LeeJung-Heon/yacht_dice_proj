import SwiftUI

struct SnakesResultView: View {
    let model: SnakesTableModel
    let result: SnakesTableModel.Result
    let onAgain: () -> Void
    let onLeave: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(spacing: 16) {
                    Text("이번 판의 순위다").font(.title2.bold()).multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("snakes.result")
                        .padding(.top,24)
                    ForEach(result.ranking,id: \.seat) { place in row(place) }
                    if result.won,let reward = result.reward {
                        VStack(spacing: 6) {
                            Text("받은 보상").font(.caption.bold()).foregroundStyle(SnakesStyle.secondary)
                            Text(SnakesStyle.money(reward)).font(.title.bold().monospacedDigit())
                                .accessibilityLabel("받은 보상 \(SnakesStyle.money(reward))").accessibilityIdentifier("snakes.result.reward")
                        }.frame(maxWidth: .infinity).padding(20)
                            .background(SnakesStyle.well,in: RoundedRectangle(cornerRadius: 28))
                    }
                }.padding(16)
            }.scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 8) {
                SnakesButton(title: "한 판 더",id: "snakes.result.again",prominent: true,action: onAgain)
                SnakesButton(title: "나가기",id: "snakes.leave",action: onLeave)
            }.padding(12).background(.white.opacity(0.65),in: RoundedRectangle(cornerRadius: 32))
                .padding(.horizontal,16).padding(.bottom,12)
        }.background(SnakesStyle.paper.ignoresSafeArea()).foregroundStyle(SnakesStyle.ink)
    }

    private func row(_ place: SnakesTableModel.Place) -> some View {
        let seat = model.seats.first { $0.seat == place.seat }
        let tied = result.ranking.filter { $0.rank == place.rank }.count > 1
        let rank = "\(tied ? "공동 " : "")\(place.rank)등"
        return HStack(spacing: 12) {
            VStack(spacing: 5) {
                if place.rank == 1 { Image(systemName: "crown.fill").font(.title2).foregroundStyle(SnakesStyle.green) }
                Text(rank).font(.caption2.bold()).fixedSize(horizontal: false,vertical: true)
            }.padding(10).background(place.rank == 1 ? SnakesStyle.gold : SnakesStyle.well,in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading,spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: SnakesStyle.symbol(seat?.token ?? .circle)).foregroundStyle(SnakesStyle.color(place.seat))
                    Text(seat?.name ?? "").font(.headline.bold()).fixedSize(horizontal: false,vertical: true)
                }
                Text("\(place.cell)칸").font(.subheadline.bold().monospacedDigit()).foregroundStyle(SnakesStyle.secondary)
            }.frame(maxWidth: .infinity,alignment: .leading)
        }.padding(16).frame(maxWidth: .infinity,minHeight: place.rank == 1 ? 116 : 88)
            .background(place.rank == 1 ? Color(red: 0.98,green: 0.93,blue: 0.78) : .white.opacity(0.75),in: RoundedRectangle(cornerRadius: 32))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(rank), \(seat?.name ?? ""), \(place.cell)칸")
            .accessibilityIdentifier("snakes.result.row.\(place.seat)")
    }
}
