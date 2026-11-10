import SwiftUI

/// 보유금이 없는 좌석은 글자와 여백을 만들지 않는다.
struct SeatMoneyText: View {
    let money: Int?
    let seat: Int

    var body: some View {
        if let money {
            Text("🪙 \(Won.text(money))")
                .font(.caption2.weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.65)
                .accessibilityLabel("보유금 \(Won.text(money))")
                .accessibilityIdentifier("seat.money.\(seat)")
        }
    }

    static func reading(_ money: Int?) -> String {
        money.map { ", 보유금 \(Won.text($0))" } ?? ""
    }
}

/// 넉넉하면 이름 곁에, 큰 글자이거나 좁으면 이름 아래에 돈을 둔다.
struct SeatNameMoney: View {
    let name: String
    let money: Int?
    let seat: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if money == nil {
            Text(name)
        } else if typeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Text(name)
                    SeatMoneyText(money: money, seat: seat)
                }.fixedSize()
                stacked
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            SeatMoneyText(money: money, seat: seat)
        }
    }
}
