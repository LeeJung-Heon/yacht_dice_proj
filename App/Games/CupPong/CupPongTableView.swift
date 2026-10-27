import SwiftUI
import RealityKit

struct CupPongTableView: View {
    let cups: [Bool]
    let owner: String
    let ball: (x: Int, y: Int, height: CGFloat)?
    let vanishing: Int?
    var customization: CupPongCustomizationStore = .shared
    var focusedCup: Int?
    /// 참이면 카메라가 컵으로 부드럽게 다가간다(아까운 슛). 꾸미기 미리보기는 바로 옮긴다.
    var animatesFocus = false
    @State private var scene: CupPongScene?

    var body: some View {
        let _ = customization.revision
        RealityView { content in
            content.environment = .default
            let stage = CupPongScene()
            content.add(stage.root)
            content.add(stage.camera)
            stage.focus(on: focusedCup)
            stage.update(cups: cups, ball: ball, vanishing: vanishing, customization: customization)
            scene = stage
        } update: { _ in
            scene?.focus(on: focusedCup, animated: animatesFocus)
            scene?.update(cups: cups, ball: ball, vanishing: vanishing, customization: customization)
        }
        .backgroundStyle(.clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("3D 컵퐁 테이블, \(owner) \(cups.filter { $0 }.count)개")
        .accessibilityIdentifier("cuppong.table")
    }
}
