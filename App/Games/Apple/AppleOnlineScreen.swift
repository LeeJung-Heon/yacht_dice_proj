import SwiftUI
import GameCore

/// 온라인 사과 판 화면. 판이 화면에 있는 동안만 시계 연결을 붙인다.
struct AppleOnlineScreen: View {
    let match: AppleOnlineMatch
    let onReturn: () -> Void

    var body: some View {
        ZStack {
            FeltBackground().accessibilityHidden(true)
            Button("나가기", action: onReturn).accessibilityIdentifier("apple.exit")
        }
        .clockScreenPresence(match.setOnScreen)
    }
}
