import SwiftUI

/// 섯다의 기본 판돈과 한 판에 묶일 수 있는 최대 금액을 함께 읽는다.
struct SeotdaStakeLabel: View {
    let stake: Int

    static func reading(_ stake: Int) -> String {
        "판돈 \(Won.text(stake)), 최대 \(Won.text(StakeRules.maxHold(for: .seotda, stake: stake) ?? 0))"
    }

    var body: some View {
        let first = "판돈 🪙 \(Won.text(stake))"
        let maximum = "최대 🪙 \(Won.text(StakeRules.maxHold(for: .seotda, stake: stake) ?? 0))"
        ViewThatFits(in: .horizontal) {
            Text("\(first) · \(maximum)").fixedSize()
            VStack(alignment: .leading, spacing: 4) {
                Text(first)
                Text(maximum)
            }.lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.reading(stake))
    }
}
