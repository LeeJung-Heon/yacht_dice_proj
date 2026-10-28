import SwiftUI

struct TournamentDrawView: View {
    let presentation: TournamentPresentation
    let onFinished: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.tournamentReduceMotionOverride) private var previewReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || previewReduceMotion }
    @State private var revealed = 0
    @State private var outlet: Int?
    @State private var landing = false
    @State private var started = Date()

    var body: some View {
        VStack(spacing: 24) {
            Circle()
                .fill(LobbyPalette.well.gradient)
                .overlay {
                    Circle().fill(LobbyPalette.field.opacity(0.5)).padding(10)
                }
                .frame(width: 224, height: 224)
                .overlay(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 18).fill(LobbyPalette.fieldDeep)
                        .frame(width: 78, height: 32).offset(y: 14)
                }
                .anchorPreference(key: TournamentSlotAnchors.self, value: .bounds) { ["drum": $0] }
                .accessibilityLabel("대진 추첨통")
            TournamentBracketView(presentation: presentation, revealedSlots: revealed)
        }
        .overlayPreferenceValue(TournamentSlotAnchors.self) { anchors in
            GeometryReader { geometry in
                if let drumAnchor = anchors["drum"] {
                    let drum = geometry[drumAnchor]
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || revealed == 4)) { time in
                        ForEach(Array(presentation.bracket.enumerated()), id: \.offset) { index, id in
                            if index >= revealed, let player = presentation.player(id) {
                                let frame = anchors["slot.\(index)"].map { geometry[$0] } ?? drum
                                ball(player)
                                    .scaleEffect(outlet == index && landing ? 0.6 : 1)
                                    .rotationEffect(.degrees(reduceMotion ? 0 : outlet == index ? (landing ? 360 : 180) : sin(time.date.timeIntervalSince(started) * 2 + Double(index)) * 18))
                                    .position(position(index, drum: drum, slot: frame, time: time.date))
                                    .opacity(reduceMotion && outlet == index ? 0 : 1)
                                    .accessibilityIdentifier("tournament.ball.\(id)")
                            }
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
        .task(id: presentation.bracket) {
            revealed = 0; outlet = nil; landing = false; started = Date()
            do {
                try await Task.sleep(for: .milliseconds(reduceMotion ? 450 : 2500))
                for slot in 0..<min(4, presentation.bracket.count) {
                    try Task.checkCancellation()
                    withAnimation(reduceMotion ? .easeOut(duration: 0.25) : .easeInOut(duration: 0.55)) {
                        outlet = slot; landing = false
                    }
                    try await Task.sleep(for: .milliseconds(reduceMotion ? 300 : 600))
                    if !reduceMotion {
                        withAnimation(.smooth(duration: 0.65)) { landing = true }
                        try await Task.sleep(for: .milliseconds(700))
                    }
                    withAnimation(.easeIn(duration: 0.2)) { revealed = slot + 1 }
                }
                try Task.checkCancellation()
                onFinished()
            } catch { }
        }
    }

    private func position(_ index: Int, drum: CGRect, slot: CGRect, time: Date) -> CGPoint {
        if outlet == index, !reduceMotion {
            return landing ? CGPoint(x: slot.midX, y: slot.midY) : CGPoint(x: drum.midX, y: drum.maxY + 25)
        }
        let phase = Double(index) * .pi / 2
        let t = reduceMotion ? 0 : time.timeIntervalSince(started)
        // 네 공의 간격을 유지하면서 각각 흔들린다. 이름을 가리지 않고 추첨통 안에서만 튄다.
        let angle = t * 2.9 + phase + 0.12 * sin(t * 3.1 + phase)
        let radius = 62 + 4 * sin(t * 4.1 + phase)
        return CGPoint(x: drum.midX + cos(angle) * radius,
                       y: drum.midY + sin(angle) * radius)
    }

    private func ball(_ player: TournamentPlayer) -> some View {
        VStack(spacing: 2) {
            AvatarView(style: player.avatarStyle, photo: nil, size: 22)
            Text(player.name.replacingOccurrences(of: "#", with: "\n#").replacingOccurrences(of: " (", with: "\n("))
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(theme.brassInk)
        .frame(width: 76, height: 76)
        .background(theme.ivory.gradient, in: Circle())
        .overlay { if player.isMe { Circle().strokeBorder(theme.brass, lineWidth: 4) } }
        .shadow(color: .black.opacity(0.3), radius: 4, y: 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(player.name + (player.isMe ? ", 내 공" : ""))
    }
}
