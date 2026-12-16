import Foundation

/// 사과 게임 규칙. 한 사람의 판 하나만 다루는 값 엔진이라 `Game` 규약을 따르지 않는다. 기기 안 판은 씨앗 하나로 정해지고(모든 좌석이
/// 같은 판을 쓴다) 온라인은 서버가 만든 칸 배열을 쓴다. 끌어서 선택한 직사각형 안 사과의 합이 정확히 `target`이면 그 사과들이 사라지고
/// 사라진 개수만큼 점수가 오른다.
/// 사과는 떨어지거나 다시 채워지지 않는다. 제한 시간은 상수만 두고 시간 흐름은 엔진 밖(앱 세션)이 맡는다.
public enum AppleGame {
    public static let id = "apple"
    public static let rulesVersion = 1
    /// 선택한 사과의 합이 이 값과 같아야 지운다.
    public static let target = 10
    /// 기본 판 크기(가로 × 세로). 디자인 검증 뒤 바뀔 수 있어 이곳에만 둔다.
    public static let defaultColumns = 9
    public static let defaultRows = 14
    /// 기본 제한 시간(초).
    public static let defaultSeconds = 90

    /// 판의 칸. 열은 왼쪽부터, 행은 위부터 0이다.
    public struct Cell: Codable, Hashable, Sendable {
        public var column: Int
        public var row: Int
        public init(column: Int, row: Int) { self.column = column; self.row = row }
    }

    /// 두 칸을 마주 보는 모서리로 하는 직사각형(양 끝 포함). 어느 방향으로 끌어도 같은 사각형으로 정규화한다.
    public struct Rect: Codable, Hashable, Sendable {
        public var minColumn: Int
        public var minRow: Int
        public var maxColumn: Int
        public var maxRow: Int

        public init(_ a: Cell, _ b: Cell) {
            self.init(minColumn: min(a.column, b.column), minRow: min(a.row, b.row),
                      maxColumn: max(a.column, b.column), maxRow: max(a.row, b.row))
        }

        init(minColumn: Int, minRow: Int, maxColumn: Int, maxRow: Int) {
            self.minColumn = minColumn; self.minRow = minRow; self.maxColumn = maxColumn; self.maxRow = maxRow
        }
    }

    /// 한 사람의 판. 칸은 행 우선(`row * columns + column`)으로 담고 0은 빈 칸, 1–9는 사과다. 만든 뒤에는 엔진만 바꾼다.
    public struct State: Codable, Hashable, Sendable {
        public fileprivate(set) var columns: Int
        public fileprivate(set) var rows: Int
        public fileprivate(set) var cells: [Int]
        /// 지금까지 지운 사과 수.
        public fileprivate(set) var score: Int

        /// 칸 배열로 판을 만든다(점수 0). 크기가 음수이거나, 칸 수가 `columns × rows`와 다르거나, 값이 0–9 밖이면 nil이다.
        public init?(columns: Int, rows: Int, cells: [Int]) {
            guard let count = AppleGame.cellCount(columns: columns, rows: rows), cells.count == count,
                  cells.allSatisfy({ (0...9).contains($0) }) else { return nil }
            self.init(unchecked: columns, rows: rows, cells: cells, score: 0)
        }

        fileprivate init(unchecked columns: Int, rows: Int, cells: [Int], score: Int) {
            self.columns = columns; self.rows = rows; self.cells = cells; self.score = score
        }

        /// 디코딩도 `init?(columns:rows:cells:)`와 같은 검사를 거치고 점수는 0 이상이어야 한다.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let score = try container.decode(Int.self, forKey: .score)
            guard score >= 0,
                  let state = State(columns: try container.decode(Int.self, forKey: .columns),
                                    rows: try container.decode(Int.self, forKey: .rows),
                                    cells: try container.decode([Int].self, forKey: .cells)) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                        debugDescription: "사과 판의 크기·칸 값·점수가 맞지 않는다"))
            }
            self = state
            self.score = score
        }

        fileprivate func value(_ column: Int, _ row: Int) -> Int { cells[row * columns + column] }

        fileprivate func contains(_ rect: Rect) -> Bool {
            0 <= rect.minColumn && rect.minColumn <= rect.maxColumn && rect.maxColumn < columns
                && 0 <= rect.minRow && rect.minRow <= rect.maxRow && rect.maxRow < rows
        }
    }

    /// 씨앗으로 정한 첫 판. 상태 `rng = seed`에서 시작해 행 우선(0행의 0열, 1열, …, 다음 행)으로 칸마다 SplitMix64(`Snakes.next`)를
    /// 한 번씩 불러 칸 값을 `1 + Int(값 % 9)`로 정한다. 그래서 같은 씨앗이면 크기와 무관하게 칸 수열이 이어진다.
    /// 가로나 세로가 0 이하이거나 칸 수가 `Int`를 넘치면 크래시 대신 0×0 빈 판(둘 수 있는 수가 없는 판)을 돌려준다.
    public static func initial(seed: UInt64, columns: Int = defaultColumns, rows: Int = defaultRows) -> State {
        guard columns > 0, rows > 0, let count = cellCount(columns: columns, rows: rows) else {
            return State(unchecked: 0, rows: 0, cells: [], score: 0)
        }
        var rng = seed
        let cells = (0..<count).map { _ in 1 + Int(Snakes.next(&rng) % 9) }
        return State(unchecked: columns, rows: rows, cells: cells, score: 0)
    }

    /// 사각형 안에 남은 사과(행 우선). 사각형이 판 밖을 포함하면 빈 배열이다.
    public static func apples(in rect: Rect, of state: State) -> [Cell] {
        guard state.contains(rect) else { return [] }
        var found: [Cell] = []
        for row in rect.minRow...rect.maxRow {
            for column in rect.minColumn...rect.maxColumn where state.value(column, row) > 0 {
                found.append(Cell(column: column, row: row))
            }
        }
        return found
    }

    /// 사각형 안 숫자 합(빈 칸은 0). 사각형이 판 밖을 포함하면 0이다.
    public static func sum(in rect: Rect, of state: State) -> Int {
        apples(in: rect, of: state).reduce(0) { $0 + state.value($1.column, $1.row) }
    }

    /// 사각형이 판 안에 있고 남은 사과의 합이 정확히 `target`이면 참이다.
    public static func canApply(_ rect: Rect, to state: State) -> Bool {
        sum(in: rect, of: state) == target
    }

    /// 성립하면 사각형 안 사과를 지우고 지운 개수만큼 점수를 올린다. 성립하지 않으면 상태를 그대로 돌려준다.
    public static func apply(_ rect: Rect, to state: State) -> State {
        guard canApply(rect, to: state) else { return state }
        var next = state
        for cell in apples(in: rect, of: state) {
            next.cells[cell.row * state.columns + cell.column] = 0
            next.score += 1
        }
        return next
    }

    /// 지금 둘 수 있는 모든 수. 같은 사과 조합은 그 사과들에 딱 붙는 사각형(네 변마다 사과가 있는 사각형) 하나로만 돌려주고,
    /// `minRow`, `minColumn`, `maxRow`, `maxColumn` 오름차순으로 늘 같은 순서다. 숫자 합과 사과 수의 2차원 누적 합으로
    /// 사각형마다 O(1)에 센다.
    public static func validMoves(in state: State) -> [Rect] {
        let width = state.columns + 1
        // sums[r * width + c]와 counts[r * width + c]는 0..<r행 · 0..<c열 안의 숫자 합과 사과 수다.
        var sums = Array(repeating: 0, count: (state.rows + 1) * width)
        var counts = sums
        for row in 0..<state.rows {
            for column in 0..<state.columns {
                let value = state.value(column, row)
                let at = (row + 1) * width + column + 1
                sums[at] = value + sums[at - width] + sums[at - 1] - sums[at - width - 1]
                counts[at] = (value > 0 ? 1 : 0) + counts[at - width] + counts[at - 1] - counts[at - width - 1]
            }
        }
        func total(_ table: [Int], _ minColumn: Int, _ minRow: Int, _ maxColumn: Int, _ maxRow: Int) -> Int {
            table[(maxRow + 1) * width + maxColumn + 1] - table[minRow * width + maxColumn + 1]
                - table[(maxRow + 1) * width + minColumn] + table[minRow * width + minColumn]
        }

        var moves: [Rect] = []
        for minRow in 0..<state.rows {
            for minColumn in 0..<state.columns {
                for maxRow in minRow..<state.rows {
                    for maxColumn in minColumn..<state.columns {
                        let sum = total(sums, minColumn, minRow, maxColumn, maxRow)
                        // 칸 값은 0 이상이라 오른쪽으로 넓힐수록 합이 줄지 않는다.
                        if sum > target { break }
                        guard sum == target,
                              total(counts, minColumn, minRow, maxColumn, minRow) > 0,
                              total(counts, minColumn, maxRow, maxColumn, maxRow) > 0,
                              total(counts, minColumn, minRow, minColumn, maxRow) > 0,
                              total(counts, maxColumn, minRow, maxColumn, maxRow) > 0 else { continue }
                        moves.append(Rect(minColumn: minColumn, minRow: minRow, maxColumn: maxColumn, maxRow: maxRow))
                    }
                }
            }
        }
        return moves
    }

    /// 둘 수 있는 수가 하나라도 있으면 참이다. 없으면 판이 끝난다.
    public static func hasMove(in state: State) -> Bool {
        !validMoves(in: state).isEmpty
    }

    /// `columns × rows`. 크기가 음수이거나 곱이 넘치면 nil이다.
    private static func cellCount(columns: Int, rows: Int) -> Int? {
        guard columns >= 0, rows >= 0 else { return nil }
        let (count, overflow) = columns.multipliedReportingOverflow(by: rows)
        return overflow ? nil : count
    }
}
