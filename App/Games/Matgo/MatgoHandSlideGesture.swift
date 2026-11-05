import SwiftUI
import UIKit

/// 가로 이동만 시작해 단추 누르기와 큰 글자 화면의 세로 스크롤을 구분한다.
struct MatgoHandSlideGesture: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let began: (CGPoint) -> Void
    let moved: (CGPoint) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        recognizer.isEnabled = enabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        recognizer.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let location = context.converter.localLocation
        if recognizer.state == .began {
            let translation = recognizer.translation(in: recognizer.view)
            began(CGPoint(x: location.x - translation.x, y: location.y - translation.y))
        }
        if [.began, .changed, .ended].contains(recognizer.state) { moved(location) }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}
