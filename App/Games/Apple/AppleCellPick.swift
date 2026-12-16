import GameCore

/// 보조 기술(VoiceOver 이중 탭·스위치 제어)로 칸을 활성화해 사각형을 만드는 선택. 화면과 무관한 계산이다.
/// 첫 번째로 활성화한 칸이 시작 칸, 두 번째 칸이 끝 칸이고 두 칸을 마주 보는 모서리로 하는 사각형을 만든다. 빈 칸도 모서리가 된다.
struct AppleCellPick: Equatable, Sendable {
    /// 칸을 활성화한 결과.
    enum Step: Equatable, Sendable {
        /// 시작 칸을 잡았다.
        case started(AppleGame.Cell)
        /// 시작 칸을 다시 활성화해 선택을 풀었다.
        case cancelled
        /// 끝 칸을 활성화해 사각형이 정해졌다. 선택은 풀린다.
        case completed(AppleGame.Rect)
        /// 판 밖 칸이거나 게임이 진행 중이 아니라 아무 일도 없다.
        case ignored
    }

    /// 잡아 둔 시작 칸. 없으면 nil이다.
    private(set) var start: AppleGame.Cell?

    /// 칸 하나를 활성화한다. 진행 중이 아니면 잡아 둔 시작 칸도 푼다. 판 밖 칸은 무시하고 시작 칸을 그대로 둔다.
    mutating func activate(_ cell: AppleGame.Cell, columns: Int, rows: Int, playing: Bool) -> Step {
        guard playing else { start = nil; return .ignored }
        guard (0..<max(0, columns)).contains(cell.column), (0..<max(0, rows)).contains(cell.row) else { return .ignored }
        guard let first = start else { start = cell; return .started(cell) }
        start = nil
        return first == cell ? .cancelled : .completed(AppleGame.Rect(first, cell))
    }

    mutating func reset() { start = nil }

    /// 칸을 읽는 문구. 행·열은 1부터 센다("3행 2열, 7", 빈 칸은 "3행 2열, 빈 칸").
    static func label(_ cell: AppleGame.Cell, value: Int) -> String {
        "\(cell.row + 1)행 \(cell.column + 1)열, \(value > 0 ? "\(value)" : "빈 칸")"
    }
}
