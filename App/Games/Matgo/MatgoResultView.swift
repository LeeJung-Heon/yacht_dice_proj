import SwiftUI

struct MatgoResultView: View {
    let result: MatgoTableModel.Result
    let winnerName: String
    let winnerGoCount: Int
    let onAgain: () -> Void
    let onLeave: () -> Void
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        MatgoModal {
            VStack(spacing: 20) {
                Label(winnerName, systemImage: "crown.fill").font(.title2.bold())
                    .accessibilityLabel("\(winnerName) 승리").accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("matgo.result.winner").accessibilityFocused($focused)
                if let money = result.money {
                    Text("🪙 \(money > 0 ? "+" : money < 0 ? "−" : "")\(MatgoStyle.money(money))")
                        .font(.largeTitle.bold()).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(money < 0 ? Theme.felt.error : Theme.felt.success)
                        .accessibilityLabel("\(money < 0 ? "잃은 돈" : "받은 돈") \(MatgoStyle.money(money))")
                        .accessibilityIdentifier("matgo.result.money")
                }
                Text("\(result.points)점 ×\(result.totalMultiplier)").font(.title.bold())
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("matgo.result.points")
                VStack(spacing: 8) {
                    if result.isChongtong { badge("총통") }
                    ForEach(Array(result.multipliers.enumerated()), id: \.offset) { index, multiplier in
                        badge(name(multiplier)).accessibilityIdentifier("matgo.result.multiplier.\(index)")
                    }
                }
                MissionResultAwards()
                VStack(spacing: 10) {
                    MatgoButton(title: "다시 하기", id: "matgo.result.again", prominent: true, action: onAgain)
                    MatgoButton(title: "나가기", id: "matgo.result.leave", action: onLeave)
                }
            }
        }
        .onAppear { focused = true }
    }

    private func badge(_ title: String) -> some View {
        Text(title).font(.body.bold()).padding(.horizontal, 14).padding(.vertical, 8)
            .background(Theme.felt.raised, in: RoundedRectangle(cornerRadius: 14))
    }

    private func name(_ multiplier: MatgoTableModel.Result.Multiplier) -> String {
        switch multiplier {
        case .piBak: "피박 ×2"
        case .gwangBak: "광박 ×2"
        case .meongTta: "멍따 ×2"
        case .shake: "흔들기 ×2"
        case .bomb: "폭탄 ×2"
        case .goBak: "고박 ×2"
        case .nagari: "나가리 ×\(result.nagariFactor)"
        case .go: (winnerGoCount > 0 ? "\(winnerGoCount)고" : "고") + " ×\(result.goFactor)"
        }
    }
}

struct MatgoLeaveView: View {
    let stay: () -> Void
    let leave: () -> Void
    var leavePenalty: Int? = nil
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        MatgoModal {
            VStack(spacing: 16) {
                if let leavePenalty {
                    Text("−🪙 \(Won.text(leavePenalty))").font(.largeTitle.bold())
                        .foregroundStyle(MatgoStyle.theme.error)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("잃을 돈 \(Won.text(leavePenalty))")
                        .accessibilityIdentifier("matgo.leave.warning").accessibilityFocused($focused)
                } else {
                    // 컴퓨터 대전은 다른 게임처럼 판이 저장되어 메뉴의 이어하기로 돌아온다.
                    Label("나가기", systemImage: "pause.circle.fill").font(.title.bold())
                        .foregroundStyle(MatgoStyle.theme.brass)
                        .accessibilityLabel("나가도 메뉴에서 이어 할 수 있다").accessibilityIdentifier("matgo.leave.warning")
                        .accessibilityFocused($focused)
                }
                MatgoButton(title: "계속", id: "matgo.leave.stay", prominent: true, action: stay)
                MatgoButton(title: "나가기", id: "matgo.leave.confirm", action: leave)
            }
        }
        .accessibilityAction(.escape, stay)
        .onAppear { focused = true }
    }
}
