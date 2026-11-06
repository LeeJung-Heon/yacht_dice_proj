import SwiftUI

/// 게임별 금액 칩이다. 참가에 필요한 잔액이 모자라면 선택을 막는다.
struct StakePicker: View {
    static let stakeOptions = StakeRules.stakes
    /// 쓸 수 있는 돈. 아직 모르면 모든 칩을 막는다.
    let available: Int?
    @Binding var selection: Int
    /// 칩의 접근성 식별자 앞부분. 온라인 메뉴는 `online.stake`, 방 만들기는 `create.stake`다.
    var idPrefix = "online.stake"
    var game: GameID = .yacht
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 처음 고르는 판돈. 쓸 수 있는 것 중 10만 원 이하에서 가장 큰 값이다.
    static func defaultStake(available: Int) -> Int? {
        StakeRules.defaultStake(for: .yacht, available: available)
    }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(StakeRules.options(for: game), id: \.self) { amount in
                let short = available.map { StakeRules.minimumBalance(for: game, stake: amount) > $0 } ?? true
                let selected = selection == amount && !short
                Button { selection = amount } label: {
                    VStack(spacing: 2) {
                        if game == .matgo || game == .seotda {
                            HStack(alignment: .top, spacing: 4) {
                                Group {
                                    if game == .seotda { SeotdaStakeLabel(stake: amount) }
                                    else { MatgoStakeLabel(stake: amount) }
                                }.font(.caption.weight(.heavy))
                                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
                            }
                            .padding(8)
                        } else if game == .snakes {
                            HStack(spacing: 4) {
                                Text(Won.text(amount)).font(.subheadline.weight(.heavy)).monospacedDigit()
                                if selected { Image(systemName: "checkmark").font(.caption.bold()).accessibilityHidden(true) }
                            }
                        } else {
                            Text(Won.text(amount)).font(.subheadline.weight(.heavy)).monospacedDigit()
                        }
                        if short, available != nil { Text("잔액 부족").font(.caption2.weight(.semibold)) }
                    }
                    .foregroundStyle(selected ? theme.brassInk : theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(selected ? theme.brass : theme.plate, in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        if game != .matgo && game != .seotda && game != .snakes {
                            RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? theme.brass : theme.paperLine.opacity(0.6), lineWidth: 1.5)
                        }
                    }
                    .opacity(short ? 0.4 : 1)
                }
                .buttonStyle(.plain)
                .disabled(short)
                .accessibilityLabel((game == .seotda ? SeotdaStakeLabel.reading(amount) : game == .matgo ? MatgoStakeLabel.reading(amount) : Won.text(amount)) + (short && available != nil ? ", 잔액 부족" : ""))
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("\(idPrefix).\(amount)")
            }
        }
    }
}
