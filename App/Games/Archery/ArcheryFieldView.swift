import SwiftUI
import RealityKit

struct ArcheryFieldView: View {
    let scene: ArcheryScene

    var body: some View {
        RealityView { content in
            content.environment = .default
            content.add(scene.root)
            content.add(scene.camera)
        }
        .backgroundStyle(.clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("저녁 들판과 과녁")
        .accessibilityIdentifier("archery.field")
    }
}
