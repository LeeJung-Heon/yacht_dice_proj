import CoreGraphics
import GameCore

/// 끌어서 선택하는 사각형. 손가락 위치(판 왼쪽 위가 원점, pt)를 칸으로 바꾸는 화면과 무관한 계산이다. 격자 전체가 하나의 끌기 영역이고
/// 칸은 정사각형이 아닐 수도 있어 축마다 따로 센다.
struct AppleDrag: Equatable, Sendable {
    /// 지금 칸이 옆 칸으로 바뀌려면 손가락이 칸 경계를 이만큼(pt) 이상 넘어야 한다(경계 위에서 선택이 떨리지 않게 한다).
    /// 칸이 이 값의 두 배보다 작으면 칸 길이의 절반으로 줄인다.
    static let threshold: CGFloat = 3

    let size: CGSize
    let columns: Int
    let rows: Int
    let start: AppleGame.Cell
    private(set) var current: AppleGame.Cell

    /// 시작점이 놓인 칸에서 선택을 시작한다. 판의 오른쪽·아래 끝도 판 안으로 본다. 시작점이 판 밖이거나, 판 크기·열·행이 0 이하이면 nil이다.
    init?(size: CGSize, columns: Int, rows: Int, start point: CGPoint) {
        guard size.width > 0, size.height > 0, columns > 0, rows > 0,
              (0...size.width).contains(point.x), (0...size.height).contains(point.y) else { return nil }
        self.size = size
        self.columns = columns
        self.rows = rows
        let column = min(Int(point.x / (size.width / CGFloat(columns))), columns - 1)
        let row = min(Int(point.y / (size.height / CGFloat(rows))), rows - 1)
        start = AppleGame.Cell(column: column, row: row)
        current = start
    }

    /// 시작 칸과 지금 칸을 모두 포함하는 사각형.
    var rect: AppleGame.Rect { AppleGame.Rect(start, current) }

    /// 지금 점으로 지금 칸을 옮긴다. 판 밖은 가장 가까운 가장자리 칸으로 본다. 좌표가 숫자가 아니면 그대로 둔다.
    mutating func move(to point: CGPoint) {
        guard point.x.isFinite, point.y.isFinite else { return }
        current = AppleGame.Cell(column: Self.index(point.x, length: size.width, count: columns, current: current.column),
                                 row: Self.index(point.y, length: size.height, count: rows, current: current.row))
    }

    /// 한 축의 지금 칸. 손가락이 놓인 칸이 지금 칸과 다르면, 그 칸 쪽 경계를 `threshold` 이상 넘었을 때만 그 칸으로 옮기고
    /// 아니면 지금 칸 쪽으로 한 칸 덜 간다(여러 칸을 건너뛰어도 같은 규칙이다).
    private static func index(_ value: CGFloat, length: CGFloat, count: Int, current: Int) -> Int {
        let cell = length / CGFloat(count)
        let margin = min(threshold, cell / 2)
        let position = min(max(value, 0), length)
        let raw = min(Int(position / cell), count - 1)
        if raw > current { return position - CGFloat(raw) * cell >= margin ? raw : raw - 1 }
        if raw < current { return CGFloat(raw + 1) * cell - position >= margin ? raw : raw + 1 }
        return current
    }
}
