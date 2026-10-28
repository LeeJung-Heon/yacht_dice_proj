import Foundation

/// 손잡이는 고정하고, 손가락에서 손잡이를 지나는 화살에 림을 수직으로 둔다.
struct ArcheryBowGeometry {
    let handle: CGPoint
    let nock: CGPoint
    let tip: CGPoint
    let limbStart: CGPoint
    let limbEnd: CGPoint
    let controlStart: CGPoint
    let controlEnd: CGPoint
    let direction: CGVector

    init(anchor: CGPoint, pull: CGSize, scale: CGFloat) {
        handle = anchor
        let length = hypot(pull.width, pull.height)
        let forward = length > 0.1 ? CGVector(dx: -pull.width / length, dy: -pull.height / length) : CGVector(dx: 0, dy: -1)
        direction = forward
        let side = CGVector(dx: -forward.dy, dy: forward.dx)
        let tension = min(1, length / 150)
        func point(_ across: CGFloat, _ along: CGFloat) -> CGPoint {
            CGPoint(x: anchor.x + (side.dx * across + forward.dx * along) * scale,
                    y: anchor.y + (side.dy * across + forward.dy * along) * scale)
        }
        nock = CGPoint(x: anchor.x + pull.width * scale, y: anchor.y + pull.height * scale)
        tip = point(0, 32)
        limbStart = point(-66, 12 - 32 * tension)
        limbEnd = point(66, 12 - 32 * tension)
        controlStart = point(-32, 38 + 6 * tension)
        controlEnd = point(32, 38 + 6 * tension)
    }
}
