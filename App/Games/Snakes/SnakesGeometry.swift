import Foundation
import GameCore
import simd

/// 칸·길의 주소는 엔진에서 읽고, 높이와 곡선만 시안에서 가져온다.
enum SnakesGeometry {
    static func height(_ map: Snakes.MapID) -> Float {
        switch map { case .gym, .workshop: 0.075; case .ice: 0.105; case .pool: 0.055; case .moon: 0.05 }
    }

    static func point(_ cell: Int, map: Snakes.MapID) -> SIMD3<Float> {
        let grid = Snakes.grid(max(1, min(100, cell)))
        return [Float(grid.column) - 4.5, 0.15 + Float(grid.row) * height(map), 4.5 - Float(grid.row)]
    }

    static func offsets(_ count: Int) -> [SIMD3<Float>] {
        switch count {
        case 2: [[-0.21, 0, 0], [0.21, 0, 0]]
        case 3: [[0, 0, -0.22], [-0.22, 0, 0.17], [0.22, 0, 0.17]]
        case 4: [[-0.21, 0, -0.21], [0.21, 0, -0.21], [-0.21, 0, 0.21], [0.21, 0, 0.21]]
        default: [.zero]
        }
    }

    static func tokenPoint(seat: Int, cells: [Int: Int], map: Snakes.MapID) -> SIMD3<Float> {
        let cell = cells[seat] ?? 1
        let group = cells.keys.filter { cells[$0] == cell }.sorted()
        return point(cell, map: map) + offsets(group.count)[group.firstIndex(of: seat) ?? 0] + [0, 0.035, 0]
    }

    static func route(from: Int, to: Int, map: Snakes.MapID, up: Bool) -> SnakesCurve {
        let start = point(from, map: map) + [0.13, 0.13, 0]
        let end = point(to, map: map) + [0.13, 0.13, 0]
        let v = end - start, side = simd_normalize(SIMD3(-v.z, 0, v.x))
        let keys = (up ? SnakesMap.of(map).ups : SnakesMap.of(map).downs).keys.sorted()
        let odd = (keys.firstIndex(of: from) ?? 0).isMultiple(of: 2)
        let points = up
            ? [start, simd_mix(start, end, SIMD3(repeating: 0.27)) + [0, 0.45, 0], simd_mix(start, end, SIMD3(repeating: 0.7)) + [0, 0.6, 0], end]
            : [start, start + v * 0.3 + side * (odd ? -0.28 : 0.28) + [0, 0.14, 0], start + v * 0.68 + side * (odd ? 0.22 : -0.22), end]
        return SnakesCurve(points: points)
    }
}

/// three.js의 기본 centripetal Catmull–Rom 곡선과 같은 매듭을 사용한다.
struct SnakesCurve {
    let points: [SIMD3<Float>]

    func point(_ progress: Float) -> SIMD3<Float> {
        let p = max(0, min(1, progress)) * Float(points.count - 1)
        let i = min(points.count - 2, Int(p)), u = p - Float(i)
        let b = points[i], c = points[i + 1]
        let a = i == 0 ? b * 2 - c : points[i - 1]
        let d = i + 2 == points.count ? c * 2 - b : points[i + 2]
        let dt0 = max(0.0001, pow(simd_length_squared(b - a), 0.25))
        let dt1 = max(0.0001, pow(simd_length_squared(c - b), 0.25))
        let dt2 = max(0.0001, pow(simd_length_squared(d - c), 0.25))
        let m1 = ((b - a) / dt0 - (c - a) / (dt0 + dt1) + (c - b) / dt1) * dt1
        let m2 = ((c - b) / dt1 - (d - b) / (dt1 + dt2) + (d - c) / dt2) * dt1
        let u2 = u * u, u3 = u2 * u
        return b * (2 * u3 - 3 * u2 + 1) + m1 * (u3 - 2 * u2 + u) + c * (-2 * u3 + 3 * u2) + m2 * (u3 - u2)
    }

    func tangent(_ u: Float) -> SIMD3<Float> { simd_normalize(point(min(1, u + 0.001)) - point(max(0, u - 0.001))) }
}
