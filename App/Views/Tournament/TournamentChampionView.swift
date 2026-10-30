import SwiftUI

struct TournamentChampionView: View {
    let presentation: TournamentPresentation
    let onDone: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.tournamentReduceMotionOverride) private var previewReduceMotion
    @State private var credited = 0
    @State private var appeared = false
    @State private var finished = false
    @State private var started = Date()
    private var reduceMotion: Bool { systemReduceMotion || previewReduceMotion }

    var body: some View {
        VStack(spacing: typeSize.isAccessibilitySize ? 16 : 22) {
            if let winner = presentation.player(presentation.champion) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: typeSize.isAccessibilitySize ? 28 : 40, weight: .bold)).foregroundStyle(theme.brass)
                    .accessibilityHidden(true)
                AvatarView(style: winner.avatarStyle, photo: nil, size: typeSize.isAccessibilitySize ? 80 : 112)
                    .padding(12)
                    .background(theme.brass.opacity(0.18), in: Circle())
                    .anchorPreference(key: TournamentSlotAnchors.self, value: .bounds) { ["champion": $0] }
                VStack(spacing: 8) {
                    if winner.isMe {
                        Text("우승했다").font(.system(.title, design: .rounded, weight: .heavy))
                        Text(winner.name).font(.headline.weight(.bold)).foregroundStyle(theme.inkSecondary)
                    } else if typeSize.isAccessibilitySize {
                        Text(winner.name.replacingOccurrences(of: "#", with: "\n#"))
                            .font(.system(.title2, design: .rounded, weight: .heavy))
                        Text("우승").font(.system(.title, design: .rounded, weight: .heavy))
                    } else {
                        Text("\(winner.name) 우승").font(.system(.title, design: .rounded, weight: .heavy))
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("tournament.champion")
                .accessibilityLabel("우승, \(winner.name)")
                .accessibilityValue(winner.isMe ? "우승했다" : "\(winner.name) 우승")
            } else {
                Text(presentation.money == nil ? "우승자를 기다린다" : "토너먼트 결과")
                    .font(.title2.weight(.heavy))
            }
            if presentation.player(presentation.champion) != nil || presentation.money != nil {
                moneySummary
            }
            Button(action: onDone) {
                Text("대기실로").frame(maxWidth: .infinity).brassButton()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tournament.continue")
        }
        .foregroundStyle(theme.ink)
        .padding(16)
        .background(LobbyPalette.card, in: RoundedRectangle(cornerRadius: ConcentricCards.button(inset: 16).outerRadius))
        .opacity(appeared ? 1 : 0)
        .overlayPreferenceValue(TournamentSlotAnchors.self) { anchors in
            if animatesPrize, !reduceMotion, !finished, let target = anchors["champion"] {
                GeometryReader { geometry in
                    let destination = geometry[target]
                    TournamentCoins(started: started, destination: CGPoint(x: destination.midX, y: destination.midY))
                }
                .allowsHitTesting(false)
            }
        }
        .task(id: presentation) {
            credited = 0; finished = false; started = Date()
            withAnimation(.easeIn(duration: 0.3)) { appeared = true }
            guard animatesPrize, case .won(let amount) = presentation.moneyState else {
                finished = true
                return
            }
            let total = max(0, amount)
            do {
                if reduceMotion {
                    credited = total; finished = true
                } else {
                    for step in 1...60 {
                        try await Task.sleep(for: .milliseconds(40))
                        let progress = 1 - pow(1 - Double(step) / 60, 3)
                        credited = min(total, Int(Double(total) * progress))
                    }
                    credited = total; finished = true
                }
            } catch { }
        }
    }

    private var animatesPrize: Bool {
        guard case .won = presentation.moneyState else { return false }
        return presentation.player(presentation.champion) != nil
    }

    @ViewBuilder private var moneySummary: some View {
        if presentation.moneyState != .none {
            VStack(spacing: 8) {
                switch presentation.moneyState {
                case .won:
                    moneyAmount(credited)
                    moneyNote(finished ? "받았다" : "상금을 받는다")
                case .paidTo(let name, let amount, let isMe):
                    moneyNote("컴퓨터가 우승했다. 결승에서 진 \(isMe ? "내가" : "\(name)이") 상금을 받았다")
                        // 긴 정산 설명은 AX1까지 키워 우승자·금액·복귀 단추를 함께 읽게 한다.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    moneyAmount(amount)
                case .refunded(let reason, let amount):
                    moneyNote(refundNote(reason))
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    moneyAmount(amount)
                case .pending:
                    Text("결과를 확인하고 있다")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(theme.inkSecondary)
                        .accessibilityIdentifier("tournament.pot")
                case .none:
                    EmptyView()
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: ConcentricCards.buttonRadius))
        }
    }

    private func moneyAmount(_ amount: Int) -> some View {
        Text("🪙 \(Won.text(max(0, amount)))")
            .font(.system(.title2, design: .rounded, weight: .heavy).monospacedDigit())
            .foregroundStyle(theme.brass)
            .accessibilityIdentifier("tournament.pot")
            .accessibilityLabel(Won.text(max(0, amount)))
    }

    private func refundNote(_ reason: TournamentPresentation.MoneyState.RefundReason) -> String {
        switch reason {
        case .void: "무효가 된 토너먼트다. 판돈을 모두 돌려받았다"
        case .dispute: "결과가 맞지 않아 판돈을 돌려받았다. 관리자가 확인한다"
        case .tie: "사람이 모두 같은 단계에서 떨어져 판돈을 모두 돌려받았다"
        }
    }

    private func moneyNote(_ note: String) -> some View {
        Text(note)
            .font(.callout.weight(.semibold))
            .foregroundStyle(theme.inkSecondary)
            .accessibilityIdentifier("tournament.money.note")
    }
}

/// 연출 동안만 그리는 작은 동전. 화면 위에서 내려와 우승자 아바타로 모인다.
private struct TournamentCoins: View {
    let started: Date
    let destination: CGPoint

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { time in
            Canvas { context, size in
                let elapsed = time.date.timeIntervalSince(started)
                for index in 0..<22 {
                    let progress = (elapsed - Double(index) * 0.035) / 1.55
                    guard progress >= 0, progress < 1 else { continue }
                    let originX = size.width * CGFloat((Double(index) * 0.618).truncatingRemainder(dividingBy: 1))
                    let originY = CGFloat(-24 - (index % 4) * 20)
                    let converge = progress * progress
                    let point = CGPoint(x: originX + (destination.x - originX) * converge,
                                        y: originY + (destination.y - originY) * converge)
                    var coin = context
                    coin.opacity = min(1, (1 - progress) * 5)
                    coin.translateBy(x: point.x, y: point.y)
                    coin.rotate(by: .radians(progress * .pi * 3 + Double(index)))
                    coin.draw(Text("🪙").font(.system(size: CGFloat(18 + index % 3 * 4))), at: .zero)
                }
            }
        }
        .accessibilityElement()
        .accessibilityIdentifier("tournament.coins")
        .accessibilityLabel("동전을 받는다")
    }
}
