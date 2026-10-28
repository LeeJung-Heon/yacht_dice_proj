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
                VStack(spacing: 8) {
                    Text("🪙 \(Won.text(credited))")
                        .font(.system(.title2, design: .rounded, weight: .heavy).monospacedDigit())
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(theme.brass)
                        .accessibilityIdentifier("tournament.pot")
                        .accessibilityLabel(Won.text(credited))
                    Text(finished ? "받았다" : "상금을 받는다")
                        .font(.callout.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(14)
                .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: ConcentricCards.buttonRadius))
            } else {
                Text("우승자를 기다린다").font(.title2.weight(.heavy))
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
            if !reduceMotion, !finished, let target = anchors["champion"] {
                GeometryReader { geometry in
                    let destination = geometry[target]
                    TournamentCoins(started: started, destination: CGPoint(x: destination.midX, y: destination.midY))
                }
                .allowsHitTesting(false)
            }
        }
        .task(id: "\(presentation.champion ?? -1)-\(presentation.pot)") {
            credited = 0; finished = false; started = Date()
            withAnimation(.easeIn(duration: 0.3)) { appeared = true }
            guard presentation.champion != nil else { return }
            let total = max(0, presentation.pot)
            do {
                if reduceMotion {
                    withAnimation(.easeIn(duration: 0.35)) { credited = total; finished = true }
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
