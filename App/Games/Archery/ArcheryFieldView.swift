import SwiftUI
import RealityKit

struct ArcheryFieldView: View {
    let scene: ArcheryScene
    var ready = true
    var onReady: () -> Void = {}
    @State private var renderedFrames = 0
    @AccessibilityFocusState private var fieldFocused: Bool
    @State private var updates: EventSubscription?

    var body: some View {
        RealityView { content in
            content.environment = .default
            content.add(scene.root)
            content.add(scene.camera)
            updates = content.subscribe(to: SceneEvents.Update.self) { event in
                scene.updateWind(deltaTime: event.deltaTime)
                if renderedFrames < 3 {
                    renderedFrames += 1
                    if renderedFrames == 3 { onReady() }
                }
            }
        }
        .onDisappear { updates?.cancel(); updates = nil; renderedFrames = 0 }
        .backgroundStyle(.clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(scene.attachedVenue?.title ?? "준비 중") 사로와 과녁")
        .accessibilityValue(scene.attachedVenue?.rawValue ?? "loading")
        .accessibilityIdentifier("archery.field")
        .accessibilityFocused($fieldFocused)
        .onChange(of: ready) { _, value in if value { fieldFocused = true } }
    }
}
