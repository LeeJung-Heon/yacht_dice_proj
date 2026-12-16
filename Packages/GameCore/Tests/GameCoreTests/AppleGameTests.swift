import Foundation
import Testing
@testable import GameCore

/// 줄마다 칸 값을 적어 판을 만든다(위 줄부터, 0은 빈 칸).
private func appleBoard(_ lines: [[Int]]) throws -> AppleGame.State {
    try #require(AppleGame.State(columns: lines.first?.count ?? 0, rows: lines.count, cells: lines.flatMap { $0 }))
}

private func appleRect(_ c1: Int, _ r1: Int, _ c2: Int, _ r2: Int) -> AppleGame.Rect {
    AppleGame.Rect(AppleGame.Cell(column: c1, row: r1), AppleGame.Cell(column: c2, row: r2))
}

@Suite("사과 게임 판 만들기")
struct AppleGameBoardTests {
    @Test("상수는 정해 둔 값이다")
    func 상수() {
        #expect(AppleGame.id == "apple" && AppleGame.rulesVersion == 1 && AppleGame.target == 10)
        #expect(AppleGame.defaultColumns == 10 && AppleGame.defaultRows == 16 && AppleGame.defaultSeconds == 120)
    }

    @Test("같은 씨앗·같은 크기면 늘 같은 판이고 기본 크기는 10×16이다")
    func 같은_씨앗_같은_판() {
        let a = AppleGame.initial(seed: 42)
        #expect(a == AppleGame.initial(seed: 42))
        #expect(a.columns == 10 && a.rows == 16 && a.cells.count == 160 && a.score == 0)
    }

    @Test("다른 씨앗은 다른 판이다")
    func 다른_씨앗_다른_판() {
        let boards = (0..<20).map { AppleGame.initial(seed: UInt64($0)).cells }
        #expect(Set(boards).count == boards.count)
    }

    @Test("모든 칸이 1–9의 사과다")
    func 모든_칸이_사과() {
        for seed in 0..<50 {
            let cells = AppleGame.initial(seed: UInt64(seed)).cells
            #expect(cells.allSatisfy { (1...9).contains($0) })
        }
    }

    @Test("칸 값은 씨앗에서 시작한 SplitMix64를 행 우선으로 한 번씩 뽑은 1 + 값 % 9다(서버가 따라 만들 기준값)")
    func 서버_기준값() {
        #expect(AppleGame.initial(seed: 0, columns: 3, rows: 2).cells == [8, 1, 2, 8, 5, 4])
        #expect(AppleGame.initial(seed: 42, columns: 2, rows: 3).cells == [2, 2, 1, 1, 8, 7])
    }

    @Test("크기 인자를 반영하고, 같은 씨앗이면 칸 수열은 크기와 무관하게 행 우선으로 이어진다")
    func 크기_인자() {
        let small = AppleGame.initial(seed: 7, columns: 4, rows: 3)
        #expect(small.columns == 4 && small.rows == 3 && small.cells.count == 12)
        #expect(small.cells == AppleGame.initial(seed: 7, columns: 12, rows: 1).cells)
    }

    @Test("가로나 세로가 0 이하이거나 칸 수가 넘치면 0×0 빈 판이 된다",
          arguments: [(0, 5), (5, 0), (-1, 3), (3, -2), (0, 0), (Int.max, 2)])
    func 잘못된_크기(columns: Int, rows: Int) {
        let s = AppleGame.initial(seed: 1, columns: columns, rows: rows)
        #expect(s.columns == 0 && s.rows == 0 && s.cells.isEmpty && s.score == 0)
        #expect(!AppleGame.hasMove(in: s) && AppleGame.validMoves(in: s).isEmpty)
    }

    @Test("칸 배열로 판을 만들 수 있고 빈 칸(0)도 넣을 수 있다")
    func 칸_배열로_만들기() throws {
        let s = try #require(AppleGame.State(columns: 2, rows: 2, cells: [0, 9, 1, 0]))
        #expect(s.columns == 2 && s.rows == 2 && s.cells == [0, 9, 1, 0] && s.score == 0)
        #expect(AppleGame.State(columns: 0, rows: 0, cells: []) != nil)
    }

    @Test("칸 수가 크기와 다르거나 값이 0–9 밖이거나 크기가 음수면 만들지 못한다",
          arguments: [(2, 2, [1, 2, 3]), (2, 2, [1, 2, 3, 4, 5]), (2, 1, [10, 1]), (2, 1, [-1, 1]),
                      (-1, -1, [1]), (Int.max, 2, [])])
    func 칸_배열_실패(columns: Int, rows: Int, cells: [Int]) {
        #expect(AppleGame.State(columns: columns, rows: rows, cells: cells) == nil)
    }
}

@Suite("사과 게임 선택과 지우기")
struct AppleGameMoveTests {
    @Test("어느 방향으로 끌어도 같은 사각형이 되고 결과도 같다")
    func 네_방향() throws {
        let s = try appleBoard([[9, 9, 9, 9], [9, 1, 2, 9], [9, 3, 4, 9]])
        let rects = [appleRect(1, 1, 2, 2), appleRect(2, 2, 1, 1), appleRect(2, 1, 1, 2), appleRect(1, 2, 2, 1)]
        for rect in rects {
            #expect(rect.minColumn == 1 && rect.minRow == 1 && rect.maxColumn == 2 && rect.maxRow == 2)
            #expect(AppleGame.apply(rect, to: s) == AppleGame.apply(rects[0], to: s))
        }
        #expect(AppleGame.apply(rects[0], to: s).score == 4)
    }

    @Test("판 밖을 포함한 사각형은 판 안의 합이 10이어도 성립하지 않는다",
          arguments: [(0, 0, 2, 0), (-1, 0, 1, 0), (0, -1, 1, 0), (0, 0, 1, 2)])
    func 판_밖(c1: Int, r1: Int, c2: Int, r2: Int) throws {
        let s = try appleBoard([[4, 6], [9, 9]])
        let rect = appleRect(c1, r1, c2, r2)
        #expect(!AppleGame.canApply(rect, to: s))
        #expect(AppleGame.apply(rect, to: s) == s)
        #expect(AppleGame.apples(in: rect, of: s).isEmpty && AppleGame.sum(in: rect, of: s) == 0)
    }

    @Test("뒤집힌 사각형(디코딩으로 들어온 값)도 성립하지 않는다")
    func 뒤집힌_사각형() throws {
        let s = try appleBoard([[4, 6], [9, 9]])
        let json = #"{"minColumn":1,"minRow":0,"maxColumn":0,"maxRow":0}"#
        let rect = try JSONDecoder().decode(AppleGame.Rect.self, from: Data(json.utf8))
        #expect(!AppleGame.canApply(rect, to: s) && AppleGame.apply(rect, to: s) == s)
        #expect(AppleGame.apples(in: rect, of: s).isEmpty && AppleGame.sum(in: rect, of: s) == 0)
    }

    @Test("합이 정확히 10이면 사과가 사라지고 사라진 개수만큼 점수가 오른다")
    func 합_10() throws {
        let s = try appleBoard([[1, 2, 7], [9, 9, 9]])
        let rect = appleRect(0, 0, 2, 0)
        #expect(AppleGame.sum(in: rect, of: s) == 10 && AppleGame.canApply(rect, to: s))
        let next = AppleGame.apply(rect, to: s)
        #expect(next.cells == [0, 0, 0, 9, 9, 9] && next.score == 3)
        #expect(next.columns == 3 && next.rows == 2)
    }

    @Test("합이 9나 11이면 그대로다", arguments: [[[4, 5]], [[5, 6]]])
    func 합_10_아님(lines: [[Int]]) throws {
        let s = try appleBoard(lines)
        let rect = appleRect(0, 0, 1, 0)
        #expect(!AppleGame.canApply(rect, to: s) && AppleGame.apply(rect, to: s) == s)
    }

    @Test("빈 칸은 0으로 세고 남은 사과만 사라진다")
    func 빈_칸_섞임() throws {
        let s = try appleBoard([[4, 0, 6], [0, 0, 0]])
        let rect = appleRect(0, 0, 2, 1)
        #expect(AppleGame.apples(in: rect, of: s) == [AppleGame.Cell(column: 0, row: 0), AppleGame.Cell(column: 2, row: 0)])
        let next = AppleGame.apply(rect, to: s)
        #expect(next.cells.allSatisfy { $0 == 0 } && next.score == 2)
    }

    @Test("빈 칸뿐인 사각형은 성립하지 않는다")
    func 빈_칸뿐() throws {
        let s = try appleBoard([[0, 0], [0, 5]])
        let rect = appleRect(0, 0, 1, 0)
        #expect(AppleGame.apples(in: rect, of: s).isEmpty && AppleGame.sum(in: rect, of: s) == 0)
        #expect(!AppleGame.canApply(rect, to: s) && AppleGame.apply(rect, to: s) == s)
    }

    @Test("같은 사각형을 두 번 적용하면 두 번째는 그대로다")
    func 두_번_적용() throws {
        let s = try appleBoard([[3, 7], [5, 5]])
        let once = AppleGame.apply(appleRect(0, 0, 1, 0), to: s)
        #expect(once.score == 2)
        #expect(AppleGame.apply(appleRect(0, 0, 1, 0), to: once) == once)
    }

    @Test("사각형 안 사과는 행 우선 순서로 돌려준다")
    func 사과_순서() throws {
        let s = try appleBoard([[1, 2], [3, 0]])
        let cells = AppleGame.apples(in: appleRect(1, 1, 0, 0), of: s)
        #expect(cells == [AppleGame.Cell(column: 0, row: 0), AppleGame.Cell(column: 1, row: 0), AppleGame.Cell(column: 0, row: 1)])
        #expect(AppleGame.sum(in: appleRect(1, 1, 0, 0), of: s) == 6)
    }
}

@Suite("사과 게임 가능한 수")
struct AppleGameValidMovesTests {
    @Test("손으로 만든 판의 가능한 수를 정해진 순서로 모두 돌려준다")
    func 손으로_만든_판() throws {
        let s = try appleBoard([[1, 9, 1], [9, 1, 9]])
        #expect(AppleGame.validMoves(in: s) == [
            appleRect(0, 0, 1, 0), appleRect(0, 0, 0, 1), appleRect(1, 0, 2, 0), appleRect(1, 0, 1, 1),
            appleRect(2, 0, 2, 1), appleRect(0, 1, 1, 1), appleRect(1, 1, 2, 1),
        ])
        #expect(AppleGame.hasMove(in: s))
    }

    @Test("같은 사과 조합은 사과에 딱 붙는 사각형 하나로만 센다")
    func 중복_제거() throws {
        let s = try appleBoard([[0, 0, 0, 0], [0, 4, 6, 0], [0, 0, 0, 0]])
        #expect(AppleGame.validMoves(in: s) == [appleRect(1, 1, 2, 1)])
        let diagonal = try appleBoard([[5, 0], [0, 5]])
        #expect(AppleGame.validMoves(in: diagonal) == [appleRect(0, 0, 1, 1)])
    }

    @Test("씨앗 판에서 누적 합 계산이 모든 사각형의 합을 직접 센 결과와 같다")
    func 직접_센_결과와_같다() throws {
        for seed in 0..<30 {
            var s = AppleGame.initial(seed: UInt64(seed), columns: 5, rows: 6)
            // 앞의 수 몇 개를 두어 빈 칸이 섞인 판도 본다.
            for _ in 0..<(seed % 4) { if let move = AppleGame.validMoves(in: s).first { s = AppleGame.apply(move, to: s) } }
            var expected = Set<Set<AppleGame.Cell>>()
            for r1 in 0..<s.rows { for c1 in 0..<s.columns { for r2 in r1..<s.rows { for c2 in c1..<s.columns {
                let rect = appleRect(c1, r1, c2, r2)
                if AppleGame.sum(in: rect, of: s) == AppleGame.target { expected.insert(Set(AppleGame.apples(in: rect, of: s))) }
            } } } }
            let moves = AppleGame.validMoves(in: s)
            let sets = moves.map { Set(AppleGame.apples(in: $0, of: s)) }
            #expect(Set(sets) == expected && sets.count == expected.count)
            for (move, set) in zip(moves, sets) {
                #expect(AppleGame.canApply(move, to: s))
                #expect(move.minColumn == set.map(\.column).min() && move.maxColumn == set.map(\.column).max())
                #expect(move.minRow == set.map(\.row).min() && move.maxRow == set.map(\.row).max())
            }
            #expect(AppleGame.validMoves(in: s) == moves)
        }
    }

    @Test("수가 없는 판(전부 9, 빈 판, 1×1)에서는 더 둘 수 없다")
    func 수_없는_판() throws {
        let boards = [
            try appleBoard(Array(repeating: Array(repeating: 9, count: 4), count: 4)),
            try appleBoard(Array(repeating: Array(repeating: 0, count: 3), count: 3)),
            try appleBoard([[9]]),
            AppleGame.initial(seed: 3, columns: 1, rows: 1),
        ]
        for s in boards {
            #expect(!AppleGame.hasMove(in: s) && AppleGame.validMoves(in: s).isEmpty)
        }
    }

    @Test("씨앗 판에서 가능한 수를 순서대로 끝까지 두면 반드시 끝나고 점수는 사라진 사과 수와 같다", arguments: 0..<10)
    func 끝까지_두기(seed: Int) {
        var s = AppleGame.initial(seed: UInt64(seed))
        var turns = 0
        while let move = AppleGame.validMoves(in: s).first, turns <= s.cells.count {
            let removed = AppleGame.apples(in: move, of: s).count
            let next = AppleGame.apply(move, to: s)
            #expect(removed > 0 && next.score == s.score + removed)
            s = next
            turns += 1
        }
        #expect(turns <= s.cells.count && !AppleGame.hasMove(in: s))
        #expect(s.score == s.cells.filter { $0 == 0 }.count)
    }
}

@Suite("사과 게임 저장")
struct AppleGameCodableTests {
    @Test("상태·사각형·칸이 JSON으로 왕복한다")
    func 왕복() throws {
        let s = AppleGame.apply(AppleGame.validMoves(in: AppleGame.initial(seed: 5)).first!, to: AppleGame.initial(seed: 5))
        #expect(s.score > 0)
        #expect(try JSONDecoder().decode(AppleGame.State.self, from: JSONEncoder().encode(s)) == s)
        let rect = appleRect(3, 4, 1, 2)
        #expect(try JSONDecoder().decode(AppleGame.Rect.self, from: JSONEncoder().encode(rect)) == rect)
        let cell = AppleGame.Cell(column: 2, row: 7)
        #expect(try JSONDecoder().decode(AppleGame.Cell.self, from: JSONEncoder().encode(cell)) == cell)
    }

    @Test("크기·칸 값·점수가 맞지 않는 상태는 디코딩하지 못한다",
          arguments: [#"{"columns":2,"rows":2,"cells":[1,2,3],"score":0}"#,
                      #"{"columns":1,"rows":1,"cells":[10],"score":0}"#,
                      #"{"columns":1,"rows":1,"cells":[1],"score":-1}"#,
                      #"{"columns":-1,"rows":-1,"cells":[1],"score":0}"#])
    func 잘못된_상태_디코딩(json: String) {
        #expect(throws: (any Error).self) { try JSONDecoder().decode(AppleGame.State.self, from: Data(json.utf8)) }
    }
}
