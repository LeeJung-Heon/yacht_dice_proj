import CoreGraphics

/// 틀 안에 같은 간격으로 놓인 도형은 안쪽 반지름이 바깥 반지름에서 간격을 뺀 값이어야 곡선이 나란해 간격이 고르다.
enum Concentric {
    static func inner(outer: CGFloat, inset: CGFloat) -> CGFloat { max(0, outer - inset) }
    /// 안쪽 도형이 모서리를 차지할 때 바깥 틀의 반지름.
    static func outer(inner: CGFloat, inset: CGFloat) -> CGFloat { inner + inset }
}

/// 명패의 차례 고리. 명패와 동심이고, 선 전체가 명패 테두리(최대 2.5pt) 안쪽에 1pt 띄워 그려진다.
enum TurnClockMetrics {
    static let cardRadius: CGFloat = 18
    static let borderWidth: CGFloat = 2.5
    static let lineWidth: CGFloat = 3
    static var inset: CGFloat { borderWidth + 1 + lineWidth / 2 }
    static var ringRadius: CGFloat { Concentric.inner(outer: cardRadius, inset: inset) }
}

/// 요트 주사위 칸의 치수. 주사위와 아래 '고정' 표시가 우물 테두리에서 같은 간격(9)으로 떨어져 있고,
/// 둘 다 그 간격만큼 작은 반지름이라 우물·고정 받침·주사위·표시의 곡선이 모두 나란하다.
struct DieChipMetrics: Equatable {
    /// 우물 테두리와 고정 받침 사이.
    let gap: CGFloat = 5
    /// 고정 받침이 주사위 밖으로 나온 폭.
    let platePadding: CGFloat = 4
    let dieRadius: CGFloat = 9
    let captionHeight: CGFloat = 18
    let dieSize: CGFloat

    init(columnWidth: CGFloat, maxDieSize: CGFloat = 48) {
        dieSize = max(24, min(maxDieSize, columnWidth - 2 * (5 + 4)))
    }

    var inset: CGFloat { gap + platePadding }
    var plateRadius: CGFloat { dieRadius + platePadding }
    var wellRadius: CGFloat { plateRadius + gap }
    var wellWidth: CGFloat { dieSize + 2 * inset }
}
