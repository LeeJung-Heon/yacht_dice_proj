import SwiftUI
import RealityKit
import GameCore

@MainActor
private final class SnakesDiceController {
    let stage: DiceStage?
    private var plan: DiceStage.RollPlan?
    private var motionID: Int?
    private var shown: Snakes.Dice?

    init() { stage = (try? TrajectoryLibrary.bundled()).map { DiceStage(library: $0,compact: true) } }

    func update(_ playback: SnakesPlayback) {
        guard let stage else { return }
        if let motion = playback.motion, case .rolled(_,let dice) = motion.event {
            if motionID != motion.id {
                motionID = motion.id
                plan = stage.planRoll(values: [dice.a,dice.b],slots: [0,1],direction: .center)
            }
            if let plan { stage.show(plan,progress: motion.progress) }
            shown = dice
        } else if let dice = playback.model.dice, shown != dice {
            stage.showValues([dice.a,dice.b]); shown = dice
        }
    }
}

struct SnakesDiceView: View {
    let playback: SnakesPlayback
    @State private var controller: SnakesDiceController?

    private var dice: Snakes.Dice? { playback.model.dice }
    private var emphasis: CGFloat {
        guard let motion = playback.motion, case .double = motion.event else { return 1 }
        return 1 + 0.08 * CGFloat(sin(motion.progress * .pi))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let controller { RealityView { content in
                content.environment = .default
                controller.stage?.attach(to: content)
                controller.update(playback)
            } update: { _ in controller.update(playback) }
                .backgroundStyle(.clear).scaleEffect(emphasis).accessibilityHidden(true)
            } else { Color.clear }
            Text(dice.map { "\($0.a) + \($0.b) = \($0.sum)" } ?? "— + —").font(.caption2.bold().monospacedDigit())
                .foregroundStyle(SnakesStyle.secondary)
                .accessibilityLabel(dice.map { "\($0.a)와 \($0.b), 합 \($0.sum)" } ?? "아직 굴리지 않음")
                .accessibilityIdentifier("snakes.dice")
        }.task { if controller == nil { controller = SnakesDiceController() } }
    }
}
