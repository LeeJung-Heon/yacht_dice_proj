import SwiftUI
import RealityKit

struct ArcheryFieldView: View {
    let scene: ArcheryScene
    @State private var updates: EventSubscription?

    var body: some View {
        RealityView { content in
            content.environment = .default
            content.add(scene.root)
            content.add(scene.camera)
            updates = content.subscribe(to: SceneEvents.Update.self) { event in
                scene.updateWind(deltaTime: event.deltaTime)
            }
        }
        .onDisappear { updates?.cancel(); updates = nil }
        .backgroundStyle(.clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(scene.venue.title) 사로와 과녁")
        .accessibilityValue(scene.venue.rawValue)
        .accessibilityIdentifier("archery.field")
    }
}
