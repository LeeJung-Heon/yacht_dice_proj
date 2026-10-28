import SwiftUI

/// 방 코드를 넣은 뒤 들어가기 전에 방장·게임·판돈을 보이는 확인 카드. 쓸 수 있는 돈이 판돈보다 적으면 참가가 막힌다.
struct JoinConfirmCard: View {
    let peek: RoomPeek
    let available: Int?
    let busy: Bool
    let onAccept: () -> Void
    let onCancel: () -> Void
    @Environment(\.theme) private var theme

    private var short: Bool { peek.stake.map { $0 > (available ?? 0) } ?? false }
    private var gameTitle: String { GameID(rawValue: peek.game)?.title ?? peek.game }
    private var summary: String {
        var parts = ["\(peek.hostName) 님의 방", "게임 \(gameTitle)"]
        if let stake = peek.stake {
            parts += ["판돈 \(Won.text(stake))", "이기면 \(Won.signed(stake)), 지면 \(Won.signed(-stake))"]
            if short { parts.append("쓸 수 있는 돈이 판돈보다 적다") }
        } else {
            parts.append("판돈 없음")
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(peek.hostName) 님의 방").font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                line("게임", gameTitle)
                line("판돈", peek.stake.map(Won.text) ?? "판돈 없음")
                if let stake = peek.stake {
                    Text(short ? "쓸 수 있는 돈이 판돈보다 적다" : "이기면 \(Won.signed(stake)), 지면 \(Won.signed(-stake))이다.")
                        .font(.caption.weight(.medium)).foregroundStyle(short ? theme.error : theme.inkSecondary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary)
            .accessibilityIdentifier("online.joinConfirm")
            Button(action: onAccept) {
                Text("참가하기").frame(maxWidth: .infinity).brassButton(prominent: true)
            }
            .buttonStyle(.plain)
            .disabled(short || busy)
            .accessibilityIdentifier("online.joinConfirm.accept")
            Button(action: onCancel) {
                Text("돌아가기").frame(maxWidth: .infinity).brassButton(prominent: false)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("online.joinConfirm.cancel")
        }
        // 참가하기·돌아가기 단추가 아래 모서리를 차지한다.
        .paperCard(ConcentricCards.button(inset: 14))
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(theme.inkSecondary)
            Spacer(minLength: 8)
            Text(value).font(.subheadline.weight(.heavy)).foregroundStyle(theme.brass)
        }
    }
}
