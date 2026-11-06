import Foundation

/// 뱀주사위게임 규칙. 좌석 수가 2–4로 바뀌므로 `Game` 규약을 따르지 않는 값 엔진이고, 두 눈은 상태 안의 씨앗 난수로 뽑거나
/// 밖에서 넣을 수 있어 같은 씨앗·같은 눈 수열이면 늘 같은 판이 된다(온라인 서버가 정한 눈을 같은 엔진으로 재생한다).
public enum Snakes {
    public static let id = "snakes"
    public static let rulesVersion = 1
    /// 정확히 닿아야 이기는 마지막 칸.
    public static let goal = 100
    /// 물놀이장의 파도는 이 바퀴마다 친다.
    public static let waveEvery = 3

    /// 다섯 맵(사용자 결정 2026-11-06).
    public enum MapID: String, Codable, CaseIterable, Sendable {
        case gym, ice, pool, workshop, moon
    }

    /// 칸의 자리. 1칸은 아래 왼쪽(줄 0, 칸 0)이고 줄마다 방향이 바뀌어 100칸은 위 왼쪽(줄 9, 칸 0)이다.
    public static func grid(_ cell: Int) -> (row: Int, column: Int) {
        let index = cell - 1
        let row = index / 10
        let offset = index % 10
        return (row, row % 2 == 0 ? offset : 9 - offset)
    }

    /// 그 칸에서 `steps`만큼 갈 때 밟는 칸을 차례로 담는다. 100을 넘치면 100까지 간 뒤 남은 만큼 되돌아온 칸까지 담는다.
    public static func walkPath(from cell: Int, steps: Int) -> [Int] {
        var path: [Int] = []
        var at = cell
        var forward = true
        for _ in 0..<max(0, steps) {
            if forward && at == goal { forward = false }
            at += forward ? 1 : -1
            path.append(at)
        }
        return path
    }
}
