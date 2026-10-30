import SwiftUI

/// 맞고의 점당 금액과 한 판 최대 금액을 같은 순서로 보이고 읽는다.
struct MatgoStakeLabel: View {
    let stake: Int

    static func reading(_ stake: Int) -> String {
        "점당 \(Won.text(stake)), 최대 \(Won.text(StakeRules.maxHold(for: .matgo, stake: stake) ?? 0))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("점당 🪙 \(Won.text(stake))")
            if let maximum = StakeRules.maxHold(for: .matgo, stake: stake) {
                Text("최대 🪙 \(Won.text(maximum))")
            }
        }
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.reading(stake))
    }
}
