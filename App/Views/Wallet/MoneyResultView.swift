import SwiftUI

/// 결과 카드 안의 돈 줄. 판돈 판이면 증감과 잔액 변화를, 판돈이 없거나 지갑이 없으면 아무것도 그리지 않는다.
struct MoneyResultView: View {
    let mode: GameMode
    @Environment(WalletStore.self) private var wallet: WalletStore?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 8) {
            if case .online(let id) = mode, let match = UUID(uuidString: id), let money = wallet?.money(for: match) {
                online(money)
            } else if case .versusBot = mode, let reward = wallet?.lastReward {
                computer(reward)
            }
            MissionResultAwards()
        }
    }

    /// 컴퓨터 대전 보상과 오늘 받은 보상 막대. 상한이 차 0원이면 내일 다시 채워진다고 알린다.
    private func computer(_ reward: BotReward) -> some View {
        VStack(spacing: 6) {
            if reward.paid > 0 {
                Text(Won.signed(reward.paid)).font(.system(.headline, design: .rounded, weight: .heavy)).monospacedDigit()
                    .foregroundStyle(theme.success)
            } else {
                Text("오늘 받을 수 있는 보상을 다 받았다").font(.callout.weight(.semibold)).foregroundStyle(theme.inkSecondary)
            }
            Text("오늘 받은 보상 \(Won.text(reward.today)) / \(Won.text(reward.cap))").font(.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(theme.inkSecondary)
            ProgressView(value: Double(min(reward.today, reward.cap)), total: Double(max(reward.cap, 1)))
                .tint(theme.brass).accessibilityHidden(true)
            if reward.paid == 0 {
                Text("내일 0시에 다시 채워진다").font(.caption2.weight(.medium)).foregroundStyle(theme.inkSecondary)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("result.reward")
    }

    private func online(_ money: MatchMoney) -> some View {
        VStack(spacing: 4) {
            switch money.state {
            case .settled:
                Text(Won.signed(money.amount)).font(.system(.headline, design: .rounded, weight: .heavy)).monospacedDigit()
                    .foregroundStyle(money.amount >= 0 ? theme.success : theme.error)
                if let after = money.balanceAfter {
                    Text("잔액 \(Won.text(after - money.amount)) → \(Won.text(after))").font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(theme.inkSecondary)
                }
            case .refunded:
                Text("판돈을 돌려받았다").font(.callout.weight(.semibold)).foregroundStyle(theme.inkSecondary)
            case .disputed:
                Text("결과가 엇갈려 판돈을 돌려받았다").font(.callout.weight(.semibold)).foregroundStyle(theme.inkSecondary)
            case .pending:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    Text("결과 확인 중").font(.callout.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                }
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("result.money")
    }
}
