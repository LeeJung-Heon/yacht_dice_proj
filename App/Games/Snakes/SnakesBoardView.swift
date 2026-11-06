import SwiftUI
import RealityKit
import GameCore

struct SnakesBoardView: View {
    let playback: SnakesPlayback
    let top: Bool
    @State private var stage: SnakesBoardStage?
    @Environment(\.snakesSceneMetrics) private var metrics

    var body: some View {
        GeometryReader { geometry in
            let aspect = Float(geometry.size.height/max(1,geometry.size.width))
            if let stage {
                RealityView { content in
                    content.environment = .default
                    stage.attach(to: content)
                    stage.observeFrames(in: content,metrics: metrics)
                    stage.setCamera(top: top,aspect: aspect)
                } update: { _ in
                    stage.setCamera(top: top,aspect: aspect)
                    stage.update(model: playback.model,motion: playback.motion)
                }.backgroundStyle(.clear)
            } else { Color.clear }
        }
        .task(id: playback.model.map) {
            if stage?.builder.map != playback.model.map { stage = SnakesBoardStage(map: playback.model.map,seats: playback.model.seats) }
        }
        .accessibilityRepresentation {
            VStack {
                Text(SnakesGuide.title(playback.model.map)).accessibilityLabel("\(SnakesGuide.title(playback.model.map)), 1부터 100칸까지 판")
                    .accessibilityIdentifier("snakes.board")
                ForEach(1...100, id: \.self) { cell in
                    let names = playback.model.seats.filter { !$0.left && $0.cell == cell }.map(\.name)
                    Text("\(cell)칸").accessibilityLabel("\(cell)칸\(names.isEmpty ? "" : ", " + names.joined(separator: "와 "))")
                }
                let map = SnakesMap.of(playback.model.map)
                ForEach(map.ups.keys.sorted(), id: \.self) { from in
                    Text("\(SnakesGuide.upName(map.id)), \(from)칸에서 \(map.ups[from]!)칸")
                }
                ForEach(map.downs.keys.sorted(), id: \.self) { from in
                    Text("\(SnakesGuide.downName(map.id)), \(from)칸에서 \(map.downs[from]!)칸")
                }
            }
        }
    }
}
