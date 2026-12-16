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
            guard let burst = board.bursts.last, let name = board.name(for: burst.seat) else { return }
            Haptics.shared.play(.selection)
            if UIAccessibility.isVoiceOverRunning {
                AccessibilityNotification.Announcement("\(name): \(burst.emoji)").post()
            }
        }
    }
}

/// 한 번의 물결. 입자마다 코어 애니메이션 층 하나에 키프레임을 실어 렌더 서버가 움직이게 하므로,
/// 오르는 동안 메인 스레드가 프레임마다 이모지를 다시 그리지 않는다. 이모지 그림은 그림자를 구워 한 번만 만든다.
private struct ReactionFloodView: View {
    let burst: ReactionBoard.Burst

    var body: some View {
        FloodLayers(burst: burst)
            .accessibilityElement()
            .accessibilityIdentifier("reaction.burst")
            .accessibilityLabel(burst.emoji)
    }
}

private struct FloodLayers: UIViewRepresentable {
    let burst: ReactionBoard.Burst

    func makeUIView(context: Context) -> FloodLayerView {
        FloodLayerView(emoji: burst.emoji, particles: ReactionFlood.particles(seed: ReactionFlood.seed(burst.id)))
    }

    func updateUIView(_ view: FloodLayerView, context: Context) {}
}

final class FloodLayerView: UIView {
    /// 키프레임 칸 수. 흔들림이 매끄럽게 보이는 만큼이며, 칸 사이는 코어 애니메이션이 곡선으로 잇는다.
    private static let steps = 24
    /// 이모지 그림을 만드는 글자 크기. 가장 큰 입자(74pt의 1.1배)보다 커서 늘려 흐려지지 않는다.
    private static let renderSize: CGFloat = 84

    private let emoji: String
    private let particles: [ReactionFlood.Particle]
    private var started = false

    init(emoji: String, particles: [ReactionFlood.Particle]) {
        self.emoji = emoji
        self.particles = particles
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("코드로만 만든다") }

    /// 크기가 정해진 첫 배치에서 한 번 층을 깔고 애니메이션을 건다.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard !started, bounds.width > 0, bounds.height > 0 else { return }
        started = true
        let sprite = Self.sprite(of: emoji)
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        for particle in particles {
            let frames = ReactionFlood.keyframes(of: particle, in: bounds.size, steps: Self.steps)
            let ratio = particle.size / Self.renderSize
            let item = CALayer()
            item.contents = sprite.cgImage
            item.contentsScale = sprite.scale
            item.bounds = CGRect(x: 0, y: 0, width: sprite.size.width * ratio, height: sprite.size.height * ratio)
            item.position = frames.points[0]
            // 애니메이션이 끝나면 모델 값이 보이므로 처음부터 투명하게 둔다.
            item.opacity = 0
            let keyTimes = frames.times.map { NSNumber(value: $0) }
            let position = CAKeyframeAnimation(keyPath: "position")
            position.values = frames.points.map { NSValue(cgPoint: $0) }
            position.calculationMode = .cubic
            let opacity = CAKeyframeAnimation(keyPath: "opacity")
            opacity.values = frames.opacities
            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = frames.scales
            for animation in [position, opacity, scale] { animation.keyTimes = keyTimes }
            let rise = CAAnimationGroup()
            rise.animations = [position, opacity, scale]
            rise.duration = particle.duration
            rise.beginTime = now + particle.delay
            rise.fillMode = .backwards
            item.add(rise, forKey: "rise")
            layer.addSublayer(item)
        }
    }

    /// 그림자를 구운 이모지 그림. 둘레에 그림자가 번질 여백을 둔다.
    private static func sprite(of emoji: String) -> UIImage {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 6
        shadow.shadowOffset = CGSize(width: 0, height: 3)
        let text = NSAttributedString(string: emoji, attributes: [.font: UIFont.systemFont(ofSize: renderSize), .shadow: shadow])
        let glyph = text.size()
        let inset: CGFloat = 12
        let size = CGSize(width: ceil(glyph.width) + inset * 2, height: ceil(glyph.height) + inset * 2)
        return UIGraphicsImageRenderer(size: size).image { _ in text.draw(at: CGPoint(x: inset, y: inset)) }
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
    let lift: CGFloat
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if let emoji {
                    Text(emoji).font(.system(size: 16))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(theme.paper).shadow(color: .black.opacity(0.35), radius: 3, y: 1))
                        .offset(x: 6, y: -lift)
                        .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("reaction.badge.\(seat)")
                        .accessibilityLabel("반응 \(emoji)")
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.3), value: emoji)
    }
}

extension View {
    /// 명패에 그 좌석의 마지막 반응을 배지로 붙인다. nil이면 아무것도 그리지 않는다.
    func reactionBadge(_ emoji: String?, seat: Int, lift: CGFloat = 10) -> some View {
        modifier(ReactionBadge(emoji: emoji, seat: seat, lift: lift))
    }
}
