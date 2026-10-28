import SwiftUI

/// 방 만들기의 판돈 칩. 쓸 수 있는 돈보다 큰 판돈은 흐리게 막고 "잔액 부족"을 보인다.
struct StakePicker: View {
    static let stakeOptions = [10_000, 50_000, 100_000, 500_000]
    /// 쓸 수 있는 돈. 아직 모르면 모든 칩을 막는다.
    let available: Int?
    @Binding var selection: Int
    /// 칩의 접근성 식별자 앞부분. 온라인 메뉴는 `online.stake`, 방 만들기는 `create.stake`다.
    var idPrefix = "online.stake"
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 처음 고르는 판돈. 쓸 수 있는 것 중 10만 원 이하에서 가장 큰 값이다.
    static func defaultStake(available: Int) -> Int? {
        stakeOptions.filter { $0 <= min(available, 100_000) }.last
    }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Self.stakeOptions, id: \.self) { amount in
                let short = available.map { amount > $0 } ?? true
                let selected = selection == amount && !short
                Button { selection = amount } label: {
                    VStack(spacing: 2) {
                        Text(Won.text(amount)).font(.subheadline.weight(.heavy)).monospacedDigit()
                        if short, available != nil { Text("잔액 부족").font(.caption2.weight(.semibold)) }
                    }
                    .foregroundStyle(selected ? theme.brassInk : theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(selected ? theme.brass : theme.plate, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? theme.brass : theme.paperLine.opacity(0.6), lineWidth: 1.5))
                    .opacity(short ? 0.4 : 1)
                }
                .buttonStyle(.plain)
                .disabled(short)
                .accessibilityLabel(Won.text(amount) + (short && available != nil ? ", 잔액 부족" : ""))
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("\(idPrefix).\(amount)")
            }
        }
    }
}
