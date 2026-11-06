import simd

/// 뱀주사위 판을 보는 카메라의 사람 조작: 핀치 확대(1–3배), 두 손가락 회전(판 가운데를 축으로), 확대한 판의 이동.
/// 기본 자세는 시안의 카메라(비스듬히 `(9.5, 18, 22)` → `(0, 0.4, 0)`, 위에서 `(0, 28, 0.01)`)다.
struct SnakesBoardCamera: Equatable {
    static let zoomRange: ClosedRange<Float> = 1...3
    /// 판 칸이 놓인 범위(가운데에서 ±4.5).
    static let panLimit: Float = 4.5

    private(set) var zoom: Float = 1
    /// 판 가운데를 축으로 돌린 각(라디안).
    var yaw: Float = 0
    /// 보는 곳의 판 위 자리(x, z).
    private(set) var pan: SIMD2<Float> = .zero

    var isDefault: Bool { zoom == 1 && yaw == 0 && pan == .zero }

    mutating func setZoom(_ value: Float) { zoom = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, value)) }

    mutating func reset() { self = SnakesBoardCamera() }

    /// 정투영 렌즈의 가로 반폭과 눈·보는 곳.
    func pose(top: Bool, aspect: Float) -> (scale: Float, eye: SIMD3<Float>, target: SIMD3<Float>) {
        // RealityKit의 scale은 반폭이므로 시안의 가로 시야 16.6을 절반으로 넣는다.
        let base = max(top ? 6.65 : 8.3, (top ? 7.1 : 6.5) / max(0.1, aspect))
        let target = SIMD3<Float>(pan.x, 0.4, pan.y)
        return (base / zoom, target + simd_quatf(angle: yaw, axis: [0, 1, 0]).act(offset(top: top)), target)
    }

    /// `start` 자세에서 손가락이 화면에서 `screen`(점)만큼 움직였을 때의 이동. 판이 손가락을 따라오므로 보는 곳은 반대로 가고,
    /// 판 범위 밖으로는 나가지 않는다.
    mutating func pan(from start: SnakesBoardCamera, screen: SIMD2<Float>, viewWidth: Float, top: Bool, aspect: Float) {
        let pose = start.pose(top: top, aspect: aspect)
        let perPoint = 2 * pose.scale / max(1, viewWidth)
        var forward = SIMD2<Float>(pose.target.x - pose.eye.x, pose.target.z - pose.eye.z)
        forward = simd_length(forward) > 0 ? simd_normalize(forward) : [0, -1]
        let right = SIMD2<Float>(-forward.y, forward.x)
        let moved = start.pan - right * screen.x * perPoint + forward * screen.y * perPoint
        pan = simd_clamp(moved, SIMD2(repeating: -Self.panLimit), SIMD2(repeating: Self.panLimit))
    }

    private func offset(top: Bool) -> SIMD3<Float> { top ? [0, 27.6, 0.01] : [9.5, 17.6, 22] }
}
