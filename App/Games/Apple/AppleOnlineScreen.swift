import SwiftUI

/// 온라인 사과 판 화면. 기기 안 판과 같은 `AppleScreen`을 그리고, 판이 화면에 있는 동안만 시계 연결을 붙인다.
struct AppleOnlineScreen: View {
    let match: AppleOnlineMatch
    let onReturn: () -> Void

    var body: some View {
        AppleScreen(match: match, onReturn: onReturn)
            .clockScreenPresence(match.setOnScreen)
    }
}
