import Foundation

/// 맵 하나의 오르는 길·내려가는 길과 특수 칸. 값은 3D 시안 `themes-3d/data.js` 그대로다.
public struct SnakesMap: Equatable, Sendable {
    public let id: Snakes.MapID
    public let ups: [Int: Int]
    public let downs: [Int: Int]
    /// 얼음 골짜기의 빙판(이어진 칸들).
    public let iceRuns: [[Int]]
    /// 물놀이장의 물 구역.
    public let water: [ClosedRange<Int>]
    /// 황동 공방의 컨베이어 칸.
    public let conveyors: Set<Int>
    /// 달빛 분화구의 분화구 칸.
    public let craters: Set<Int>

    public static func of(_ id: Snakes.MapID) -> SnakesMap {
        switch id {
        case .gym:
            SnakesMap(id: id, ups: [6: 27, 12: 35, 42: 65, 54: 74, 72: 94], downs: [30: 9, 39: 18, 67: 48, 80: 57, 96: 76],
                      iceRuns: [], water: [], conveyors: [], craters: [])
        case .ice:
            SnakesMap(id: id, ups: [7: 25, 16: 38, 43: 64, 52: 73, 75: 97], downs: [29: 10, 40: 19, 62: 45, 79: 59, 95: 77],
                      iceRuns: [[27, 28, 29], [53, 54], [84, 85, 86]], water: [], conveyors: [], craters: [])
        case .pool:
            SnakesMap(id: id, ups: [8: 26, 14: 36, 44: 63, 55: 78, 71: 92], downs: [28: 5, 37: 17, 66: 46, 82: 60, 98: 75],
                      iceRuns: [], water: [21...40, 61...80], conveyors: [], craters: [])
        case .workshop:
            SnakesMap(id: id, ups: [9: 31, 15: 34, 41: 62, 58: 79, 74: 93], downs: [26: 4, 40: 20, 68: 47, 81: 61, 99: 78],
                      iceRuns: [], water: [], conveyors: [32, 56, 83], craters: [])
        case .moon:
            SnakesMap(id: id, ups: [10: 32, 13: 33, 45: 64, 53: 72, 76: 95], downs: [27: 7, 38: 16, 69: 49, 84: 63, 97: 73],
                      iceRuns: [], water: [], conveyors: [], craters: [33, 57, 86])
        }
    }

    /// 그 칸이 길의 시작이면 끝 칸과 오르는 길인지.
    public func path(at cell: Int) -> (to: Int, up: Bool)? {
        if let to = ups[cell] { return (to, true) }
        if let to = downs[cell] { return (to, false) }
        return nil
    }

    public func iceRun(containing cell: Int) -> [Int]? { iceRuns.first { $0.contains(cell) } }

    public func isWater(_ cell: Int) -> Bool { water.contains { $0.contains(cell) } }
}
