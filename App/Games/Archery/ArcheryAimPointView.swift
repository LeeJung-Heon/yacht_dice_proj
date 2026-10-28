import SwiftUI

/// 시각에 따라 움직이는 점만 갱신해 명패와 3D 들판을 다시 만들지 않는다.
struct ArcheryAimPointView: View {
    let aim: ArcheryAimSession
    let seed: UInt32
    let turn: Int
    let scene: ArcheryScene
    let size: CGSize
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05)) { _ in
            if let point = point() {
                ZStack {
                    Circle().stroke(Color.black.opacity(0.7), lineWidth: 6)
                    Circle().stroke(theme.ivory, lineWidth: 3)
                    Circle().fill(theme.brass).frame(width: 4, height: 4)
                }
                .frame(width: 16, height: 16)
                .position(x: min(max(point.x, 12), size.width - 12),
                          y: min(max(point.y, 12), size.height - 12))
                .accessibilityElement(children: .ignore).accessibilityLabel("조준점")
                .accessibilityIdentifier("archery.aimpoint")
            }
        }
        .allowsHitTesting(false)
    }

    private func point() -> CGPoint? {
        let prediction = aim.prediction(seed: seed, turn: turn, time: ProcessInfo.processInfo.systemUptime)
        return scene.predictionPoint(impact: prediction.impact, ground: prediction.ground, in: size)
    }
}
