import SwiftUI
import UIKit

/// 화면 전체에 얹는 겹층. 반응마다 아이메시지 화면 효과처럼 고른 이모지 여러 개가 아래에서 위로 물밀듯이 올라오고,
/// 입력은 그 아래로 지나간다. 상대의 반응이면 가볍게 떨리고, VoiceOver가 켜져 있으면 누가 무엇을 보냈는지 읽어 준다.
struct ReactionOverlay: View {
    let board: ReactionBoard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(board.bursts) { burst in
                if reduceMotion {
                    ReactionFadeView(emoji: burst.emoji)
                } else {
                    ReactionFloodView(burst: burst)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onChange(of: board.bursts.last?.id) { _, _ in
            guard let burst = board.bursts.last, burst.seat == board.remoteSeat else { return }
            Haptics.shared.play(.selection)
            if UIAccessibility.isVoiceOverRunning {
                AccessibilityNotification.Announcement("\(board.remoteName): \(burst.emoji)").post()
            }
        }
    }
}

/// 한 번의 물결. 흐른 시간으로 입자마다 자리를 정해 화면 주사율로 그린다.
private struct ReactionFloodView: View {
    let burst: ReactionBoard.Burst
    private let particles: [ReactionFlood.Particle]
    @State private var start = Date.now

    init(burst: ReactionBoard.Burst) {
        self.burst = burst
        particles = ReactionFlood.particles(seed: ReactionFlood.seed(burst.id))
    }

    var body: some View {
        TimelineView(.animation) { context in
            Canvas { graphics, size in
                let elapsed = context.date.timeIntervalSince(start)
                for particle in particles {
                    guard let place = ReactionFlood.placement(of: particle, at: elapsed, in: size) else { continue }
                    var layer = graphics
                    layer.opacity = place.opacity
                    layer.draw(Text(burst.emoji).font(.system(size: place.size)), at: place.point)
                }
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
        .accessibilityElement()
        .accessibilityIdentifier("reaction.burst")
        .accessibilityLabel(burst.emoji)
    }
}

/// 동작 줄이기에서 쓰는 떠오름. 움직이지 않고 가운데에서 나타났다 사라진다.
private struct ReactionFadeView: View {
    let emoji: String
    @State private var started = false

    var body: some View {
        Text(emoji).font(.system(size: 72))
            .keyframeAnimator(initialValue: 0.0, trigger: started) { content, opacity in
                content.opacity(opacity)
            } keyframes: { _ in
                LinearKeyframe(1, duration: 0.2)
                LinearKeyframe(1, duration: 1.0)
                LinearKeyframe(0, duration: 0.4)
            }
            .onAppear { started = true }
            .accessibilityIdentifier("reaction.burst")
            .accessibilityLabel(emoji)
    }
}

/// 명패 오른쪽 위 모서리의 반응 배지.
private struct ReactionBadge: ViewModifier {
    let emoji: String?
    let seat: Int
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if let emoji {
                    Text(emoji).font(.system(size: 16))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(theme.paper).shadow(color: .black.opacity(0.35), radius: 3, y: 1))
                        .offset(x: 6, y: -10)
                        .transition(.scale.combined(with: .opacity))
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("reaction.badge.\(seat)")
                        .accessibilityLabel("반응 \(emoji)")
                }
            }
            .animation(.spring(duration: 0.3), value: emoji)
    }
}

extension View {
    /// 명패에 그 좌석의 마지막 반응을 배지로 붙인다. nil이면 아무것도 그리지 않는다.
    func reactionBadge(_ emoji: String?, seat: Int) -> some View {
        modifier(ReactionBadge(emoji: emoji, seat: seat))
    }
}
