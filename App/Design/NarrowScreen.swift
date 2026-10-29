import SwiftUI

private struct NarrowScreenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 400pt 미만의 창에서만 작은 화면 보완을 적용한다. 큰 화면의 기존 배치는 유지한다.
    var isNarrowScreen: Bool {
        get { self[NarrowScreenKey.self] }
        set { self[NarrowScreenKey.self] = newValue }
    }
}
