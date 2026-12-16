import Foundation
import Testing
@testable import GameCore

/// 서버 사과 판정(plpgsql `apple_apply`)이 지우기마다 같은 결과를 내는지 확인할 기준 벡터를 만든다. 저장소의
/// `Tools/SQLTests/apple_vectors.json`과 같아야 통과하고, `APPLE_WRITE_VECTORS=1`이면 파일을 다시 쓴다.
@Suite("사과 게임 기준 벡터")
struct AppleVectorTests {
    struct Step: Codable, Equatable {
        var minColumn: Int
        var minRow: Int
        var maxColumn: Int
        var maxRow: Int
        var applied: Bool
        var removed: Int
        /// 걸음 뒤 칸(거절이면 앞과 같다).
        var cells: [Int]
        var score: Int
    }
    struct Board: Codable, Equatable {
        var name: String
        var seed: UInt64
        var columns: Int
        var rows: Int
        /// 시작 칸(`AppleGame.initial(seed:columns:rows:)`).
        var cells: [Int]
        var steps: [Step]
    }
    struct Vectors: Codable, Equatable {
        var rulesVersion: Int
        var target: Int
        var boards: [Board]
    }

    /// 기준 벡터가 꼭 덮어야 하는 걸음의 특징.
    static let required: [String] = [
        "move", "loose", "empty_line", "repeat", "sum_under", "sum_over", "outside", "negative", "outside_of_move", "inverted",
        "exhausted", "long_run", "small_board",
    ]
    static let minBoards = 3
    static let maxBoards = 8
    static let maxSeeds: UInt64 = 200

    /// 사각형 안 행·열마다 사과가 있는지 본다. 판 안의 사각형만 부른다.
    static func lines(_ rect: AppleGame.Rect, _ state: AppleGame.State) -> (rows: [Bool], columns: [Bool]) {
        let rows = (rect.minRow...rect.maxRow).map { row in
            (rect.minColumn...rect.maxColumn).contains { state.cells[row * state.columns + $0] > 0 }
        }
        let columns = (rect.minColumn...rect.maxColumn).map { column in
            (rect.minRow...rect.maxRow).contains { state.cells[$0 * state.columns + column] > 0 }
        }
        return (rows, columns)
    }

    static func inside(_ rect: AppleGame.Rect, _ state: AppleGame.State) -> Bool {
        0 <= rect.minColumn && rect.minColumn <= rect.maxColumn && rect.maxColumn < state.columns
            && 0 <= rect.minRow && rect.minRow <= rect.maxRow && rect.maxRow < state.rows
    }

    /// 수 하나를 빈 행·열 방향으로 넓힌다. 넓힌 줄이 모두 빈 칸이라 합은 그대로 10이다.
    static func loosen(_ rect: AppleGame.Rect, _ state: AppleGame.State, _ coin: inout UInt64) -> AppleGame.Rect {
        var r = rect
        func empty(_ candidate: AppleGame.Rect) -> Bool {
            inside(candidate, state) && AppleGame.sum(in: candidate, of: state) == AppleGame.target
        }
        let start = Int(Snakes.next(&coin) % 4)
        for k in 0..<4 {
            for _ in 0..<2 {
                var c = r
                switch (start + k) % 4 {
                case 0: c.minColumn -= 1
                case 1: c.maxColumn += 1
                case 2: c.minRow -= 1
                default: c.maxRow += 1
                }
                if empty(c) { r = c } else { break }
            }
        }
        return r
    }

    /// 씨앗 하나로 판을 만들고 둘 수 있는 수가 없을 때까지 지운다. 수 사이사이에 거절되는 사각형을 섞는다.
    static func play(seed: UInt64, columns: Int, rows: Int) -> (Board, Set<String>) {
        var coin = seed ^ 0xA991_E5ED
        let first = AppleGame.initial(seed: seed, columns: columns, rows: rows)
        var state = first
        var steps: [Step] = []
        var features: Set<String> = []
        if columns * rows < 20 { features.insert("small_board") }

        func record(_ rect: AppleGame.Rect) -> Bool {
            let applied = AppleGame.canApply(rect, to: state)
            let next = AppleGame.apply(rect, to: state)
            if inside(rect, state) {
                let sum = AppleGame.sum(in: rect, of: state)
                if applied {
                    let (rowFlags, columnFlags) = lines(rect, state)
                    let tight = rowFlags.first! && rowFlags.last! && columnFlags.first! && columnFlags.last!
                    features.insert(tight ? "move" : "loose")
                    if rowFlags.contains(false) || columnFlags.contains(false) { features.insert("empty_line") }
                } else if sum == 0 {
                    features.insert("repeat")
                } else {
                    features.insert(sum < AppleGame.target ? "sum_under" : "sum_over")
                }
            } else if rect.minColumn > rect.maxColumn || rect.minRow > rect.maxRow {
                features.insert("inverted")
            } else {
                features.insert("outside")
                if rect.minColumn < 0 || rect.minRow < 0 { features.insert("negative") }
            }
            steps.append(Step(minColumn: rect.minColumn, minRow: rect.minRow, maxColumn: rect.maxColumn, maxRow: rect.maxRow,
                              applied: applied, removed: next.score - state.score, cells: next.cells, score: next.score))
            state = next
            return applied
        }
        func random(_ bound: Int) -> Int { Int(Snakes.next(&coin) % UInt64(bound)) }
        func rect(_ minColumn: Int, _ minRow: Int, _ maxColumn: Int, _ maxRow: Int) -> AppleGame.Rect {
            AppleGame.Rect(minColumn: minColumn, minRow: minRow, maxColumn: maxColumn, maxRow: maxRow)
        }

        while steps.count < 400 {
            let moves = AppleGame.validMoves(in: state)
            guard let pick = moves.isEmpty ? nil : moves[random(moves.count)] else {
                features.insert("exhausted")
                // 판의 80% 이상을 지운 긴 수열.
                if state.score * 5 >= columns * rows * 4 { features.insert("long_run") }
                break
            }
            switch random(10) {
            case 0:
                // 판 밖: 한 변을 판 너머로 민다.
                var r = rect(random(columns), random(rows), 0, 0)
                r.maxColumn = r.minColumn + random(columns - r.minColumn)
                r.maxRow = r.minRow + random(rows - r.minRow)
                switch random(4) {
                case 0: r.minColumn = -1
                case 1: r.minRow = -1
                case 2: r.maxColumn = columns
                default: r.maxRow = rows
                }
                _ = record(r)
            case 1:
                // 수 하나를 판 밖으로 넓힌다. 잘라 읽으면 10이지만 판 밖이라 거절이다.
                var r = pick
                if random(2) == 0 { r.maxColumn = columns } else { r.minRow = -1 }
                features.insert("outside_of_move")
                _ = record(r)
            case 2:
                // min > max.
                var r = pick
                if random(2) == 0 { swap(&r.minColumn, &r.maxColumn); r.minColumn += 1 } else { swap(&r.minRow, &r.maxRow); r.minRow += 1 }
                _ = record(r)
            case 3, 4:
                // 판 안의 아무 사각형(대개 합이 10이 아니다).
                let a = AppleGame.Cell(column: random(columns), row: random(rows))
                let b = AppleGame.Cell(column: random(columns), row: random(rows))
                _ = record(AppleGame.Rect(a, b))
            default:
                break
            }
            if AppleGame.validMoves(in: state).contains(pick) {
                let move = random(3) == 0 ? loosen(pick, state, &coin) : pick
                if record(move), random(3) == 0 { _ = record(move) }
            }
        }
        return (Board(name: "seed-\(seed)-\(columns)x\(rows)", seed: seed, columns: columns, rows: rows, cells: first.cells, steps: steps),
                features)
    }

    /// 9×14 판을 씨앗 순서대로 모으고(처음 셋은 늘, 그 뒤는 특징을 새로 덮을 때만) 마지막에 3×2 판 하나를 둔다.
    static func vectors() -> (Vectors, missing: [String]) {
        var covered: Set<String> = [], boards: [Board] = []
        var seed: UInt64 = 1
        while seed <= maxSeeds, boards.count < maxBoards {
            let (board, features) = play(seed: seed, columns: AppleGame.defaultColumns, rows: AppleGame.defaultRows)
            if boards.count < minBoards || !features.subtracting(covered).isEmpty {
                boards.append(board)
                covered.formUnion(features)
            }
            if boards.count >= minBoards, Set(required).subtracting(["small_board"]).isSubset(of: covered) { break }
            seed += 1
        }
        // 작은 판은 첫 수가 있는 씨앗을 쓴다.
        var small: UInt64 = 1
        while small <= maxSeeds, !AppleGame.hasMove(in: AppleGame.initial(seed: small, columns: 3, rows: 2)) { small += 1 }
        let (board, features) = play(seed: small, columns: 3, rows: 2)
        boards.append(board)
        covered.formUnion(features)
        return (Vectors(rulesVersion: AppleGame.rulesVersion, target: AppleGame.target, boards: boards),
                required.filter { !covered.contains($0) })
    }

    static var file: URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        return url.appendingPathComponent("Tools/SQLTests/apple_vectors.json")
    }

    @Test func 기준_벡터는_모든_특징을_덮고_저장소_파일과_같다() throws {
        let (vectors, missing) = Self.vectors()
        #expect(missing.isEmpty, "덮지 못한 특징: \(missing)")
        #expect(vectors.boards.filter { $0.columns == AppleGame.defaultColumns && $0.rows == AppleGame.defaultRows }.count >= Self.minBoards)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let text = String(decoding: try encoder.encode(vectors), as: UTF8.self)
        if ProcessInfo.processInfo.environment["APPLE_WRITE_VECTORS"] == "1" {
            try (text + "\n").write(to: Self.file, atomically: true, encoding: .utf8)
        }
        let saved = (try? String(contentsOf: Self.file, encoding: .utf8))?.trimmingCharacters(in: .newlines)
        #expect(saved == text, "기준 벡터 파일이 엔진과 다르다(APPLE_WRITE_VECTORS=1로 다시 쓴다)")
    }

    @Test func 기준_벡터의_걸음은_엔진으로_다시_두면_같다() throws {
        let (vectors, _) = Self.vectors()
        for board in vectors.boards {
            var state = AppleGame.initial(seed: board.seed, columns: board.columns, rows: board.rows)
            #expect(state.cells == board.cells, "\(board.name)")
            for (i, step) in board.steps.enumerated() {
                let rect = AppleGame.Rect(minColumn: step.minColumn, minRow: step.minRow, maxColumn: step.maxColumn, maxRow: step.maxRow)
                #expect(AppleGame.canApply(rect, to: state) == step.applied, "\(board.name) \(i)")
                let next = AppleGame.apply(rect, to: state)
                #expect(next.cells == step.cells && next.score == step.score && next.score - state.score == step.removed, "\(board.name) \(i)")
                state = next
            }
            #expect(!AppleGame.hasMove(in: state), "\(board.name)는 수가 남은 채 끝났다")
        }
    }
}
