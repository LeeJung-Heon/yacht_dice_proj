import SwiftUI
import GameCore

extension Hand {
    var symbol: String { switch self { case .rock: "✊"; case .paper: "✋"; case .scissors: "✌️" } }
    var title: String { switch self { case .rock: "바위"; case .paper: "보"; case .scissors: "가위" } }
    var identifier: String { switch self { case .rock: "rock"; case .paper: "paper"; case .scissors: "scissors" } }
}

extension OpeningSession {
    var winningSeat: Int? {
        switch phase {
        case .revealed(_, _, let winner): winner
        case .choosing(let winner): winner
        default: nil
        }
    }
    var isHandingOff: Bool { if case .handoff = phase { true } else { false } }
}

private struct OpeningBubble: View {
    let session: OpeningSession
    let seat: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var hand: Hand? { session.revealedHands?[seat] }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.15, paused: reduceMotion || hand != nil)) { timeline in
            let angle = reduceMotion || hand != nil ? 0 : sin(timeline.date.timeIntervalSinceReferenceDate * 4) * 7
            Text(hand?.symbol ?? "?")
                .font(.system(size: 23, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(red: 0.20, green: 0.12, blue: 0.08))
                .frame(width: 40, height: 38)
                .background(Color(red: 0.97, green: 0.94, blue: 0.85), in: RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .bottomTrailing) {
                    UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: 2)
                        .fill(Color(red: 0.97, green: 0.94, blue: 0.85))
                        .frame(width: 10, height: 10).rotationEffect(.degrees(22)).offset(x: -5, y: 3)
                }
                .rotationEffect(.degrees(angle))
                .shadow(color: .black.opacity(0.22), radius: 3, y: 2)
                .accessibilityLabel(hand?.title ?? "가위바위보")
                .accessibilityIdentifier("opening.bubble.\(seat)")
        }
        .allowsHitTesting(false)
    }
}

extension View {
    func openingBubble(_ session: OpeningSession?, seat: Int) -> some View {
        overlay(alignment: .bottomTrailing) {
            if let session, !session.isHandingOff {
                OpeningBubble(session: session, seat: seat).offset(x: -6, y: 18)
            }
        }
    }
}
